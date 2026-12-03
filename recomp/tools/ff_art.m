// ff_art <work folder> <art folder>: composes what tools/ff_art.py took from the player's game into the launch window's
// art (install.sh). Build: clang -fobjc-arc -framework AppKit. The main menu's 3 x 2 tile scenes become one picture each,
// cut to the band the menu shows (the tiles above and below hold the menu's black bars):
//   heroes.png   the team, with transparency      nebula.png  the pink nebula behind them
//   blue.png     the Load Game screen's nebula     logo.png    the logo: Steam's if fetched, else the game's two tiles
//   keyart.jpg   GOG Galaxy's banner, copied as it is   card.jpg    the GOG store screenshot for the game's card
//   keyart-hd.jpg  Freedom Force's banner in full colour, copied as it is
//   hero.png     Freedom Force vs the 3rd Reich: its main menu (menu3r/*.dds, the layers of mg_ff_team_main) put
//                together as the game shows it, wider, the heroes to the right of where the window has the logo
// Nothing here is game data itself; the outputs stay in the data folder and the app.
#import <AppKit/AppKit.h>

static const int TILE = 256, BAND_Y = 104, BAND_H = 332;     /* the menu's band in the 768 x 512 scene (measured: the black bars above and below are cut off) */

static NSBitmapImageRep *canvas(int w, int h)
{
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4
        hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
}
static BOOL save(NSBitmapImageRep *r, NSString *path)
{
    return [[r representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
}
/* tiles <prefix>_1.. in rows of `cols`, the band [y0, y0 + h) of the whole (top-down) */
static BOOL compose(NSString *dir, NSString *prefix, int cols, int rows, int y0, int h, NSString *out)
{
    NSBitmapImageRep *r = canvas(cols * TILE, h);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:r];
    NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationNone;
    for (int k = 0; k < cols * rows; k++) {
        NSString *base = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@_%d", prefix, k + 1]];
        NSImage *t = [[NSImage alloc] initWithContentsOfFile:[base stringByAppendingPathExtension:@"tga"]] ?: [[NSImage alloc] initWithContentsOfFile:[base stringByAppendingPathExtension:@"dds"]];   /* the 3rd Reich's are DDS */
        if (!t) { [NSGraphicsContext restoreGraphicsState]; return NO; }
        int x = (k % cols) * TILE, top = (k / cols) * TILE - y0;              /* the tile's top, from the band's top */
        [t drawInRect:NSMakeRect(x, h - top - TILE, TILE, TILE) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
    }
    [NSGraphicsContext restoreGraphicsState];
    return save(r, out);
}
static BOOL logo_tiles(NSString *dir, NSString *out)
{
    NSBitmapImageRep *r = canvas(2 * TILE, TILE);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:r];
    for (int k = 0; k < 2; k++) {
        NSImage *t = [[NSImage alloc] initWithContentsOfFile:[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"ff_logo_0%d.tga", k + 1]]];
        if (!t) { [NSGraphicsContext restoreGraphicsState]; return NO; }
        [t drawInRect:NSMakeRect(k * TILE, 0, TILE, TILE) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
    }
    [NSGraphicsContext restoreGraphicsState];
    return save(r, out);
}

/* The 3rd Reich's main menu, from its layers: where each one is in the game's 1280 x 800 menu (measured on the menu
 * as the port draws it), scaled by 0.7 into the right of a 1600 x 620 picture; the sky and the skyline run the whole
 * width. Blitzkrieg's face is the faint one behind the logo in the game. */
typedef struct { const char *name; double x, y, w, h, alpha; } Layer;
static const Layer MENU3[] = {
    {"blitzkrieg", 270, 0, 430, 400, 0.30},
    {"sky_king", 585, -40, 260, 260, 1}, {"eldiablo", 960, -20, 330, 300, 1}, {"manowar", 770, 130, 350, 300, 1},
    {"eve2", 225, 395, 240, 240, 1}, {"supercollider2", 405, 380, 300, 300, 1}, {"law2", 640, 370, 330, 330, 1}, {"microwave", 880, 370, 390, 390, 1},
};
static BOOL menu3r(NSString *dir, NSString *out)
{
    NSImage *(^img)(const char *) = ^NSImage *(const char *n) { return [[NSImage alloc] initWithContentsOfFile:[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%s.dds", n]]]; };
    NSImage *sky = img("00_back2"), *city = img("city2");
    if (!sky || !city) return NO;
    const double W = 1600, H = 620, S = 0.7, OX = W - 1280 * S - 6, OY = -12;   /* the heroes clear of the window's cards */
    NSBitmapImageRep *r = canvas((int)W, (int)H);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:r];
    NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationHigh;
    NSRect (^at)(double, double, double, double) = ^NSRect(double x, double y, double w, double h) { return NSMakeRect(x, H - y - h, w, h); };   /* top-down */
    [sky drawInRect:at(0, 0, W, OY + 800 * S) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
    /* the ground under the skyline: the menu's purple, dark at the buildings and lighter towards the bottom (its colours
     * measured on the menu at 590, 700 and 800) */
    NSColor *(^c)(int, int, int) = ^NSColor *(int r8, int g8, int b8) { return [NSColor colorWithSRGBRed:r8 / 255.0 green:g8 / 255.0 blue:b8 / 255.0 alpha:1]; };
    NSGradient *ground = [[NSGradient alloc] initWithColorsAndLocations:c(61, 16, 76), 0.0, c(77, 24, 94), 0.52, c(153, 55, 181), 1.0, nil];
    [ground drawInRect:at(0, OY + 590 * S, W, MAX(210 * S, H - OY - 590 * S)) angle:-90];
    for (const Layer *l = MENU3; l < MENU3 + 1; l++) { NSImage *t = img(l->name); if (t) [t drawInRect:at(OX + l->x * S, OY + l->y * S, l->w * S, l->h * S) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:l->alpha]; }
    for (double x = OX + 1280 * S - 768; x > -768; x -= 768)      /* the skyline: 1280 x 320 in the menu, repeated to the left */
        [city drawInRect:at(x, OY + 280 * S, 768, 320 * S) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    for (const Layer *l = MENU3 + 1; l < MENU3 + sizeof MENU3 / sizeof *MENU3; l++) {
        NSImage *t = img(l->name); if (!t) continue;
        [t drawInRect:at(OX + l->x * S, OY + l->y * S, l->w * S, l->h * S) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:l->alpha];
    }
    [NSGraphicsContext restoreGraphicsState];
    return save(r, out);
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc < 3) { fprintf(stderr, "usage: ff_art <work folder> <art folder>\n"); return 2; }
        NSString *in = @(argv[1]), *out = @(argv[2]), *menu = [in stringByAppendingPathComponent:@"menu"];
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm createDirectoryAtPath:out withIntermediateDirectories:YES attributes:nil error:nil];
        NSMutableArray *made = [NSMutableArray array];
        if (compose(menu, @"char", 3, 2, BAND_Y, BAND_H, [out stringByAppendingPathComponent:@"heroes.png"])) [made addObject:@"heroes"];
        if (compose(menu, @"back", 3, 2, BAND_Y, BAND_H, [out stringByAppendingPathComponent:@"nebula.png"])) [made addObject:@"nebula"];
        if (compose([in stringByAppendingPathComponent:@"blue"], @"back", 3, 2, BAND_Y, BAND_H, [out stringByAppendingPathComponent:@"blue.png"])) [made addObject:@"blue"];
        if (menu3r([in stringByAppendingPathComponent:@"menu3r"], [out stringByAppendingPathComponent:@"hero.png"])) [made addObject:@"the 3rd Reich's menu"];
        NSString *shotIn = [in stringByAppendingPathComponent:@"card.jpg"], *shotOut = [out stringByAppendingPathComponent:@"card.jpg"];
        [fm removeItemAtPath:shotOut error:nil];
        [fm removeItemAtPath:[out stringByAppendingPathComponent:@"shot.jpg"] error:nil];   /* the Steam screenshot earlier installs had */
        if ([fm copyItemAtPath:shotIn toPath:shotOut error:nil]) [made addObject:@"card screenshot"];
        NSString *keyHD = [in stringByAppendingPathComponent:@"keyart-hd.jpg"], *keyHDOut = [out stringByAppendingPathComponent:@"keyart-hd.jpg"];
        [fm removeItemAtPath:keyHDOut error:nil];
        if ([fm copyItemAtPath:keyHD toPath:keyHDOut error:nil]) [made addObject:@"key art (GOG Galaxy)"];
        NSString *steam = [in stringByAppendingPathComponent:@"steam_logo.png"], *logo = [out stringByAppendingPathComponent:@"logo.png"];
        [fm removeItemAtPath:logo error:nil];
        if ([[NSImage alloc] initWithContentsOfFile:steam] && [fm copyItemAtPath:steam toPath:logo error:nil]) [made addObject:@"logo (Steam)"];
        else if (logo_tiles(menu, logo)) [made addObject:@"logo (the game's)"];
        else { NSImage *l3 = [[NSImage alloc] initWithContentsOfFile:[in stringByAppendingPathComponent:@"menu3r/logo.dds"]];   /* the 3rd Reich's own */
               NSBitmapImageRep *lr = l3 ? [NSBitmapImageRep imageRepWithData:l3.TIFFRepresentation] : nil;
               if (lr && save(lr, logo)) [made addObject:@"logo (the game's)"]; }
        NSString *key = [in stringByAppendingPathComponent:@"keyart.jpg"], *keyOut = [out stringByAppendingPathComponent:@"keyart.jpg"];
        [fm removeItemAtPath:keyOut error:nil];
        if ([fm copyItemAtPath:key toPath:keyOut error:nil]) [made addObject:@"key art"];
        printf("art: %s\n", made.count ? [made componentsJoinedByString:@", "].UTF8String : "none: the launch window draws its title");
        return 0;
    }
}
