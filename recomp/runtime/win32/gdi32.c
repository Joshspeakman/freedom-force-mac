/* GDI32: device contexts, memory bitmaps and TrueType text through Core Text (the game rasterises font glyphs
 * with ExtTextOutA and reads them back with GetPixel/GetDIBits to build font textures). */
#include "w32.h"
#ifdef __APPLE__
#include <CoreText/CoreText.h>
#include <CoreGraphics/CoreGraphics.h>
typedef CTFontRef HostFont;
#else
#include <ft2build.h>
#include FT_FREETYPE_H
#include <fontconfig/fontconfig.h>
typedef FT_Face HostFont;
#endif

extern int w32_screen_w, w32_screen_h;
enum { G_DC = 1, G_BITMAP, G_FONT, G_BRUSH, G_PEN, G_STOCK };
typedef struct GObj {
    int type;
    /* bitmap */ int bw, bh; uint32_t *px;            /* 0x00RRGGBB per pixel, top-down */
    /* DIB section: the pixels are in guest memory, where the game writes them (px unused) */
    uint32_t dib, dib_stride, dib_bpp; int dib_topdown;
    /* font */   HostFont font; int height, weight, italic; char face[64]; int ascent, descent, internal_leading, avg_w, max_w;
    /* dc */     uint32_t bitmap, fontsel, text_color, bk_color; int bk_mode;
    uint32_t color;
} GObj;
#define MAXG 1024
#define GBASE 0x00b00000u
static GObj *gtab[MAXG]; static pthread_mutex_t glock = PTHREAD_MUTEX_INITIALIZER;
static uint32_t g_new(GObj *o) { pthread_mutex_lock(&glock); for (int k = 1; k < MAXG; k++) if (!gtab[k]) { gtab[k] = o; pthread_mutex_unlock(&glock); return GBASE + 4 * (uint32_t)k; } pthread_mutex_unlock(&glock); return 0; }
static GObj *G(uint32_t h, int type) { uint32_t k = (h - GBASE) / 4; GObj *o = (h >= GBASE && k < MAXG) ? gtab[k] : 0; return o && (!type || o->type == type) ? o : 0; }
static uint32_t screen_dc;
static GObj *dc_of(uint32_t h)
{
    if (h == 0x20004) {                                   /* GetDC(window): a screen-compatible DC */
        if (!screen_dc) { GObj *d = calloc(1, sizeof *d); d->type = G_DC; d->text_color = 0; d->bk_color = 0xffffff; d->bk_mode = 2; screen_dc = g_new(d); }
        return G(screen_dc, G_DC);
    }
    return G(h, G_DC);
}

IMPL(gdi32, GetStockObject) { RET(0x00b80000u + (ARG(0) & 0xff), 1); }
IMPL(gdi32, CreateHatchBrush) { GObj *o = calloc(1, sizeof *o); o->type = G_BRUSH; o->color = ARG(1); RET(g_new(o), 2); }
IMPL(gdi32, CreateCompatibleDC)
{
    GObj *o = calloc(1, sizeof *o); o->type = G_DC; o->text_color = 0; o->bk_color = 0xffffff; o->bk_mode = 2;
    RET(g_new(o), 1);
}
IMPL(gdi32, DeleteDC) { uint32_t k = (ARG(0) - GBASE) / 4; GObj *o = G(ARG(0), G_DC); if (o) { free(o); gtab[k] = 0; } RET(o != 0, 1); }
IMPL(gdi32, CreateCompatibleBitmap)
{
    int w = (int)ARG(1), h = (int)ARG(2); if (w <= 0 || h <= 0 || w > 8192 || h > 8192) RET(0, 3);
    GObj *o = calloc(1, sizeof *o); o->type = G_BITMAP; o->bw = w; o->bh = h; o->px = calloc((size_t)w * h, 4);
    RET(g_new(o), 3);
}
IMPL(gdi32, DeleteObject)
{
    uint32_t h = ARG(0), k = (h - GBASE) / 4; GObj *o = G(h, 0);
    if (!o) RET(1, 1);
    if (o->type == G_BITMAP) { free(o->px); if (o->dib) heap_free(w32_process_heap, o->dib); }
    if (o->type == G_FONT && o->font) {
#ifdef __APPLE__
        CFRelease(o->font);
#else
        FT_Done_Face(o->font);
#endif
    }
    free(o); gtab[k] = 0; RET(1, 1);
}
IMPL(gdi32, SelectObject)
{
    GObj *d = dc_of(ARG(0)); uint32_t h = ARG(1), old = 0; GObj *o = G(h, 0);
    if (!d) RET(0, 2);
    if (o && o->type == G_BITMAP) { old = d->bitmap; d->bitmap = h; }
    else if (o && o->type == G_FONT) { old = d->fontsel; d->fontsel = h; }
    else old = 0x00b80000u;                                 /* brushes, pens, stock objects: tracked loosely */
    RET(old ? old : 0x00b80000u, 2);
}
IMPL(gdi32, SetBkMode) { GObj *d = dc_of(ARG(0)); int o = d ? d->bk_mode : 0; if (d) d->bk_mode = (int)ARG(1); RET((uint32_t)o, 2); }
IMPL(gdi32, SetTextColor) { GObj *d = dc_of(ARG(0)); uint32_t o = d ? d->text_color : 0; if (d) d->text_color = ARG(1); RET(o, 2); }
IMPL(gdi32, SetBkColor) { GObj *d = dc_of(ARG(0)); uint32_t o = d ? d->bk_color : 0; if (d) d->bk_color = ARG(1); RET(o, 2); }
IMPL(gdi32, GetDeviceCaps)
{
    switch (ARG(1)) {
    case 8: RET((uint32_t)w32_screen_w, 2); case 10: RET((uint32_t)w32_screen_h, 2);
    case 12: RET(32, 2); case 14: RET(1, 2); case 24: RET(0xffffffffu, 2);
    case 88: case 90: RET(96, 2); case 116: RET(60, 2); case 38: RET(0x7e99, 2);
    case 4: RET(w32_screen_h > 0 ? (uint32_t)(240.0 * w32_screen_w / w32_screen_h + 0.5) : 320, 2); case 6: RET(240, 2);   /* HORZSIZE, VERTSIZE (mm): the screen's own shape (The Sims 2 takes its aspect from them) */
    }
    RET(0, 2);
}
IMPL(gdi32, DPtoLP) { RET(1, 3); }

/* ---- fonts ---- */
#ifdef __APPLE__
static CFStringRef mac_face(const char *face)
{
    static const char *map[][2] = {{"ms sans serif", "Arial"}, {"ms serif", "Times New Roman"}, {"system", "Arial"},
        {"fixedsys", "Courier New"}, {"terminal", "Courier New"}, {"small fonts", "Arial"}, {"ms shell dlg", "Arial"}, {0, 0}};
    for (int k = 0; map[k][0]; k++) if (!strcasecmp(face, map[k][0])) face = map[k][1];
    if (!*face) face = "Arial";
    CFStringRef r = CFStringCreateWithCString(0, face, kCFStringEncodingWindowsLatin1);
    return r ? r : CFStringCreateWithCString(0, "Arial", kCFStringEncodingASCII);   /* a name that doesn't convert */
}
static uint32_t make_font(int height, int weight, int italic, const char *face)
{
    GObj *o = calloc(1, sizeof *o); o->type = G_FONT; o->height = height; o->weight = weight; o->italic = italic;
    snprintf(o->face, sizeof o->face, "%s", face);
    CFStringRef name = mac_face(face);
    CTFontRef f = CTFontCreateWithName(name, 100, 0); CFRelease(name);
    CTFontSymbolicTraits tr = (weight >= 600 ? kCTFontBoldTrait : 0) | (italic ? kCTFontItalicTrait : 0);
    if (tr) { CTFontRef g = CTFontCreateCopyWithSymbolicTraits(f, 100, 0, tr, tr); if (g) { CFRelease(f); f = g; } }
    double asc = CTFontGetAscent(f), desc = CTFontGetDescent(f);
    double size = height < 0 ? -height : height > 0 ? height * 100.0 / (asc + desc) : 12;   /* Windows: <0 em height, >0 cell height */
    o->font = CTFontCreateCopyWithAttributes(f, size, 0, 0); CFRelease(f);
    o->ascent = (int)ceil(CTFontGetAscent(o->font)); o->descent = (int)ceil(CTFontGetDescent(o->font));
    o->internal_leading = o->ascent + o->descent - (int)lround(size);
    if (o->internal_leading < 0) o->internal_leading = 0;
    UniChar ch[2] = {'x', 'W'}; CGGlyph gl[2]; CGSize adv[2];
    CTFontGetGlyphsForCharacters(o->font, ch, gl, 2); CTFontGetAdvancesForGlyphs(o->font, kCTFontOrientationHorizontal, gl, adv, 2);
    o->avg_w = (int)lround(adv[0].width); o->max_w = (int)lround(adv[1].width);
    return g_new(o);
}
#else
static FT_Library ft_library;
static pthread_once_t font_once = PTHREAD_ONCE_INIT;
static void init_fonts(void) { FT_Init_FreeType(&ft_library); FcInit(); }
static uint32_t make_font(int height, int weight, int italic, const char *face) {
    pthread_once(&font_once, init_fonts); if (!ft_library) return 0;
    GObj *o = calloc(1, sizeof *o); if (!o) return 0;
    o->type = G_FONT; o->height = height; o->weight = weight; o->italic = italic;
    snprintf(o->face, sizeof o->face, "%s", face);
    const char *family = *face ? face : "Arial";
    if (!strcasecmp(face, "ms sans serif") || !strcasecmp(face, "system") || !strcasecmp(face, "ms shell dlg")) family = "sans-serif";
    if (!strcasecmp(face, "fixedsys") || !strcasecmp(face, "terminal")) family = "monospace";
    FcPattern *pattern = FcPatternCreate();
    FcPatternAddString(pattern, FC_FAMILY, (const FcChar8 *)family);
    FcPatternAddInteger(pattern, FC_WEIGHT, weight >= 600 ? FC_WEIGHT_BOLD : FC_WEIGHT_REGULAR);
    FcPatternAddInteger(pattern, FC_SLANT, italic ? FC_SLANT_ITALIC : FC_SLANT_ROMAN);
    FcConfigSubstitute(NULL, pattern, FcMatchPattern); FcDefaultSubstitute(pattern);
    FcResult result; FcPattern *match = FcFontMatch(NULL, pattern, &result); FcChar8 *file = NULL; int index = 0;
    int ok = match && FcPatternGetString(match, FC_FILE, 0, &file) == FcResultMatch;
    if (ok) { FcPatternGetInteger(match, FC_INDEX, 0, &index); ok = !FT_New_Face(ft_library, (const char *)file, index, &o->font); }
    if (match) FcPatternDestroy(match); FcPatternDestroy(pattern);
    if (!ok) { free(o); return 0; }
    double size = height < 0 ? -height : height > 0 ? (double)height * o->font->units_per_EM / (o->font->ascender - o->font->descender) : 12;
    if (size < 1) size = 1;
    FT_Set_Char_Size(o->font, 0, (FT_F26Dot6)lround(size * 64), 72, 72);
    o->ascent = (int)((o->font->size->metrics.ascender + 63) >> 6);
    o->descent = (int)((-o->font->size->metrics.descender + 63) >> 6);
    o->internal_leading = o->ascent + o->descent - (int)lround(size); if (o->internal_leading < 0) o->internal_leading = 0;
    FT_Load_Char(o->font, 'x', FT_LOAD_DEFAULT); o->avg_w = (int)((o->font->glyph->advance.x + 32) >> 6);
    FT_Load_Char(o->font, 'W', FT_LOAD_DEFAULT); o->max_w = (int)((o->font->glyph->advance.x + 32) >> 6);
    return g_new(o);
}
#endif
IMPL(gdi32, CreateFontA) { RET(make_font((int)ARG(0), (int)ARG(4), (int)ARG(5), ARG(13) ? GS(ARG(13)) : ""), 14); }
IMPL(gdi32, CreateFontIndirectA)
{
    uint32_t lf = ARG(0); char face[33]; memcpy(face, GP(lf + 28), 32); face[32] = 0;
    RET(make_font((int)rt_r32(G_MEM, lf), (int)rt_r32(G_MEM, lf + 16), rt_r8(G_MEM, lf + 20), face), 1);
}
static GObj *dc_font(GObj *d) { GObj *f = d ? G(d->fontsel, G_FONT) : 0; if (!f && d) { d->fontsel = make_font(-13, 400, 0, "Arial"); f = G(d->fontsel, G_FONT); } return f; }
IMPL(gdi32, GetTextMetricsA)
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t t = ARG(1); if (!f) RET(0, 2);
    memset(GP(t), 0, 56);
    uint32_t v[11] = {(uint32_t)(f->ascent + f->descent), (uint32_t)f->ascent, (uint32_t)f->descent, (uint32_t)f->internal_leading, 0,
                      (uint32_t)f->avg_w, (uint32_t)f->max_w, (uint32_t)f->weight, 0, 96, 96};
    memcpy(GP(t), v, sizeof v);
    rt_w8(G_MEM, t + 44, 32); rt_w8(G_MEM, t + 45, 255); rt_w8(G_MEM, t + 46, '?'); rt_w8(G_MEM, t + 47, ' ');
    rt_w8(G_MEM, t + 48, (uint8_t)f->italic); rt_w8(G_MEM, t + 51, 0x06);   /* TMPF_VECTOR | TMPF_TRUETYPE */
    RET(1, 2);
}
#ifdef __APPLE__
static double advance(GObj *f, uint16_t ch)
{
    UniChar u = ch; CGGlyph g; CGSize a = {0, 0};
    if (CTFontGetGlyphsForCharacters(f->font, &u, &g, 1)) CTFontGetAdvancesForGlyphs(f->font, kCTFontOrientationHorizontal, &g, &a, 1);
    return a.width;
}
#else
static double advance(GObj *f, uint16_t ch) {
    if (FT_Load_Char(f->font, ch, FT_LOAD_DEFAULT)) return 0;
    return f->font->glyph->advance.x / 64.0;
}
#endif
IMPL(gdi32, GetCharWidthA)
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t first = ARG(1), last = ARG(2), out = ARG(3); if (!f) RET(0, 4);
    for (uint32_t ch = first; ch <= last; ch++) {
        uint16_t w; uint8_t b = (uint8_t)ch; w32_mb_to_wide(1252, &b, 1, &w, 1);
        rt_w32(G_MEM, out + 4 * (ch - first), (uint32_t)lround(advance(f, w)));
    }
    RET(1, 4);
}
/* the pixels text is drawn into, as 0x00RRGGBB rows top-down: a memory bitmap's own, or a DIB section's copied out of
 * guest memory (32, 24 or 16 bits per pixel, either row order) and written back by target_done */
static uint32_t *target_px(GObj *bm)
{
    if (!bm->dib) return bm->px;
    if (bm->dib_bpp != 32 && bm->dib_bpp != 24 && bm->dib_bpp != 16) return 0;
    uint32_t *px = malloc((size_t)bm->bw * (size_t)bm->bh * 4); if (!px) return 0;
    for (int y = 0; y < bm->bh; y++) {
        const uint8_t *row = (const uint8_t *)GP(bm->dib + (uint32_t)(bm->dib_topdown ? y : bm->bh - 1 - y) * bm->dib_stride);
        for (int x = 0; x < bm->bw; x++) {
            uint32_t v;
            if (bm->dib_bpp == 32) memcpy(&v, row + 4 * x, 4);
            else if (bm->dib_bpp == 24) v = row[3 * x] | (uint32_t)row[3 * x + 1] << 8 | (uint32_t)row[3 * x + 2] << 16;
            else { uint16_t h; memcpy(&h, row + 2 * x, 2); v = (uint32_t)(h & 31) << 3 | (uint32_t)((h >> 5) & 31) << 11 | (uint32_t)((h >> 10) & 31) << 19; }
            px[(size_t)y * bm->bw + x] = v & 0xffffff;
        }
    }
    return px;
}
static void target_done(GObj *bm, uint32_t *px)
{
    if (!bm->dib || !px) return;
    for (int y = 0; y < bm->bh; y++) {
        uint8_t *row = (uint8_t *)GP(bm->dib + (uint32_t)(bm->dib_topdown ? y : bm->bh - 1 - y) * bm->dib_stride);
        for (int x = 0; x < bm->bw; x++) {
            uint32_t v = px[(size_t)y * bm->bw + x];
            if (bm->dib_bpp == 32) { uint32_t o; memcpy(&o, row + 4 * x, 4); v = (o & 0xff000000u) | v; memcpy(row + 4 * x, &v, 4); }
            else if (bm->dib_bpp == 24) { row[3 * x] = (uint8_t)v; row[3 * x + 1] = (uint8_t)(v >> 8); row[3 * x + 2] = (uint8_t)(v >> 16); }
            else { uint16_t h = (uint16_t)(((v >> 3) & 31) | (((v >> 11) & 31) << 5) | (((v >> 19) & 31) << 10)); memcpy(row + 2 * x, &h, 2); }
        }
    }
    free(px);
}
/* draw UTF-16 text at (x, y) = top-left of the text cell, in the DC's text colour (and background when OPAQUE) */
#ifdef __APPLE__
static void draw_text(GObj *d, int x, int y, const uint16_t *s, int n)
{
    GObj *bm = G(d->bitmap, G_BITMAP), *f = dc_font(d);
    if (!bm || !f || n <= 0) return;
    uint32_t *px = target_px(bm); if (!px) return;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(px, (size_t)bm->bw, (size_t)bm->bh, 8, (size_t)bm->bw * 4, cs, kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(cs);
    CGContextTranslateCTM(cg, 0, bm->bh); CGContextScaleCTM(cg, 1, -1);                 /* top-down like GDI */
    CGContextSetShouldSmoothFonts(cg, false);
    uint32_t tc = d->text_color;
    CGFloat comps[4] = {(tc & 0xff) / 255.0, ((tc >> 8) & 0xff) / 255.0, ((tc >> 16) & 0xff) / 255.0, 1};
    CFStringRef str = CFStringCreateWithCharacters(0, s, n);
    CGColorRef col = CGColorCreateGenericRGB(comps[0], comps[1], comps[2], 1);
    const void *keys[] = {kCTFontAttributeName, kCTForegroundColorAttributeName}; const void *vals[] = {f->font, col};
    CFDictionaryRef attrs = CFDictionaryCreate(0, keys, vals, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef as = CFAttributedStringCreate(0, str, attrs);
    CTLineRef line = CTLineCreateWithAttributedString(as);
    if (d->bk_mode == 2) {                                                               /* OPAQUE */
        uint32_t bc = d->bk_color; double w = CTLineGetTypographicBounds(line, 0, 0, 0);
        CGContextSetRGBFillColor(cg, (bc & 0xff) / 255.0, ((bc >> 8) & 0xff) / 255.0, ((bc >> 16) & 0xff) / 255.0, 1);
        CGContextFillRect(cg, CGRectMake(x, y, w, f->ascent + f->descent));
    }
    CGContextSetTextMatrix(cg, CGAffineTransformMakeScale(1, -1));
    CGContextSetTextPosition(cg, x, y + f->ascent);
    CTLineDraw(line, cg);
    CFRelease(line); CFRelease(as); CFRelease(attrs); CGColorRelease(col); CFRelease(str); CGContextRelease(cg);
    target_done(bm, px);
}
#else
static uint32_t rgb_from_colorref(uint32_t c) { return ((c & 255) << 16) | (c & 0xff00) | ((c >> 16) & 255); }
static void draw_text(GObj *d, int x, int y, const uint16_t *s, int n) {
    GObj *bm = G(d->bitmap, G_BITMAP), *f = dc_font(d); if (!bm || !f || n <= 0) return;
    uint32_t *px = target_px(bm); if (!px) return;
    double width = 0; for (int i = 0; i < n; ++i) width += advance(f, s[i]);
    uint32_t fg = rgb_from_colorref(d->text_color), bg = rgb_from_colorref(d->bk_color);
    if (d->bk_mode == 2) for (int yy = y; yy < y + f->ascent + f->descent; ++yy)
        for (int xx = x; xx < x + (int)ceil(width); ++xx) if (xx >= 0 && xx < bm->bw && yy >= 0 && yy < bm->bh) px[yy * bm->bw + xx] = bg;
    double pen = x;
    for (int i = 0; i < n; ++i) {
        if (FT_Load_Char(f->font, s[i], FT_LOAD_RENDER | FT_LOAD_TARGET_NORMAL)) continue;
        FT_GlyphSlot g = f->font->glyph; FT_Bitmap *b = &g->bitmap;
        for (unsigned row = 0; row < b->rows; ++row) for (unsigned col = 0; col < b->width; ++col) {
            int xx = (int)lround(pen) + g->bitmap_left + (int)col, yy = y + f->ascent - g->bitmap_top + (int)row;
            if (xx < 0 || xx >= bm->bw || yy < 0 || yy >= bm->bh) continue;
            const unsigned char *src = b->buffer + (b->pitch >= 0 ? row : b->rows - 1 - row) * abs(b->pitch);
            unsigned a = b->pixel_mode == FT_PIXEL_MODE_MONO ? ((src[col / 8] >> (7 - col % 8)) & 1) * 255 : src[col];
            uint32_t old = px[yy * bm->bw + xx], color = 0;
            for (int shift = 0; shift <= 16; shift += 8) color |= ((((fg >> shift) & 255) * a + ((old >> shift) & 255) * (255 - a) + 127) / 255) << shift;
            px[yy * bm->bw + xx] = color;
        }
        pen += g->advance.x / 64.0;
    }
    target_done(bm, px);
}
#endif
static int ext_text_out(GObj *d, int x, int y, uint32_t options, uint32_t rect, const uint16_t *s, int n, uint32_t dx);
IMPL(gdi32, ExtTextOutA)
{
    GObj *d = dc_of(ARG(0)); uint32_t s = ARG(5); int n = (int)ARG(6); if (n > 1024) n = 1024;
    if (!d) RET(0, 8);
    uint16_t w[1024];
    if (s && n > 0) {
        if (ARG(3) & 0x10) for (int k = 0; k < n; k++) w[k] = rt_r8(G_MEM, s + (uint32_t)k);   /* ETO_GLYPH_INDEX: bytes are indices */
        else w32_mb_to_wide(1252, (const uint8_t *)GP(s), n, w, n);
    }
    if (ARG(3) || ARG(7)) RET((uint32_t)ext_text_out(d, (int)ARG(1), (int)ARG(2), ARG(3), ARG(4), s ? w : 0, n, ARG(7)), 8);
    if (s && n > 0) draw_text(d, (int)ARG(1), (int)ARG(2), w, n);
    RET(1, 8);
}
IMPL(gdi32, TextOutW)
{
    GObj *d = dc_of(ARG(0)); int n = (int)ARG(4);
    if (d && n > 0) draw_text(d, (int)ARG(1), (int)ARG(2), GW(ARG(3)), n);
    RET(1, 5);
}
IMPL(gdi32, GetPixel)
{
    GObj *d = dc_of(ARG(0)); GObj *bm = d ? G(d->bitmap, G_BITMAP) : 0; int x = (int)ARG(1), y = (int)ARG(2);
    if (!bm || x < 0 || y < 0 || x >= bm->bw || y >= bm->bh) RET(0xffffffffu, 3);
    uint32_t p = bm->px[(size_t)y * bm->bw + x];                                         /* BGRX in memory */
    RET(((p >> 16) & 0xff) | (p & 0xff00) | ((p & 0xff) << 16), 3);                      /* COLORREF 0x00BBGGRR */
}
/* (dc, BITMAPINFO *, usage, void **bits, section, offset): a bitmap whose pixels the game reads and writes itself */
IMPL(gdi32, CreateDIBSection)
{
    uint32_t bi = ARG(1), out = ARG(3);
    int32_t w = (int32_t)rt_r32(G_MEM, bi + 4), h = (int32_t)rt_r32(G_MEM, bi + 8); uint32_t bpp = rt_r16(G_MEM, bi + 14);
    if (w <= 0 || !h || w > 8192 || h > 8192 || h < -8192 || (bpp != 8 && bpp != 16 && bpp != 24 && bpp != 32)) { if (out) rt_w32(G_MEM, out, 0); RET(0, 6); }
    uint32_t stride = ((uint32_t)w * bpp + 31) / 32 * 4, size = stride * (uint32_t)(h < 0 ? -h : h);
    uint32_t mem = heap_alloc(w32_process_heap, 8, size); if (!mem) { if (out) rt_w32(G_MEM, out, 0); RET(0, 6); }
    GObj *o = calloc(1, sizeof *o); o->type = G_BITMAP; o->bw = w; o->bh = h < 0 ? -h : h;
    o->dib = mem; o->dib_stride = stride; o->dib_bpp = bpp; o->dib_topdown = h < 0;
    if (out) rt_w32(G_MEM, out, mem);
    RET(g_new(o), 6);
}
/* (object, size, buffer): BITMAP (24 bytes), DIBSECTION (84) for a DIB section */
IMPL(gdi32, GetObjectA)
{
    GObj *o = G(ARG(0), 0); uint32_t n = ARG(1), out = ARG(2);
    if (!o || o->type != G_BITMAP) RET(0, 3);
    uint32_t bpp = o->dib ? o->dib_bpp : 32, stride = o->dib ? o->dib_stride : (uint32_t)o->bw * 4;
    if (!out) RET(o->dib ? 84 : 24, 3);
    if (n < 24) RET(0, 3);
    uint32_t bm[6] = {0, (uint32_t)o->bw, (uint32_t)o->bh, stride, 1 | (bpp << 16), o->dib};
    memcpy(GP(out), bm, 24);
    if (!o->dib || n < 84) RET(24, 3);
    uint32_t ih[10] = {40, (uint32_t)o->bw, o->dib_topdown ? (uint32_t)-o->bh : (uint32_t)o->bh, 1 | (bpp << 16), 0, stride * (uint32_t)o->bh, 0, 0, 0, 0};
    memcpy(GP(out + 24), ih, 40); memset(GP(out + 64), 0, 20);
    RET(84, 3);
}
IMPL(gdi32, GetDIBits)
{
    GObj *bm = G(ARG(1), G_BITMAP); uint32_t start = ARG(2), lines = ARG(3), bits = ARG(4), bi = ARG(5);
    if (!bm) RET(0, 7);
    if (bm->dib && bits) {                                   /* a DIB section: its rows as they are (same depth only) */
        uint16_t want = (uint16_t)rt_r16(G_MEM, bi + 14); int32_t hh = (int32_t)rt_r32(G_MEM, bi + 8);
        if (want != bm->dib_bpp) { fprintf(stderr, "w32: GetDIBits of a %u-bpp DIB section as %u bpp\n", bm->dib_bpp, want); RET(0, 7); }
        for (uint32_t k = 0; k < lines && start + k < (uint32_t)bm->bh; k++) {
            int row = (hh < 0) == bm->dib_topdown ? (int)(start + k) : bm->bh - 1 - (int)(start + k);   /* scan line order as asked */
            memcpy(GP(bits + k * bm->dib_stride), GP(bm->dib + (uint32_t)row * bm->dib_stride), bm->dib_stride);
        }
        RET(lines, 7);
    }
    int32_t h = (int32_t)rt_r32(G_MEM, bi + 8); uint16_t bpp = (uint16_t)rt_r16(G_MEM, bi + 14);
    if (!bits) {                                                                          /* fill in the header */
        rt_w32(G_MEM, bi + 4, (uint32_t)bm->bw); rt_w32(G_MEM, bi + 8, (uint32_t)bm->bh); rt_w16(G_MEM, bi + 12, 1);
        rt_w16(G_MEM, bi + 14, 32); rt_w32(G_MEM, bi + 16, 0); rt_w32(G_MEM, bi + 20, (uint32_t)(bm->bw * bm->bh * 4));
        RET((uint32_t)bm->bh, 7);
    }
    if (bpp != 32 && bpp != 24) { fprintf(stderr, "w32: GetDIBits %u bpp not supported\n", bpp); RET(0, 7); }
    int stride = ((bm->bw * (bpp / 8)) + 3) & ~3, topdown = h < 0;
    for (uint32_t k = 0; k < lines && start + k < (uint32_t)bm->bh; k++) {
        int row = topdown ? (int)(start + k) : bm->bh - 1 - (int)(start + k);
        uint8_t *dst = (uint8_t *)GP(bits + k * (uint32_t)stride); const uint32_t *src = bm->px + (size_t)row * bm->bw;
        for (int x = 0; x < bm->bw; x++) {
            if (bpp == 32) memcpy(dst + 4 * x, &src[x], 4);
            else { dst[3 * x] = (uint8_t)src[x]; dst[3 * x + 1] = (uint8_t)(src[x] >> 8); dst[3 * x + 2] = (uint8_t)(src[x] >> 16); }
        }
    }
    RET(lines, 7);
}

/* AddFontResourceA(file): a font the game ships (Freedom Force vs the 3rd Reich's), made available to CreateFont for
 * this process (Core Text on the Mac); the count of fonts added, 0 if the file can't be read */
IMPL(gdi32, AddFontResourceA)
{
    char host[2048]; if (!ARG(0) || w32_host_path(GS(ARG(0)), host, sizeof host, 0)) RET(0, 1);
#ifdef __APPLE__
    CFURLRef u = CFURLCreateFromFileSystemRepresentation(0, (const UInt8 *)host, (CFIndex)strlen(host), false);
    if (!u) RET(0, 1);
    CFErrorRef err = 0; bool ok = CTFontManagerRegisterFontsForURL(u, kCTFontManagerScopeProcess, &err);
    if (!ok && err) { CFIndex code = CFErrorGetCode(err); CFRelease(err); if (code == kCTFontManagerErrorAlreadyRegistered) ok = true; }
    CFRelease(u);
    if (getenv("W32_FONTLOG")) fprintf(stderr, "gdi: AddFontResourceA(%s) -> %d\n", host, ok);
    RET(ok ? 1 : 0, 1);
#else
    FcConfigAppFontAddFile(FcConfigGetCurrent(), (const FcChar8 *)host); RET(1, 1);
#endif
}
IMPL(gdi32, RemoveFontResourceA) { RET(1, 1); }

/* ---- the wide and remaining text calls (Freedom Force vs the 3rd Reich, Python's console module) ---- */
IMPL(gdi32, CreateFontIndirectW)
{
    uint32_t lf = ARG(0); char face[33]; int k = 0;
    for (; k < 32; k++) { uint16_t ch = rt_r16(G_MEM, lf + 28 + 2 * (uint32_t)k); if (!ch) break; face[k] = ch < 128 ? (char)ch : '?'; }
    face[k] = 0;
    RET(make_font((int)rt_r32(G_MEM, lf), (int)rt_r32(G_MEM, lf + 16), rt_r8(G_MEM, lf + 20), face), 1);
}
IMPL(gdi32, GetTextMetricsW)                               /* TEXTMETRICW: the same eleven values, then WCHARs for the characters */
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t t = ARG(1); if (!f) RET(0, 2);
    memset(GP(t), 0, 60);
    uint32_t v[11] = {(uint32_t)(f->ascent + f->descent), (uint32_t)f->ascent, (uint32_t)f->descent, (uint32_t)f->internal_leading, 0,
                      (uint32_t)f->avg_w, (uint32_t)f->max_w, (uint32_t)f->weight, 0, 96, 96};
    memcpy(GP(t), v, sizeof v);
    rt_w16(G_MEM, t + 44, 32); rt_w16(G_MEM, t + 46, 0xfffd); rt_w16(G_MEM, t + 48, '?'); rt_w16(G_MEM, t + 50, ' ');
    rt_w8(G_MEM, t + 52, (uint8_t)f->italic); rt_w8(G_MEM, t + 55, 0x06);
    RET(1, 2);
}
static int ext_text_out(GObj *d, int x, int y, uint32_t options, uint32_t rect, const uint16_t *s, int n, uint32_t dx);
IMPL(gdi32, ExtTextOutW)                                   /* (dc, x, y, options, RECT *, string, count, int *dx) */
{
    GObj *d = dc_of(ARG(0)); int n = (int)ARG(6); if (n > 1024) n = 1024;
    if (!d) RET(0, 8);
    if (ARG(3) || ARG(7)) RET((uint32_t)ext_text_out(d, (int)ARG(1), (int)ARG(2), ARG(3), ARG(4), ARG(5) ? GW(ARG(5)) : 0, n, ARG(7)), 8);
    if (ARG(5) && n > 0) draw_text(d, (int)ARG(1), (int)ARG(2), GW(ARG(5)), n);
    RET(1, 8);
}
static void text_extent(GObj *f, const uint16_t *s, int n, uint32_t out)
{
    double w = 0; for (int k = 0; k < n; k++) w += advance(f, s[k]);
    rt_w32(G_MEM, out, (uint32_t)lround(w)); rt_w32(G_MEM, out + 4, (uint32_t)(f->ascent + f->descent));
}
IMPL(gdi32, GetTextExtentPoint32A)                         /* (dc, string, count, SIZE *) */
{
    GObj *f = dc_font(dc_of(ARG(0))); int n = (int)ARG(2); if (!f || n < 0) RET(0, 4);
    uint16_t w[1024]; if (n > 1024) n = 1024; w32_mb_to_wide(1252, (const uint8_t *)GP(ARG(1)), n, w, n);
    text_extent(f, w, n, ARG(3)); RET(1, 4);
}
IMPL(gdi32, GetObjectW) { void imp_gdi32_GetObjectA(Ctx *); imp_gdi32_GetObjectA(c); }   /* (bitmaps: the same structures) */
IMPL(gdi32, SetMapMode) { RET(1, 2); }                     /* MM_TEXT before and after: the games draw in pixels */
IMPL(gdi32, SetTextAlign) { RET(0, 2); }                   /* TA_TOP | TA_LEFT */
IMPL(gdi32, MoveToEx) { if (ARG(3)) { rt_w32(G_MEM, ARG(3), 0); rt_w32(G_MEM, ARG(3) + 4, 0); } RET(1, 4); }
IMPL(gdi32, GetFontLanguageInfo) { RET(0, 1); }            /* no special placement: callers draw the plain string */

/* ---- glyph-level calls: D3DX's ID3DXFont (Freedom Force vs the 3rd Reich) looks up GetCharABCWidthsI and builds its
 * glyph textures from glyph indices, ABC widths and GetGlyphOutline's grey bitmaps ---- */
/* a glyph's black box in pixels: left edge (x0), top above the baseline (y1), width and height; its advance */
typedef struct GlyphBox { int x0, y1, w, h; double adv; } GlyphBox;
#ifdef __APPLE__
static uint16_t glyph_of(GObj *f, uint16_t ch) { UniChar u = ch; CGGlyph g = 0; return CTFontGetGlyphsForCharacters(f->font, &u, &g, 1) ? g : 0; }
static int glyph_exists(GObj *f, uint16_t ch) { UniChar u = ch; CGGlyph g = 0; return CTFontGetGlyphsForCharacters(f->font, &u, &g, 1) && g; }
static GlyphBox glyph_box(GObj *f, uint16_t g)
{
    CGGlyph gl = g; CGRect r = CTFontGetBoundingRectsForGlyphs(f->font, kCTFontOrientationHorizontal, &gl, 0, 1);
    CGSize a = {0, 0}; CTFontGetAdvancesForGlyphs(f->font, kCTFontOrientationHorizontal, &gl, &a, 1);
    GlyphBox b = {0, 0, 0, 0, a.width};
    if (r.size.width > 0 && r.size.height > 0) {
        int x0 = (int)floor(r.origin.x), x1 = (int)ceil(r.origin.x + r.size.width);
        int y0 = (int)floor(r.origin.y), y1 = (int)ceil(r.origin.y + r.size.height);
        b.x0 = x0; b.y1 = y1; b.w = x1 - x0; b.h = y1 - y0;
    }
    return b;
}
/* the glyph's coverage, 0..255, rows top-down (stride bytes apart) */
static void glyph_coverage(GObj *f, uint16_t g, const GlyphBox *b, uint8_t *out, int stride)
{
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceGray();
    CGContextRef cg = CGBitmapContextCreate(out, (size_t)b->w, (size_t)b->h, 8, (size_t)stride, cs, kCGImageAlphaNone);
    CGColorSpaceRelease(cs);
    if (!cg) return;
    CGContextSetGrayFillColor(cg, 1, 1);
    CGContextSetShouldAntialias(cg, true); CGContextSetShouldSmoothFonts(cg, false);
    CGGlyph gl = g; CGPoint at = CGPointMake(-b->x0, -(b->y1 - b->h));       /* the baseline in the bitmap */
    CTFontDrawGlyphs(f->font, &gl, &at, 1, cg);
    CGContextRelease(cg);
}
#else
static uint16_t glyph_of(GObj *f, uint16_t ch) { return (uint16_t)FT_Get_Char_Index(f->font, ch); }
static int glyph_exists(GObj *f, uint16_t ch) { return FT_Get_Char_Index(f->font, ch) != 0; }
static GlyphBox glyph_box(GObj *f, uint16_t g)
{
    GlyphBox b = {0, 0, 0, 0, 0};
    if (FT_Load_Glyph(f->font, g, FT_LOAD_RENDER)) return b;
    FT_GlyphSlot s = f->font->glyph;
    b.adv = s->advance.x / 64.0; b.x0 = s->bitmap_left; b.y1 = s->bitmap_top; b.w = (int)s->bitmap.width; b.h = (int)s->bitmap.rows;
    return b;
}
static void glyph_coverage(GObj *f, uint16_t g, const GlyphBox *b, uint8_t *out, int stride)
{
    if (FT_Load_Glyph(f->font, g, FT_LOAD_RENDER)) return;
    FT_Bitmap *bm = &f->font->glyph->bitmap;
    for (int y = 0; y < b->h && y < (int)bm->rows; y++)
        for (int x = 0; x < b->w && x < (int)bm->width; x++) {
            const unsigned char *src = bm->buffer + (bm->pitch >= 0 ? y : (int)bm->rows - 1 - y) * abs(bm->pitch);
            out[y * stride + x] = bm->pixel_mode == FT_PIXEL_MODE_MONO ? ((src[x / 8] >> (7 - x % 8)) & 1) * 255 : src[x];
        }
}
#endif
static uint16_t char_of_a(uint32_t ch) { uint16_t w = 0; uint8_t b = (uint8_t)ch; w32_mb_to_wide(1252, &b, 1, &w, 1); return w; }
static void put_abc(uint32_t out, GObj *f, uint16_t g)            /* ABC: int abcA, UINT abcB, int abcC */
{
    GlyphBox b = glyph_box(f, g); int adv = (int)lround(b.adv);
    int A = b.w ? b.x0 : 0, B = b.w;
    rt_w32(G_MEM, out, (uint32_t)A); rt_w32(G_MEM, out + 4, (uint32_t)B); rt_w32(G_MEM, out + 8, (uint32_t)(adv - A - B));
}
IMPL(gdi32, GetCharABCWidthsW)                                     /* (dc, first, last, ABC *) */
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t first = ARG(1), last = ARG(2), out = ARG(3);
    if (!f || !out || last < first) RET(0, 4);
    for (uint32_t ch = first; ch <= last; ch++) put_abc(out + 12 * (ch - first), f, glyph_of(f, (uint16_t)ch));
    RET(1, 4);
}
IMPL(gdi32, GetCharABCWidthsA)
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t first = ARG(1), last = ARG(2), out = ARG(3);
    if (!f || !out || last < first) RET(0, 4);
    for (uint32_t ch = first; ch <= last; ch++) put_abc(out + 12 * (ch - first), f, glyph_of(f, char_of_a(ch)));
    RET(1, 4);
}
IMPL(gdi32, GetCharABCWidthsI)                                     /* (dc, first index, count, indices or NULL, ABC *) */
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t first = ARG(1), n = ARG(2), gi = ARG(3), out = ARG(4);
    if (!f || !out) RET(0, 5);
    for (uint32_t k = 0; k < n; k++) put_abc(out + 12 * k, f, gi ? rt_r16(G_MEM, gi + 2 * k) : (uint16_t)(first + k));
    RET(1, 5);
}
static uint32_t glyph_indices(GObj *f, const uint16_t *s, uint32_t n, uint32_t out, uint32_t flags)
{
    for (uint32_t k = 0; k < n; k++) {
        uint16_t g = glyph_exists(f, s[k]) ? glyph_of(f, s[k]) : (flags & 1) ? 0xffff : 0;   /* GGI_MARK_NONEXISTING_GLYPHS */
        rt_w16(G_MEM, out + 2 * k, g);
    }
    return n;
}
IMPL(gdi32, GetGlyphIndicesW)                                      /* (dc, string, count, WORD *, flags) */
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t n = ARG(2);
    if (!f || !ARG(1) || !ARG(3)) RET(0xffffffffu, 5);
    RET(glyph_indices(f, GW(ARG(1)), n, ARG(3), ARG(4)), 5);
}
IMPL(gdi32, GetGlyphIndicesA)
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t n = ARG(2);
    if (!f || !ARG(1) || !ARG(3)) RET(0xffffffffu, 5);
    uint16_t w[1024]; if (n > 1024) n = 1024;
    w32_mb_to_wide(1252, (const uint8_t *)GP(ARG(1)), (int)n, w, (int)n);
    RET(glyph_indices(f, w, n, ARG(3), ARG(4)), 5);
}
/* GetGlyphOutline: GGO_METRICS, GGO_BITMAP (1 bit per pixel) and GGO_GRAY2/4/8_BITMAP (0..4/16/64), rows padded to 4
 * bytes, top row first; GGO_GLYPH_INDEX takes a glyph index. GGO_NATIVE and GGO_BEZIER (outlines) are not offered. */
static uint32_t glyph_outline(GObj *f, uint16_t g, uint32_t fmt, uint32_t gm, uint32_t size, uint32_t buf)
{
    uint32_t kind = fmt & ~0x80u;
    if (kind != 0 && kind != 1 && (kind < 4 || kind > 6)) return 0xffffffffu;      /* GDI_ERROR */
    GlyphBox b = glyph_box(f, g);
    if (gm) {                                                          /* GLYPHMETRICS */
        rt_w32(G_MEM, gm, b.w ? (uint32_t)b.w : 1); rt_w32(G_MEM, gm + 4, b.h ? (uint32_t)b.h : 1);
        rt_w32(G_MEM, gm + 8, (uint32_t)b.x0); rt_w32(G_MEM, gm + 12, (uint32_t)b.y1);
        rt_w16(G_MEM, gm + 16, (uint16_t)lround(b.adv)); rt_w16(G_MEM, gm + 18, 0);
    }
    if (kind == 0) return 0;
    if (!b.w || !b.h) return 0;                                        /* (a space: no bits) */
    uint32_t stride = kind == 1 ? ((uint32_t)b.w + 31) / 32 * 4 : ((uint32_t)b.w + 3) & ~3u, need = stride * (uint32_t)b.h;
    if (!buf || !size) return need;
    if (size < need) return 0xffffffffu;
    int cstride = (b.w + 3) & ~3; uint8_t *cov = calloc((size_t)cstride * (size_t)b.h, 1);
    if (!cov) return 0xffffffffu;
    glyph_coverage(f, g, &b, cov, cstride);
    uint8_t *dst = (uint8_t *)GP(buf); memset(dst, 0, need);
    int levels = kind == 4 ? 4 : kind == 5 ? 16 : 64;
    for (int y = 0; y < b.h; y++)
        for (int x = 0; x < b.w; x++) {
            unsigned c = cov[y * cstride + x];
            if (kind == 1) { if (c >= 128) dst[y * stride + x / 8] |= (uint8_t)(0x80 >> (x % 8)); }
            else dst[y * stride + x] = (uint8_t)((c * (unsigned)levels + 127) / 255);
        }
    free(cov);
    return need;
}
IMPL(gdi32, GetGlyphOutlineW)                                      /* (dc, char, format, GLYPHMETRICS *, size, buffer, MAT2 *) */
{
    GObj *f = dc_font(dc_of(ARG(0))); if (!f) RET(0xffffffffu, 7);
    uint16_t g = (ARG(2) & 0x80) ? (uint16_t)ARG(1) : glyph_of(f, (uint16_t)ARG(1));
    RET(glyph_outline(f, g, ARG(2), ARG(3), ARG(4), ARG(5)), 7);
}
IMPL(gdi32, GetGlyphOutlineA)
{
    GObj *f = dc_font(dc_of(ARG(0))); if (!f) RET(0xffffffffu, 7);
    uint16_t g = (ARG(2) & 0x80) ? (uint16_t)ARG(1) : glyph_of(f, char_of_a(ARG(1)));
    RET(glyph_outline(f, g, ARG(2), ARG(3), ARG(4), ARG(5)), 7);
}
IMPL(gdi32, GetCharWidth32A) { void imp_gdi32_GetCharWidthA(Ctx *); imp_gdi32_GetCharWidthA(c); }
IMPL(gdi32, GetCharWidthW)                                         /* (dc, first, last, int *) */
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t first = ARG(1), last = ARG(2), out = ARG(3);
    if (!f || !out || last < first) RET(0, 4);
    for (uint32_t ch = first; ch <= last; ch++) rt_w32(G_MEM, out + 4 * (ch - first), (uint32_t)lround(advance(f, (uint16_t)ch)));
    RET(1, 4);
}
IMPL(gdi32, GetCharWidth32W) { void imp_gdi32_GetCharWidthW(Ctx *); imp_gdi32_GetCharWidthW(c); }
IMPL(gdi32, GetCharWidthI)                                         /* (dc, first index, count, indices or NULL, int *) */
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t first = ARG(1), n = ARG(2), gi = ARG(3), out = ARG(4);
    if (!f || !out) RET(0, 5);
    for (uint32_t k = 0; k < n; k++) {
        GlyphBox b = glyph_box(f, gi ? rt_r16(G_MEM, gi + 2 * k) : (uint16_t)(first + k));
        rt_w32(G_MEM, out + 4 * k, (uint32_t)lround(b.adv));
    }
    RET(1, 5);
}
/* GetFontUnicodeRanges(dc, GLYPHSET *): {cbThis, flAccel, cGlyphsSupported, cRanges, {WCHAR low; USHORT count}[]}; with
 * no buffer, the size it needs. The ranges of the Basic Multilingual Plane the font has glyphs for. */
IMPL(gdi32, GetFontUnicodeRanges)
{
    GObj *f = dc_font(dc_of(ARG(0))); uint32_t out = ARG(1); if (!f) RET(0, 2);
    static uint8_t has[0x10000];
#ifdef __APPLE__
    static UniChar all[0x10000]; static CGGlyph gl[0x10000];
    for (int k = 0; k < 0x10000; k++) all[k] = (k >= 0xd800 && k < 0xe000) ? 0 : (UniChar)k;
    memset(gl, 0, sizeof gl); CTFontGetGlyphsForCharacters(f->font, all, gl, 0x10000);
    for (int k = 0; k < 0x10000; k++) has[k] = k >= 0x20 && !(k >= 0xd800 && k < 0xe000) && gl[k] != 0;
#else
    for (int k = 0; k < 0x10000; k++) has[k] = k >= 0x20 && !(k >= 0xd800 && k < 0xe000) && FT_Get_Char_Index(f->font, (FT_ULong)k) != 0;
#endif
    uint32_t nr = 0, total = 0;
    for (int k = 0; k < 0x10000;) {
        if (!has[k]) { k++; continue; }
        int e = k; while (e < 0x10000 && has[e] && e - k < 0xffff) e++;
        if (out) { rt_w16(G_MEM, out + 16 + 4 * nr, (uint16_t)k); rt_w16(G_MEM, out + 18 + 4 * nr, (uint16_t)(e - k)); }
        nr++; total += (uint32_t)(e - k); k = e;
    }
    uint32_t size = 16 + 4 * nr;
    if (out) { rt_w32(G_MEM, out, size); rt_w32(G_MEM, out + 4, 0); rt_w32(G_MEM, out + 8, total); rt_w32(G_MEM, out + 12, nr); }
    RET(size, 2);
}

/* glyphs at given pen positions (x of each glyph's origin, baseline y), in the DC's text colour */
#ifdef __APPLE__
static void draw_glyphs(GObj *d, GObj *f, uint32_t *px, int w, int h, const uint16_t *gl, const double *pos, int n, double base)
{
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(px, (size_t)w, (size_t)h, 8, (size_t)w * 4, cs, kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(cs);
    if (!cg) return;
    CGContextTranslateCTM(cg, 0, h); CGContextScaleCTM(cg, 1, -1);
    CGContextSetShouldSmoothFonts(cg, false);
    uint32_t tc = d->text_color;
    CGContextSetRGBFillColor(cg, (tc & 0xff) / 255.0, ((tc >> 8) & 0xff) / 255.0, ((tc >> 16) & 0xff) / 255.0, 1);
    CGContextSetTextMatrix(cg, CGAffineTransformMakeScale(1, -1));
    CGGlyph g[1024]; CGPoint p[1024];
    for (int k = 0; k < n; k++) { g[k] = gl[k]; p[k] = CGPointMake(pos[k], -base); }   /* (text space: the text matrix flips y back) */
    CTFontDrawGlyphs(f->font, g, p, (size_t)n, cg);
    CGContextRelease(cg);
}
#else
static void draw_glyphs(GObj *d, GObj *f, uint32_t *px, int w, int h, const uint16_t *gl, const double *pos, int n, double base)
{
    uint32_t tc = d->text_color, fg = ((tc & 255) << 16) | (tc & 0xff00) | ((tc >> 16) & 255);
    for (int i = 0; i < n; i++) {
        if (FT_Load_Glyph(f->font, gl[i], FT_LOAD_RENDER)) continue;
        FT_GlyphSlot g = f->font->glyph; FT_Bitmap *b = &g->bitmap;
        for (unsigned row = 0; row < b->rows; row++) for (unsigned col = 0; col < b->width; col++) {
            int xx = (int)lround(pos[i]) + g->bitmap_left + (int)col, yy = (int)lround(base) - g->bitmap_top + (int)row;
            if (xx < 0 || xx >= w || yy < 0 || yy >= h) continue;
            const unsigned char *src = b->buffer + (b->pitch >= 0 ? row : b->rows - 1 - row) * abs(b->pitch);
            unsigned a = b->pixel_mode == FT_PIXEL_MODE_MONO ? ((src[col / 8] >> (7 - col % 8)) & 1) * 255 : src[col];
            uint32_t old = px[yy * w + xx], color = 0;
            for (int shift = 0; shift <= 16; shift += 8) color |= ((((fg >> shift) & 255) * a + ((old >> shift) & 255) * (255 - a) + 127) / 255) << shift;
            px[yy * w + xx] = color;
        }
    }
}
#endif
/* ExtTextOut with options: ETO_OPAQUE (2) fills the rectangle with the background colour, ETO_GLYPH_INDEX (0x10) takes
 * glyph indices, dx gives each character's advance. (ETO_CLIPPED is not applied: text stays inside the bitmap.) */
static int ext_text_out(GObj *d, int x, int y, uint32_t options, uint32_t rect, const uint16_t *s, int n, uint32_t dx)
{
    GObj *bm = G(d->bitmap, G_BITMAP), *f = dc_font(d);
    if (!bm || !f) return 1;
    uint32_t *px = target_px(bm); if (!px) return 1;
    if ((options & 2) && rect) {                                    /* ETO_OPAQUE */
        int l = (int)rt_r32(G_MEM, rect), t = (int)rt_r32(G_MEM, rect + 4), r = (int)rt_r32(G_MEM, rect + 8), b = (int)rt_r32(G_MEM, rect + 12);
        uint32_t bc = d->bk_color, v = ((bc & 255) << 16) | (bc & 0xff00) | ((bc >> 16) & 255);
        for (int yy = t < 0 ? 0 : t; yy < b && yy < bm->bh; yy++) for (int xx = l < 0 ? 0 : l; xx < r && xx < bm->bw; xx++) px[(size_t)yy * bm->bw + xx] = v;
    }
    if (s && n > 0) {
        uint16_t gl[1024]; double pos[1024], pen = x;
        for (int k = 0; k < n; k++) {
            gl[k] = (options & 0x10) ? s[k] : glyph_of(f, s[k]);
            pos[k] = pen;
            pen += dx ? (double)(int32_t)rt_r32(G_MEM, dx + 4 * (uint32_t)k) : glyph_box(f, gl[k]).adv;
        }
        if (d->bk_mode == 2 || ((options & 2) && !rect)) {          /* OPAQUE: the background behind the text cell */
            uint32_t bc = d->bk_color, v = ((bc & 255) << 16) | (bc & 0xff00) | ((bc >> 16) & 255);
            for (int yy = y < 0 ? 0 : y; yy < y + f->ascent + f->descent && yy < bm->bh; yy++)
                for (int xx = x < 0 ? 0 : x; xx < (int)ceil(pen) && xx < bm->bw; xx++) px[(size_t)yy * bm->bw + xx] = v;
        }
        draw_glyphs(d, f, px, bm->bw, bm->bh, gl, pos, n, y + f->ascent);
        if (getenv("W32_FONTLOG")) {
            int lit = 0; for (int k = 0; k < bm->bw * bm->bh; k++) lit += (px[k] & 0xffffff) != 0;
            char real[128] = "?";
#ifdef __APPLE__
            CFStringRef nm = CTFontCopyFullName(f->font); if (nm) { CFStringGetCString(nm, real, sizeof real, kCFStringEncodingUTF8); CFRelease(nm); }
#endif
            fprintf(stderr, "gdi: ExtTextOut %d glyph(s) [%u] at %d,%d options %x into %dx%d %s (%u bpp, %s): %d pixels lit; colour %06x bk %06x mode %d; face '%s' -> '%s' height %d\n",
                    n, gl[0], x, y, options, bm->bw, bm->bh, bm->dib ? "DIB" : "bitmap", bm->dib_bpp, bm->dib_topdown ? "top-down" : "bottom-up", lit, d->text_color, d->bk_color, d->bk_mode, f->face, real, f->height);
        }
    }
    target_done(bm, px);
    return 1;
}
/* GetCharacterPlacement(dc, string, count, max extent, GCP_RESULTS *, flags): left-to-right text with no shaping:
 * each character's glyph, advance and caret position. Returns the extent (width | height << 16). GCP_RESULTS:
 * {lStructSize, lpOutString, lpOrder, lpDx, lpCaretPos, lpClass, lpGlyphs, nGlyphs, nMaxFit} */
static uint32_t char_placement(GObj *f, const uint16_t *s, int n, int max_extent, uint32_t r, uint32_t flags, int wide, uint32_t src)
{
    int cap = n;
    if (r) { int g = (int)rt_r32(G_MEM, r + 28); if (g > 0 && g < cap) cap = g; }
    double pen = 0; int fit = 0;
    for (int k = 0; k < n; k++) {
        uint16_t g = glyph_of(f, s[k]); int adv = (int)lround(glyph_box(f, g).adv);
        if (r && k < cap) {
            uint32_t o;
            if ((o = rt_r32(G_MEM, r + 4))) { if (wide) rt_w16(G_MEM, o + 2 * (uint32_t)k, s[k]); else rt_w8(G_MEM, o + (uint32_t)k, rt_r8(G_MEM, src + (uint32_t)k)); }
            if ((o = rt_r32(G_MEM, r + 8))) rt_w32(G_MEM, o + 4 * (uint32_t)k, (uint32_t)k);
            if ((o = rt_r32(G_MEM, r + 12))) rt_w32(G_MEM, o + 4 * (uint32_t)k, (uint32_t)adv);
            if ((o = rt_r32(G_MEM, r + 16))) rt_w32(G_MEM, o + 4 * (uint32_t)k, (uint32_t)lround(pen));
            if ((o = rt_r32(G_MEM, r + 20))) rt_w8(G_MEM, o + (uint32_t)k, 1);          /* GCPCLASS_LATIN */
            if ((o = rt_r32(G_MEM, r + 24))) rt_w16(G_MEM, o + 2 * (uint32_t)k, g);
        }
        pen += adv;
        if (!(flags & 0x100000) || max_extent < 0 || pen <= max_extent) fit = k + 1;   /* GCP_MAXEXTENT */
    }
    if (r) { rt_w32(G_MEM, r + 28, (uint32_t)(cap < n ? cap : n)); rt_w32(G_MEM, r + 32, (uint32_t)fit); }
    uint32_t w = (uint32_t)lround(pen), h = (uint32_t)(f->ascent + f->descent);
    return (w & 0xffff) | (h << 16);
}
IMPL(gdi32, GetCharacterPlacementW)
{
    GObj *f = dc_font(dc_of(ARG(0))); int n = (int)ARG(2); if (!f || n < 0) RET(0, 6);
    if (n > 1024) n = 1024;
    RET(char_placement(f, ARG(1) ? GW(ARG(1)) : (const uint16_t *)"", ARG(1) ? n : 0, (int)ARG(3), ARG(4), ARG(5), 1, 0), 6);
}
IMPL(gdi32, GetCharacterPlacementA)
{
    GObj *f = dc_font(dc_of(ARG(0))); int n = (int)ARG(2); if (!f || n < 0) RET(0, 6);
    if (n > 1024) n = 1024;
    uint16_t w[1024]; if (ARG(1) && n) w32_mb_to_wide(1252, (const uint8_t *)GP(ARG(1)), n, w, n);
    RET(char_placement(f, w, ARG(1) ? n : 0, (int)ARG(3), ARG(4), ARG(5), 0, ARG(1)), 6);
}
