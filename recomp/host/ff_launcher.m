// Freedom Force's launch window, laid out like the other suites' (GTA Classics, Ghost Recon): the chosen game's art over
// the top under its logo, a card for each game (Freedom Force, Freedom Force vs the 3rd Reich), a row of tiles (Display,
// Language, Key Guide, Files, Updates) that open as panels, and Quit / Play. It is dressed in the games' own interface:
// yellow comic-book buttons with black outlines and hard shadows, pale yellow title bars, the Load Game nebula.
// The art is composed at install time from the player's own copies (tools/ff_art.py and ff_art.m: Freedom Force's main
// menu tiles in Data/art.ff, the 3rd Reich's main menu layers, the Steam store's logos and screenshots) into each game's
// <data>/art and a copy in the app; nothing from the games is stored in this project. A game without its art yet (the
// downloaded app before setup) gets the stores' pictures while the window shows; without any, the window draws titles.
// Choices are remembered in <data>/launcher.plist (the keys of ff_launch_settings.h) and passed to the game as
// environment by ff_apply_settings. Development: DS_LAUNCHER_SHOT=<png> renders the window to an image
// (DS_LAUNCHER_OPEN=<tile> with that panel open, DS_LAUNCHER_GAME=0|1 the chosen card, DS_LAUNCHER_HOVER=<code> an
// item lit: 100 Play, 101 Quit, 200+i tile i, 300+i card i, DS_LAUNCHER_TIME=<s> the animation's clock,
// DS_LAUNCHER_TIMING=1 what a frame costs); DS_LAUNCHER_PLAY=1 presses Play once it is up.
// The window moves: the chosen game's art (its main menu, the store's key art and screenshots) drifting and crossfading
// in the top band over the Load Game nebula, which drifts too; stars twinkling and turning, Kirby krackle drifting; the
// heroes in a comic panel (black outline, yellow border, a hard shadow); Play's stars pulsing. The still part (title,
// cards, tiles, buttons, panels) is drawn once into a picture and again only when it changes: 60 fps.
// Play returns 1 for Freedom Force and 4 for the 3rd Reich (host/main.m starts its binary in the same app; the
// downloaded app's own executable, ff_suite.m, does the same or sets the game up).
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <GameController/GameController.h>
#import "ff_launch_settings.h"
#include "crash_log.h"
#ifndef DS_BUILD
#define DS_BUILD "dev"
#endif

// ---------------------------------------------------------------- the game's colours and lettering
static NSColor *rgb(int r, int g, int b) { return [NSColor colorWithSRGBRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:1]; }
static NSColor *yellow(void) { return rgb(255, 222, 0); }           /* the menu buttons */
static NSColor *yellow_hot(void) { return rgb(255, 238, 92); }
static NSColor *pale(void) { return rgb(255, 245, 168); }           /* the dialogs' title bars */
static NSColor *ink(void) { return rgb(8, 8, 14); }                 /* the outlines */
static NSColor *red(void) { return rgb(214, 34, 38); }              /* Minuteman's coat */
static NSColor *red_hot(void) { return rgb(240, 62, 54); }
static NSColor *navy(void) { return rgb(10, 16, 46); }
static NSColor *cream(void) { return rgb(250, 244, 226); }
static NSColor *dim(void) { return rgb(176, 184, 214); }
static NSFont *heavy(CGFloat n) { return [NSFont fontWithName:@"AvenirNextCondensed-HeavyItalic" size:n] ?: [NSFont boldSystemFontOfSize:n]; }
static NSFont *demi(CGFloat n) { return [NSFont fontWithName:@"AvenirNextCondensed-DemiBold" size:n] ?: [NSFont systemFontOfSize:n weight:NSFontWeightSemibold]; }
static NSFont *medium(CGFloat n) { return [NSFont fontWithName:@"AvenirNextCondensed-Medium" size:n] ?: [NSFont systemFontOfSize:n]; }

/* text in a rectangle; `outline` > 0 draws it filled with a black outline (comic lettering) */
static void draw_text(NSString *s, NSFont *f, NSColor *c, NSRect r, NSTextAlignment al, CGFloat kern, CGFloat outline, NSShadow *sh)
{
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.alignment = al; ps.lineBreakMode = NSLineBreakByTruncatingTail;
    NSMutableDictionary *a = [@{NSFontAttributeName: f, NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps, NSKernAttributeName: @(kern)} mutableCopy];
    if (sh) a[NSShadowAttributeName] = sh;
    if (outline > 0) {   /* the outline under the fill, so it doesn't eat into thin letters */
        NSMutableDictionary *o = [a mutableCopy]; o[NSStrokeColorAttributeName] = ink(); o[NSStrokeWidthAttributeName] = @(outline * 100 / f.pointSize);
        [s drawInRect:r withAttributes:o]; [a removeObjectForKey:NSShadowAttributeName];
    }
    [s drawInRect:r withAttributes:a];
}
static NSShadow *soft_shadow(void)
{
    NSShadow *s = [NSShadow new]; s.shadowColor = [NSColor colorWithWhite:0 alpha:0.85]; s.shadowOffset = NSMakeSize(0, -1.5); s.shadowBlurRadius = 3; return s;
}
static void star(NSPoint c, CGFloat radius, NSColor *fill)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    for (int i = 0; i < 10; i++) {
        double a = -M_PI / 2 + i * M_PI / 5, r = i % 2 ? radius * 0.42 : radius;
        NSPoint q = NSMakePoint(c.x + cos(a) * r, c.y + sin(a) * r); if (i) [p lineToPoint:q]; else [p moveToPoint:q];
    }
    [p closePath]; [fill setFill]; [p fill]; [ink() setStroke]; p.lineWidth = 1.5; [p stroke];
}
/* a comic panel: the solid black shadow below and to the right, the fill, the black outline */
static void comic_box(NSRect r, NSColor *fill, CGFloat lift, CGFloat line)
{
    if (lift > 0) { [ink() setFill]; NSRectFill(NSOffsetRect(r, lift, lift)); }
    [fill setFill]; NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
    [ink() setStroke]; NSBezierPath *b = [NSBezierPath bezierPathWithRect:NSInsetRect(r, line / 2, line / 2)]; b.lineWidth = line; [b stroke];
}
/* an image filling a rectangle, its aspect kept (cropped about `anchor`: 0..1 of the spare width and height) */
static void draw_cover(NSImage *img, NSRect r, NSPoint anchor, CGFloat fraction)
{
    NSSize is = img.size; CGFloat sc = MAX(r.size.width / is.width, r.size.height / is.height), w = r.size.width / sc, h = r.size.height / sc;
    [img drawInRect:r fromRect:NSMakeRect((is.width - w) * anchor.x, (is.height - h) * (1 - anchor.y), w, h) operation:NSCompositingOperationSourceOver
           fraction:fraction respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
}

// ---------------------------------------------------------------- settings rows and groups
@interface FFRow : NSObject
@property NSString *title, *key; @property NSArray<NSDictionary *> *choices; @property NSInteger index;
@property (copy) void (^activate)(void);       /* a row that runs something instead of cycling (Files) */
@end
@implementation FFRow @end

/* A group's button opens it as a panel over the window, with Back where Quit was. Key Guide shows `guide`; Updates
 * runs its own `activate`. */
@interface FFSection : NSObject
@property NSString *title; @property NSArray<FFRow *> *rows; @property NSArray<NSArray<NSString *> *> *guide;
@property (copy) void (^activate)(void); @property (copy) NSString *(^summary)(void);
@property NSString *caption;   /* a paragraph under the rows */
@end
@implementation FFSection @end

static NSInteger index_of(NSArray<NSDictionary *> *c, id v, NSInteger dflt)
{
    for (NSUInteger k = 0; k < c.count; k++) if ([c[k][@"value"] isEqual:v]) return (NSInteger)k;
    return dflt;
}
static int notch_height(void) { if (@available(macOS 12.0, *)) return (int)NSScreen.mainScreen.safeAreaInsets.top; return 0; }
/* the game's screen: this display (below the notch unless the picture goes around it), or a common size, scaled to fill */
static NSArray<NSDictionary *> *resolution_choices(NSString *saved)
{
    NSScreen *s = NSScreen.mainScreen; int W = (int)s.frame.size.width, H = (int)s.frame.size.height;
    NSMutableArray *a = [NSMutableArray arrayWithObject:@{@"value": @"display", @"label": @"This Display",
        @"note": [NSString stringWithFormat:@"%d × %d, the whole screen (recommended)", W, H - (notch_height() > 0 ? notch_height() : 0)]}];
    static const int std[][2] = {{2560,1600},{2560,1440},{1920,1200},{1920,1080},{1680,1050},{1600,900},{1440,900},{1280,800},{1280,720},{1024,768},{800,600},{640,480}};
    NSMutableArray *values = [NSMutableArray array];
    for (size_t k = 0; k < sizeof std / sizeof *std; k++) if (std[k][0] <= W && std[k][1] <= H) [values addObject:[NSString stringWithFormat:@"%dx%d", std[k][0], std[k][1]]];
    if ([saved isKindOfClass:NSString.class] && ![saved isEqual:@"display"] && ![values containsObject:saved]) [values insertObject:saved atIndex:0];
    for (NSString *v in values) {
        int w = 0, h = 0; sscanf(v.UTF8String, "%dx%d", &w, &h);
        NSString *note = w * 3 == h * 4 ? @"The original 4:3 shape, with bars at the sides" : w == 640 ? @"As the game first shipped" : @"Widescreen, scaled to fill the screen";
        [a addObject:@{@"value": v, @"label": [NSString stringWithFormat:@"%d × %d", w, h], @"note": note}];
    }
    return a;
}
static NSArray<NSDictionary *> *language_choices(void)
{
    return @[@{@"value": @"English", @"label": @"English", @"note": @"The game as GOG installs it"},
             @{@"value": @"German", @"label": @"Deutsch", @"note": @"German text and the German menus' layouts"},
             @{@"value": @"French", @"label": @"Français", @"note": @"French text and the French menus' layouts"}];
}
static NSArray<NSDictionary *> *window_choices(void)
{
    return @[@{@"value": @YES, @"label": @"Full Screen", @"note": @"macOS full screen, with Game Mode"},
             @{@"value": @NO, @"label": @"Window", @"note": @"A window you can move and resize"}];
}
static NSArray<NSDictionary *> *notch_choices(void)
{
    return @[@{@"value": @"below", @"label": @"Below the Notch", @"note": @"The picture under the camera, a black band beside it"},
             @{@"value": @"around", @"label": @"Around the Notch", @"note": @"The whole display; the notch covers a little of the top"}];
}
static NSArray<NSDictionary *> *framerate_choices(void)
{
    NSInteger hz = NSScreen.mainScreen.maximumFramesPerSecond; if (hz <= 0) hz = 60;
    NSMutableArray *a = [NSMutableArray array];
    if (hz >= 120) [a addObject:@{@"value": @"120", @"label": @"120 FPS", @"note": @"As smooth as this display shows (recommended)"}];
    [a addObject:@{@"value": @"60", @"label": @"60 FPS", @"note": hz >= 120 ? @"Cooler and quieter, longer on battery" : @"As smooth as this display shows (recommended)"}];
    [a addObject:@{@"value": @"30", @"label": @"30 FPS", @"note": @"Lightest: for long sessions on battery"}];
    [a addObject:@{@"value": @"unlimited", @"label": @"Unlimited", @"note": @"No cap: as fast as the Mac can draw"}];
    return a;
}
static NSArray<NSDictionary *> *vsync_choices(void)
{
    return @[@{@"value": @YES, @"label": @"On", @"note": @"Frames wait for the display: no tearing"},
             @{@"value": @NO, @"label": @"Off", @"note": @"Lowest delay; fast pans may tear"}];
}
/* the Key Guide: the game's default controls (Options > Control, where they can be changed) */
static NSArray<NSArray<NSString *> *> *key_guide(void)
{
    return @[@[@"CLICK", @"Select a hero; click the ground to move, a foe to attack"],
             @[@"SHIFT", @"Add heroes to the selection"],
             @[@"CONTROL", @"Force the default attack"],
             @[@"W A S D", @"Move the camera; the arrow keys too"],
             @[@"WHEEL", @"Zoom the camera in and out"],
             @[@"TAB", @"Fade the buildings in the way"],
             @[@"F11  F12", @"Quick save and quick load (with fn on a Mac keyboard)"],
             @[@"ESC", @"The mission menu: save, load, options"]];
}

// ---------------------------------------------------------------- the view
/* One card per game, as GTA Classics and Ghost Recon have: its screenshot, its logo and a caption; the chosen one is
 * outlined in the menus' yellow and its art fills the top of the window. A game that can't be played yet is dimmed with
 * a badge (SET UP in the downloaded app, NOT INSTALLED in an app installed without it). */
@interface FFCard : NSObject
@property NSString *key, *title, *name, *era, *caption, *badge;
@property NSImage *hero, *shot, *logo, *portrait; @property NSArray<NSImage *> *slides;
@property BOOL ready, storeArt;   /* storeArt: every picture store_art names is on disk */
@property CGFloat portraitX;     /* where the panel crops its picture across (0 left .. 1 right) */
@end
@implementation FFCard @end

@interface FFLaunchView : NSView
@property NSArray<FFCard *> *cards; @property NSInteger chosen;
@property NSArray<FFSection *> *sections; @property NSInteger open;   /* the tiles; the open one's panel, -1 none */
@property NSInteger focus, hover, pressed;                             /* focus: a tile (top level, -1 none) or a panel row */
@property NSImage *blue, *backdrop;
@property NSString *tagline, *note, *footer, *playTitle;
@property (copy) void (^onPlay)(void); @property (copy) void (^onQuit)(void); @property (copy) void (^onChange)(void);
@property (copy) void (^onGame)(NSString *);                            /* the chosen card changed */
@property (copy) BOOL (^onDrop)(NSArray<NSString *> *);                /* folders dropped on the window: YES if taken */
@property BOOL starting;
@property double t, switchT; @property NSInteger prevChosen; @property NSMutableDictionary *cache;   /* the animation's clock; pictures drawn once */
@end

enum { HIT_NONE = -1, HIT_PLAY = 100, HIT_QUIT = 101, HIT_BACK = 102, HIT_SECTION = 200, HIT_CARD = 300 };   /* panel rows: 10*row + 0 (left arrow) / 1 (value) / 2 (right arrow) */
enum { WIN_W = 960, WIN_H = 660, HERO_H = 300, CARD_Y = 284, CARD_H = 150, TILE_Y = 460, TILE_H = 64, BOTTOM_Y = 562, ROW_H = 74 };

@implementation FFLaunchView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (NSArray<NSString *> *)dropped:(id<NSDraggingInfo>)d
{
    NSArray<NSURL *> *urls = [d.draggingPasteboard readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    NSMutableArray *paths = [NSMutableArray array]; for (NSURL *u in urls) [paths addObject:u.path];
    return paths;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)d { return self.onDrop && !self.starting && [self dropped:d].count ? NSDragOperationCopy : NSDragOperationNone; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)d { NSArray *p = [self dropped:d]; return self.onDrop && p.count && self.onDrop(p); }
- (FFCard *)card { return self.cards[self.chosen]; }
- (NSArray<FFRow *> *)rows { return self.open >= 0 ? self.sections[self.open].rows : @[]; }
// ---- layout
- (NSRect)cardRect:(NSInteger)i
{
    NSInteger n = (NSInteger)self.cards.count; CGFloat g = 24, w = (self.bounds.size.width - 96 - g * (n - 1)) / n;
    return NSMakeRect(48 + i * (w + g), CARD_Y, w, CARD_H);
}
- (NSRect)tileRect:(NSInteger)i   /* Display twice as wide as the others */
{
    NSInteger n = (NSInteger)self.sections.count; CGFloat g = 14, units = n + 1, u = (self.bounds.size.width - 96 - g * (n - 1)) / units, x = 48;
    for (NSInteger k = 0; k < i; k++) x += (k == 0 ? 2 : 1) * u + g;
    return NSMakeRect(round(x), TILE_Y, round((i == 0 ? 2 : 1) * u), TILE_H);
}
- (NSRect)playRect { NSRect b = self.bounds; return NSMakeRect(b.size.width - 48 - 210, BOTTOM_Y, 210, 54); }
- (NSRect)quitRect { NSRect b = self.bounds; return NSMakeRect(b.size.width - 48 - 210 - 18 - 160, BOTTOM_Y, 160, 54); }
- (NSRect)flyRect   /* an open tile's panel, as tall as what it holds */
{
    NSRect b = self.bounds; FFSection *s = self.open >= 0 ? self.sections[self.open] : nil;
    CGFloat need = s.guide ? 84 + 44 * (CGFloat)s.guide.count + 56 : 76 + ROW_H * (CGFloat)s.rows.count + 18;
    CGFloat top = 28, bottom = BOTTOM_Y - 16, h = MIN(MAX(need, 240), bottom - top);
    return NSMakeRect(110, round(top + (bottom - top - h) / 2), b.size.width - 220, h);
}
- (NSRect)rowRect:(NSInteger)k { NSRect f = self.flyRect; return NSMakeRect(f.origin.x + 36, f.origin.y + 76 + ROW_H * k, f.size.width - 72, 62); }
- (NSRect)arrow:(NSInteger)k right:(BOOL)right { NSRect r = [self rowRect:k]; return NSMakeRect(right ? NSMaxX(r) - 32 : NSMaxX(r) - 334, r.origin.y + 5, 32, 32); }
- (NSRect)valueRect:(NSInteger)k { NSRect r = [self rowRect:k]; return NSMakeRect(NSMaxX(r) - 298, r.origin.y + 5, 262, 32); }
- (NSInteger)hit:(NSPoint)p
{
    if (NSPointInRect(p, self.playRect)) return HIT_PLAY;
    if (NSPointInRect(p, self.quitRect)) return self.open >= 0 ? HIT_BACK : HIT_QUIT;
    if (self.open < 0) {
        for (NSInteger i = 0; i < (NSInteger)self.cards.count; i++) if (NSPointInRect(p, [self cardRect:i])) return HIT_CARD + i;
        for (NSInteger i = 0; i < (NSInteger)self.sections.count; i++) if (NSPointInRect(p, [self tileRect:i])) return HIT_SECTION + i;
        return HIT_NONE;
    }
    for (NSInteger k = 0; k < (NSInteger)self.rows.count; k++) {
        if (self.rows[k].activate) { if (NSPointInRect(p, [self valueRect:k])) return 10 * k + 1; continue; }
        if (NSPointInRect(p, [self arrow:k right:NO])) return 10 * k;
        if (NSPointInRect(p, [self arrow:k right:YES])) return 10 * k + 2;
        if (NSPointInRect(p, [self valueRect:k])) return 10 * k + 1;
    }
    if (!NSPointInRect(p, self.flyRect)) return HIT_BACK;   /* a click outside the panel closes it */
    return HIT_NONE;
}
// ---- input
- (void)choose:(NSInteger)i
{
    if (i < 0 || i >= (NSInteger)self.cards.count || i == self.chosen) return;
    self.prevChosen = self.chosen; self.switchT = self.t; self.chosen = i; self.backdrop = nil; self.needsDisplay = YES;
    if (self.onGame) self.onGame(self.card.key);
}
- (void)openSection:(NSInteger)i
{
    FFSection *s = self.sections[i]; self.focus = i;
    if (s.activate) { s.activate(); self.needsDisplay = YES; return; }
    self.open = i; self.focus = 0; self.hover = HIT_NONE; self.needsDisplay = YES;
}
- (void)closeSection { if (self.open < 0) return; self.focus = self.open; self.open = -1; self.hover = HIT_NONE; self.needsDisplay = YES; }
- (void)updateTrackingAreas
{
    for (NSTrackingArea *t in self.trackingAreas) [self removeTrackingArea:t];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:self.bounds options:NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
    [super updateTrackingAreas];
}
- (void)mouseMoved:(NSEvent *)e { if (self.starting) return; NSInteger h = [self hit:[self convertPoint:e.locationInWindow fromView:nil]]; if (h != self.hover) { self.hover = h; self.needsDisplay = YES; } }
- (void)mouseDown:(NSEvent *)e
{
    if (self.starting) return;
    self.pressed = [self hit:[self convertPoint:e.locationInWindow fromView:nil]]; self.needsDisplay = YES;
    if (e.clickCount == 2 && self.pressed >= HIT_CARD && self.pressed - HIT_CARD == self.chosen && self.onPlay) { self.pressed = HIT_NONE; self.onPlay(); }   /* a card double-clicked plays it */
}
- (void)mouseUp:(NSEvent *)e
{
    if (self.starting) return;
    NSInteger h = [self hit:[self convertPoint:e.locationInWindow fromView:nil]], p = self.pressed; self.pressed = HIT_NONE; self.needsDisplay = YES;
    if (h != p || h == HIT_NONE) return;
    [self press:h];
}
- (void)press:(NSInteger)h
{
    if (h == HIT_PLAY) { if (self.onPlay) self.onPlay(); return; }
    if (h == HIT_QUIT) { if (self.onQuit) self.onQuit(); return; }
    if (h == HIT_BACK) { [self closeSection]; return; }
    if (h >= HIT_CARD) { [self choose:h - HIT_CARD]; return; }
    if (h >= HIT_SECTION) { [self openSection:h - HIT_SECTION]; return; }
    NSInteger k = h / 10; self.focus = k;
    if (self.rows[k].activate) { self.rows[k].activate(); self.needsDisplay = YES; return; }
    [self step:k by:(h % 10 == 0) ? -1 : 1];
}
- (void)step:(NSInteger)k by:(NSInteger)dir
{
    if (k < 0 || k >= (NSInteger)self.rows.count) return;
    FFRow *r = self.rows[k]; NSInteger n = (NSInteger)r.choices.count;
    if (r.activate) return;
    r.index = (r.index + dir + n) % n; self.needsDisplay = YES;
    if (self.onChange) self.onChange();
}
- (BOOL)key:(unsigned short)code
{
    if (self.starting) return NO;
    BOOL panel = self.open >= 0; NSInteger n = panel ? (NSInteger)self.rows.count : (NSInteger)self.sections.count;
    switch (code) {
    case 0x24: case 0x4c:                                                /* Return, Enter */
        if (panel) { if (n && self.rows[self.focus].activate) { self.rows[self.focus].activate(); self.needsDisplay = YES; } else [self closeSection]; return YES; }
        if (self.focus >= 0) { [self openSection:self.focus]; return YES; }
        if (self.onPlay) self.onPlay();
        return YES;
    case 0x35: if (panel) { [self closeSection]; return YES; }          /* Escape */
               if (self.focus >= 0) { self.focus = -1; self.needsDisplay = YES; return YES; }
               if (self.onQuit) self.onQuit();
               return YES;
    case 0x30: case 0x7d: if (n) { self.focus = self.focus < 0 ? 0 : (self.focus + 1) % n; self.needsDisplay = YES; } return YES;   /* Tab, down */
    case 0x7e: if (n) { self.focus = self.focus <= 0 ? n - 1 : self.focus - 1; self.needsDisplay = YES; } return YES;              /* up */
    case 0x7b: if (panel) [self step:self.focus by:-1]; else [self choose:self.chosen - 1]; return YES;   /* left: the previous game */
    case 0x7c: if (panel) [self step:self.focus by:1]; else [self choose:self.chosen + 1]; return YES;
    }
    return NO;
}
- (void)keyDown:(NSEvent *)e { if (![self key:e.keyCode]) [super keyDown:e]; }

// ---------------------------------------------------------------- drawing
/* a yellow menu button as the game draws them, black capitals; PLAY in Minuteman's red */
- (void)drawButton:(NSRect)r title:(NSString *)title code:(NSInteger)code primary:(BOOL)primary focused:(BOOL)focused
{
    BOOL hot = self.hover == code && !self.starting, down = self.pressed == code && hot;
    CGFloat lift = down ? 1.5 : hot ? 7 : 5; NSRect f = down ? NSOffsetRect(r, 3.5, 3.5) : hot ? NSOffsetRect(r, -1, -1) : r;
    NSColor *fill = primary ? (hot ? red_hot() : red()) : (hot ? yellow_hot() : yellow());
    comic_box(f, fill, lift, 3);
    NSGradient *shine = [[NSGradient alloc] initWithColorsAndLocations:[NSColor colorWithWhite:1 alpha:0.38], 0.0, [NSColor colorWithWhite:1 alpha:0.0], 0.55,
                         [NSColor colorWithWhite:0 alpha:0.10], 1.0, nil];
    [shine drawInRect:NSInsetRect(f, 3, 3) angle:-90];
    if (focused) { [cream() setStroke]; NSBezierPath *ring = [NSBezierPath bezierPathWithRect:NSInsetRect(f, -6, -6)]; ring.lineWidth = 2.5;
                   CGFloat dash[] = {9, 5}; [ring setLineDash:dash count:2 phase:0]; [ring stroke]; }
    NSFont *font = heavy(primary ? 30 : 26);
    NSDictionary *at = @{NSFontAttributeName: font, NSKernAttributeName: @1.5};
    CGFloat w = [title sizeWithAttributes:at].width, y = round(NSMidY(f) - font.ascender + font.capHeight / 2 + 1);
    if (primary) {
        draw_text(title, font, NSColor.whiteColor, NSMakeRect(NSMidX(f) - w / 2 - 4, y, w + 12, font.ascender - font.descender + 2), NSTextAlignmentCenter, 1.5, 3, nil);
        if (w + 84 < f.size.width) { star(NSMakePoint(NSMidX(f) - w / 2 - 24, NSMidY(f)), 9, NSColor.whiteColor); star(NSMakePoint(NSMidX(f) + w / 2 + 24, NSMidY(f)), 9, NSColor.whiteColor); }
    } else draw_text(title, font, ink(), NSMakeRect(NSMidX(f) - w / 2 - 4, y, w + 12, font.ascender - font.descender + 2), NSTextAlignmentCenter, 1.5, 0, nil);
}
- (void)drawArrow:(NSRect)r right:(BOOL)right lit:(BOOL)lit
{
    NSBezierPath *p = [NSBezierPath bezierPath]; CGFloat x0 = r.origin.x + 8, x1 = NSMaxX(r) - 8, y0 = r.origin.y + 5, y1 = NSMaxY(r) - 5, ym = NSMidY(r);
    if (right) { [p moveToPoint:NSMakePoint(x0, y0)]; [p lineToPoint:NSMakePoint(x1, ym)]; [p lineToPoint:NSMakePoint(x0, y1)]; }
    else { [p moveToPoint:NSMakePoint(x1, y0)]; [p lineToPoint:NSMakePoint(x0, ym)]; [p lineToPoint:NSMakePoint(x1, y1)]; }
    [p closePath];
    NSBezierPath *s = [p copy]; NSAffineTransform *t = [NSAffineTransform transform]; [t translateXBy:2.5 yBy:2.5]; [s transformUsingAffineTransform:t];
    [ink() setFill]; [s fill];
    [(lit ? yellow_hot() : yellow()) setFill]; [p fill]; [ink() setStroke]; p.lineWidth = 1.5; [p stroke];
}
- (void)drawRows
{
    NSShadow *sh = soft_shadow();
    for (NSInteger k = 0; k < (NSInteger)self.rows.count; k++) {
        FFRow *row = self.rows[k]; NSRect r = [self rowRect:k]; NSDictionary *ch = row.choices[row.index];
        if (k == self.focus) { [[NSColor colorWithWhite:1 alpha:0.09] setFill]; NSRectFillUsingOperation(NSInsetRect(r, -14, -4), NSCompositingOperationSourceOver);
                               [yellow() setFill]; NSRectFill(NSMakeRect(r.origin.x - 14, r.origin.y - 4, 4, r.size.height + 8)); }
        draw_text(row.title.uppercaseString, heavy(24), yellow(), NSMakeRect(r.origin.x + 4, r.origin.y + 6, 300, 34), NSTextAlignmentLeft, 1.2, 3, sh);
        if (row.activate) {   /* a button in the row instead of a choice */
            NSRect v = NSInsetRect([self valueRect:k], 30, 0); BOOL hot = self.hover == 10 * k + 1, down = hot && self.pressed == 10 * k + 1;
            NSRect f = down ? NSOffsetRect(v, 2, 2) : v; comic_box(f, hot ? yellow_hot() : yellow(), down ? 1 : 4, 2.5);
            draw_text([ch[@"label"] uppercaseString], heavy(18), ink(), NSMakeRect(f.origin.x, f.origin.y + 4, f.size.width, 26), NSTextAlignmentCenter, 1, 0, nil);
        } else {
            if (row.choices.count > 1) {
                [self drawArrow:[self arrow:k right:NO] right:NO lit:self.hover == 10 * k];
                [self drawArrow:[self arrow:k right:YES] right:YES lit:self.hover == 10 * k + 2];
            }
            draw_text(ch[@"label"], demi(23), self.hover == 10 * k + 1 ? NSColor.whiteColor : cream(), [self valueRect:k], NSTextAlignmentCenter, 0.4, 0, sh);
        }
        draw_text(ch[@"note"] ?: @"", medium(14), dim(), NSMakeRect(NSMaxX(r) - 346, r.origin.y + 40, 360, 20), NSTextAlignmentCenter, 0.2, 0, sh);
        if (k + 1 < (NSInteger)self.rows.count) { [[NSColor colorWithWhite:1 alpha:0.12] setFill]; NSRectFillUsingOperation(NSMakeRect(r.origin.x, NSMaxY(r) + 5, r.size.width, 1), NSCompositingOperationSourceOver); }
    }
    NSString *cap = self.open >= 0 ? self.sections[self.open].caption : nil;
    if (cap.length && self.rows.count) { NSRect last = [self rowRect:(NSInteger)self.rows.count - 1];
        [cap drawWithRect:NSMakeRect(last.origin.x, NSMaxY(last) + 24, last.size.width, 120) options:NSStringDrawingUsesLineFragmentOrigin
               attributes:@{NSFontAttributeName: medium(16), NSForegroundColorAttributeName: cream()}]; }
}
- (void)drawGuide:(NSArray<NSArray<NSString *> *> *)guide in:(NSRect)f
{
    NSShadow *sh = soft_shadow(); CGFloat y = f.origin.y + 84;
    for (NSArray<NSString *> *g in guide) {
        NSDictionary *at = @{NSFontAttributeName: heavy(17), NSKernAttributeName: @1};
        CGFloat w = MAX([g[0] sizeWithAttributes:at].width + 22, 56);
        NSRect cap = NSMakeRect(f.origin.x + 196 - w, y, w, 30); comic_box(cap, yellow(), 3, 2);   /* the key, right-aligned in its column */
        draw_text(g[0], heavy(17), ink(), NSMakeRect(cap.origin.x, y + 4, w, 24), NSTextAlignmentCenter, 1, 0, nil);
        draw_text(g[1], demi(18), cream(), NSMakeRect(f.origin.x + 220, y + 3, f.size.width - 250, 26), NSTextAlignmentLeft, 0.3, 0, sh);
        y += 44;
    }
    draw_text(@"Change them in the game: Options > Control.", medium(15), dim(), NSMakeRect(f.origin.x, NSMaxY(f) - 40, f.size.width, 22), NSTextAlignmentCenter, 0.2, 0, sh);
}
/* no art for a game: a comic starburst in the game's blue and red behind its title */
static void starburst(NSRect r)
{
    [navy() setFill]; NSRectFill(r); NSPoint c = NSMakePoint(r.size.width * 0.78, r.size.height * 0.42);
    for (int i = 0; i < 24; i++) {
        double a0 = i * M_PI / 12, a1 = a0 + M_PI / 24; NSBezierPath *ray = [NSBezierPath bezierPath];
        [ray moveToPoint:c]; [ray lineToPoint:NSMakePoint(c.x + 1200 * cos(a0), c.y + 1200 * sin(a0))]; [ray lineToPoint:NSMakePoint(c.x + 1200 * cos(a1), c.y + 1200 * sin(a1))];
        [ray closePath]; [(i % 3 == 0 ? [red() colorWithAlphaComponent:0.55] : rgb(28, 42, 118)) setFill]; [ray fill];
    }
    star(c, 64, cream()); star(NSMakePoint(c.x - 130, c.y + 70), 18, yellow()); star(NSMakePoint(c.x + 120, c.y - 60), 22, yellow());
}
/* the window's art, drawn once per game: the Load Game screen's nebula under halftone dots, the chosen game's art over
 * the top, fading into it */
- (NSImage *)renderBackdrop
{
    NSSize sz = self.bounds.size; FFCard *c = self.card;
    return [NSImage imageWithSize:sz flipped:YES drawingHandler:^BOOL(NSRect dst) {
        [navy() setFill]; NSRectFill(dst);
        if (self.blue) draw_cover(self.blue, dst, NSMakePoint(0.5, 0.6), 0.42);
        NSGradient *vig = [[NSGradient alloc] initWithColorsAndLocations:[NSColor colorWithWhite:0 alpha:0.15], 0.0, [NSColor colorWithWhite:0 alpha:0.72], 1.0, nil];
        [vig drawInRect:dst relativeCenterPosition:NSMakePoint(0, 0.1)];
        [[NSColor colorWithWhite:0 alpha:0.28] setFill];       /* Ben-Day dots, larger towards the bottom */
        for (CGFloat y = HERO_H - 40; y < sz.height; y += 9) for (CGFloat x = ((int)(y / 9) % 2) * 4.5; x < sz.width; x += 9) {
            CGFloat d = 1.2 + 2.6 * (y - HERO_H + 40) / (sz.height - HERO_H + 40); [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x - d / 2, y - d / 2, d, d)] fill];
        }
        NSRect hr = NSMakeRect(0, 0, sz.width, HERO_H + 70);
        NSImage *layer = [NSImage imageWithSize:hr.size flipped:YES drawingHandler:^BOOL(NSRect d) {   /* the art, its bottom faded out */
            if (c.hero) draw_cover(c.hero, d, NSMakePoint(0.7, 0.15), 1); else starburst(d);
            NSGradient *fade = [[NSGradient alloc] initWithColorsAndLocations:[NSColor colorWithWhite:0 alpha:0], 0.0, [NSColor colorWithWhite:0 alpha:0], 0.55, [NSColor colorWithWhite:0 alpha:1], 1.0, nil];
            [[NSGraphicsContext currentContext] setCompositingOperation:NSCompositingOperationDestinationOut];
            [fade drawInRect:d angle:90];
            return YES;
        }];
        [layer drawInRect:hr fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        NSGradient *left = [[NSGradient alloc] initWithColorsAndLocations:[NSColor colorWithWhite:0 alpha:0.62], 0.0, [NSColor colorWithWhite:0 alpha:0.25], 0.45, [NSColor colorWithWhite:0 alpha:0], 0.7, nil];
        [left drawInRect:hr angle:0];                            /* the logo's side darker */
        return YES;
    }];
}
- (void)drawTitle
{
    FFCard *c = self.card; NSShadow *sh = soft_shadow(); NSRect lr = NSMakeRect(44, 26, 430, 158);
    if (c.logo) {
        CGFloat h = lr.size.height, w = h * c.logo.size.width / c.logo.size.height; if (w > lr.size.width) { w = lr.size.width; h = w * c.logo.size.height / c.logo.size.width; }
        NSShadow *glow = [NSShadow new]; glow.shadowColor = [NSColor colorWithWhite:0 alpha:0.9]; glow.shadowOffset = NSMakeSize(3, -4); glow.shadowBlurRadius = 10;
        [NSGraphicsContext saveGraphicsState]; [glow set];
        [c.logo drawInRect:NSMakeRect(lr.origin.x, NSMaxY(lr) - h, w, h) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
        [NSGraphicsContext restoreGraphicsState];
    } else if ([c.key isEqual:@"ff3r"]) {
        draw_text(@"FREEDOM FORCE", heavy(50), cream(), NSMakeRect(lr.origin.x, 34, 460, 60), NSTextAlignmentLeft, 2, 4, sh);
        draw_text(@"VS THE 3RD REICH", heavy(46), yellow(), NSMakeRect(lr.origin.x, 92, 460, 60), NSTextAlignmentLeft, 2, 4, sh);
    } else {
        draw_text(@"FREEDOM", heavy(66), cream(), NSMakeRect(lr.origin.x, 26, 460, 78), NSTextAlignmentLeft, 2, 5, sh);
        draw_text(@"FORCE", heavy(72), yellow(), NSMakeRect(lr.origin.x, 94, 460, 84), NSTextAlignmentLeft, 2, 5, sh);
    }
    /* the tagline: a yellow bar, the edition in comic capitals, the line under it */
    [ink() setFill]; NSRectFill(NSMakeRect(46.5, 199.5, 5, 46)); [yellow() setFill]; NSRectFill(NSMakeRect(44, 197, 5, 46));
    draw_text(self.tagline ?: @"NATIVE FOR APPLE SILICON", heavy(23), yellow(), NSMakeRect(62, 194, 520, 30), NSTextAlignmentLeft, 2, 3, sh);
    draw_text(c.era ?: @"", medium(15), cream(), NSMakeRect(63, 224, 560, 20), NSTextAlignmentLeft, 0.3, 0, sh);
}
- (void)drawCard:(NSInteger)i
{
    FFCard *c = self.cards[i]; NSRect r = [self cardRect:i]; BOOL chosen = i == self.chosen && self.open < 0, hot = self.hover == HIT_CARD + i && !self.starting;
    BOOL down = hot && self.pressed == HIT_CARD + i; NSShadow *sh = soft_shadow();
    NSRect f = down ? NSOffsetRect(r, 3, 3) : (hot || chosen) ? NSOffsetRect(r, -1, -1) : r;
    comic_box(f, navy(), down ? 1.5 : chosen ? 8 : hot ? 6 : 4, 3);
    NSRect in = NSInsetRect(f, 3, 3);
    [NSGraphicsContext saveGraphicsState]; NSRectClip(in);
    NSImage *pic = c.shot ?: c.hero;
    if (pic) draw_cover(pic, in, NSMakePoint(0.5, 0.45), c.ready ? (chosen ? 1 : hot ? 0.92 : 0.72) : 0.38);
    else { [rgb(28, 42, 118) setFill]; NSRectFill(in); }
    NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:[NSColor colorWithWhite:0 alpha:0], 0.0, [NSColor colorWithWhite:0 alpha:0], 0.45, [NSColor colorWithWhite:0 alpha:0.85], 1.0, nil];
    [g drawInRect:in angle:90];
    if (c.logo) {   /* the game's logo, small, bottom left */
        CGFloat h = 62, w = h * c.logo.size.width / c.logo.size.height; if (w > in.size.width * 0.42) { w = in.size.width * 0.42; h = w * c.logo.size.height / c.logo.size.width; }
        [c.logo drawInRect:NSMakeRect(in.origin.x + 10, NSMaxY(in) - h - 8, w, h) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:c.ready ? 1 : 0.6 respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
    }
    draw_text(c.caption.uppercaseString, heavy(22), chosen ? yellow() : cream(), NSMakeRect(in.origin.x + 10, NSMaxY(in) - 36, in.size.width - 22, 30), NSTextAlignmentRight, 1.5, 3, sh);
    NSDictionary *at = @{NSFontAttributeName: demi(12.5), NSKernAttributeName: @1.6};   /* the year, top left, on a black tab */
    CGFloat ew = [c.name.uppercaseString sizeWithAttributes:at].width + 18;
    [[NSColor colorWithWhite:0 alpha:0.78] setFill]; NSRectFillUsingOperation(NSMakeRect(in.origin.x, in.origin.y, ew, 22), NSCompositingOperationSourceOver);
    draw_text(c.name.uppercaseString, demi(12.5), chosen ? yellow() : dim(), NSMakeRect(in.origin.x + 9, in.origin.y + 3, ew, 18), NSTextAlignmentLeft, 1.6, 0, nil);
    [NSGraphicsContext restoreGraphicsState];
    if (chosen) {   /* the menus' yellow round the chosen game, a red star on its corner */
        [yellow() setStroke]; NSBezierPath *b = [NSBezierPath bezierPathWithRect:NSInsetRect(f, 2.5, 2.5)]; b.lineWidth = 5; [b stroke];
        [ink() setStroke]; NSBezierPath *o = [NSBezierPath bezierPathWithRect:NSInsetRect(f, 0.75, 0.75)]; o.lineWidth = 1.5; [o stroke];
        star(NSMakePoint(NSMaxX(f) - 4, f.origin.y + 4), 15, red());
    }
    if (c.badge) {   /* SET UP / NOT INSTALLED */
        NSFont *bf = heavy(16); NSDictionary *ba = @{NSFontAttributeName: bf, NSKernAttributeName: @1.5};
        CGFloat bw = [c.badge sizeWithAttributes:ba].width + 26; NSRect br = NSMakeRect(NSMaxX(f) - bw - 22, f.origin.y + 14, bw, 28);
        comic_box(br, red(), 3, 2);
        draw_text(c.badge, bf, NSColor.whiteColor, NSMakeRect(br.origin.x, br.origin.y + 4, bw, 22), NSTextAlignmentCenter, 1.5, 2, nil);
    }
}
- (void)drawTile:(NSInteger)i
{
    FFSection *s = self.sections[i]; NSRect r = [self tileRect:i];
    BOOL hot = self.hover == HIT_SECTION + i && !self.starting, down = hot && self.pressed == HIT_SECTION + i, focused = self.open < 0 && self.focus == i;
    NSRect f = down ? NSOffsetRect(r, 2.5, 2.5) : hot ? NSOffsetRect(r, -1, -1) : r;
    comic_box(f, hot ? rgb(30, 42, 104) : [navy() colorWithAlphaComponent:0.92], down ? 1 : hot ? 6 : 4, 2.5);
    [(hot ? yellow_hot() : yellow()) setFill]; NSRectFill(NSMakeRect(f.origin.x + 2.5, f.origin.y + 2.5, f.size.width - 5, 4));   /* a yellow edge, as the menus' bars */
    if (focused) { [cream() setStroke]; NSBezierPath *ring = [NSBezierPath bezierPathWithRect:NSInsetRect(f, -6, -6)]; ring.lineWidth = 2;
                   CGFloat dash[] = {8, 5}; [ring setLineDash:dash count:2 phase:0]; [ring stroke]; }
    draw_text(s.title.uppercaseString, heavy(16.5), yellow(), NSMakeRect(f.origin.x + 6, f.origin.y + 10, f.size.width - 12, 22), NSTextAlignmentCenter, 1.6, 2, nil);
    NSString *sum = s.summary ? s.summary() : nil;
    if (!sum) { NSMutableArray *l = [NSMutableArray array]; for (FFRow *row in s.rows) [l addObject:row.choices[row.index][@"label"]]; sum = [l componentsJoinedByString:@" · "]; }
    draw_text(sum, demi(15), hot ? NSColor.whiteColor : cream(), NSMakeRect(f.origin.x + 8, f.origin.y + 35, f.size.width - 16, 20), NSTextAlignmentCenter, 0.2, 0, soft_shadow());
}
- (void)drawSectionTitle:(NSString *)title in:(NSRect)f
{
    NSRect bar = NSMakeRect(f.origin.x, f.origin.y, f.size.width, 48);   /* the game's dialog title bar: pale yellow, black text */
    comic_box(bar, pale(), 0, 3);
    draw_text(title.uppercaseString, heavy(27), ink(), NSMakeRect(bar.origin.x + 22, bar.origin.y + 7, bar.size.width - 44, 36), NSTextAlignmentLeft, 1.5, 0, nil);
    star(NSMakePoint(NSMaxX(bar) - 30, NSMidY(bar)), 11, red());
}
/* ---- the moving part (see the top of the file) ---- */
static double hash01(double x) { double s = sin(x * 12.9898) * 43758.5453; return s - floor(s); }
static NSImage *offscreen(NSSize size, CGFloat scale, void (^draw)(void))
{
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)ceil(size.width * scale) pixelsHigh:(NSInteger)ceil(size.height * scale)
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    rep = [rep bitmapImageRepByRetaggingWithColorSpace:NSColorSpace.sRGBColorSpace] ?: rep;
    rep.size = size;
    CGContextRef cg = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep].CGContext;
    [NSGraphicsContext saveGraphicsState];
    CGContextTranslateCTM(cg, 0, size.height); CGContextScaleCTM(cg, 1, -1);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES]];
    draw();
    [NSGraphicsContext restoreGraphicsState];
    NSImage *img = [[NSImage alloc] initWithSize:size]; [img addRepresentation:rep];
    return img;
}
static void draw_fill_z(NSImage *img, NSRect r, CGFloat alpha, CGFloat z, CGFloat fx, CGFloat fy, NSImageInterpolation q)
{
    if (!img) return; NSSize s = img.size; if (s.width <= 0 || s.height <= 0) return;
    CGFloat k = MAX(r.size.width / s.width, r.size.height / s.height) * z, w = r.size.width / k, h = r.size.height / k;
    [img drawInRect:r fromRect:NSMakeRect((s.width - w) * fx, (s.height - h) * (1 - fy), w, h) operation:NSCompositingOperationSourceOver fraction:alpha respectFlipped:YES hints:@{NSImageHintInterpolation: @(q)}];
}
- (CGFloat)scale { return self.window ? self.window.backingScaleFactor : 2; }
- (NSRect)portraitRect { return NSMakeRect(self.bounds.size.width - 48 - 196, 22, 196, 228); }
/* the static part of the backdrop, drawn once: the Ben-Day dots, the vignette, the logo's side darker, the band's foot fading into the navy */
- (NSImage *)gradeImage
{
    NSImage *c = self.cache[@"grade"]; if (c) return c;
    NSSize sz = self.bounds.size;
    c = offscreen(sz, 1, ^{
        NSRect dst = NSMakeRect(0, 0, sz.width, sz.height);
        NSGradient *vig = [[NSGradient alloc] initWithColorsAndLocations:[NSColor colorWithWhite:0 alpha:0.15], 0.0, [NSColor colorWithWhite:0 alpha:0.72], 1.0, nil];
        [vig drawInRect:dst relativeCenterPosition:NSMakePoint(0, 0.1)];
        [[NSColor colorWithWhite:0 alpha:0.28] setFill];       /* Ben-Day dots, larger towards the bottom */
        for (CGFloat y = HERO_H - 40; y < sz.height; y += 9) for (CGFloat x = ((int)(y / 9) % 2) * 4.5; x < sz.width; x += 9) {
            CGFloat d = 1.2 + 2.6 * (y - HERO_H + 40) / (sz.height - HERO_H + 40); [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x - d / 2, y - d / 2, d, d)] fill];
        }
    });
    self.cache[@"grade"] = c; return c;
}
/* over the band, drawn once: its foot fading into the window, the logo's side darker */
- (NSImage *)bandGrade
{
    NSImage *c = self.cache[@"bandGrade"]; if (c) return c;
    NSSize sz = NSMakeSize(self.bounds.size.width, HERO_H + 70);
    c = offscreen(sz, 1, ^{
        NSRect d = NSMakeRect(0, 0, sz.width, sz.height);
        NSGradient *left = [[NSGradient alloc] initWithColorsAndLocations:[NSColor colorWithWhite:0 alpha:0.62], 0.0, [NSColor colorWithWhite:0 alpha:0.25], 0.45, [NSColor colorWithWhite:0 alpha:0], 0.7, nil];
        [left drawInRect:d angle:0];
    });
    self.cache[@"bandGrade"] = c; return c;
}
/* a game's slides in the top band, each drifting from when it starts fading in until it has faded out */
- (void)band:(FFCard *)c alpha:(CGFloat)alpha
{
    NSArray<NSImage *> *sc = c.slides; NSUInteger n = sc.count; if (!n) return; double tt = MAX(0.0, self.t);
    NSRect hr = NSMakeRect(0, 0, self.bounds.size.width, HERO_H + 70); double per = 8.5, fadeT = 1.6;
    void (^slide)(NSUInteger, double, CGFloat) = ^(NSUInteger j, double local, CGFloat a) {
        double p = local / (per + fadeT); CGFloat dir = (j % 2) ? 1 : -1;
        draw_fill_z(sc[j % n], hr, a * alpha, (CGFloat)(1.03 + 0.06 * p), (CGFloat)((j % n == 0 ? 0.7 : 0.5) + dir * 0.06 * (p - 0.5)), (CGFloat)(j % n == 0 ? 0.15 : 0.4), NSImageInterpolationMedium);
    };
    if (n == 1) { draw_fill_z(sc[0], hr, alpha, (CGFloat)(1.05 + 0.03 * sin(tt * 0.11)), (CGFloat)(0.7 + 0.04 * sin(tt * 0.07)), 0.15, NSImageInterpolationMedium); return; }
    NSUInteger k = (NSUInteger)(tt / per); double local = tt - (double)k * per;
    if (local < fadeT && k > 0) { slide(k - 1, local + per, 1); slide(k, local, (CGFloat)(local / fadeT)); }
    else slide(k, local, 1);
}
- (NSString *)signature
{
    NSMutableString *s = [NSMutableString stringWithFormat:@"%ld|%ld|%ld|%ld|%ld|%d|%@|%@|%@|%.0f", (long)self.chosen, (long)self.open, (long)self.focus, (long)self.hover, (long)self.pressed,
                          self.starting, self.note ?: @"", self.playTitle ?: @"", self.tagline ?: @"", self.scale];
    for (FFSection *sec in self.sections) { [s appendFormat:@"|%@", sec.summary ? sec.summary() : @""]; for (FFRow *r in sec.rows) [s appendFormat:@",%ld%@", (long)r.index, r.choices[r.index][@"label"]]; }
    for (FFCard *c in self.cards) [s appendFormat:@"|%d%@%p%p", c.ready, c.badge ?: @"", c.logo, c.shot];
    return s;
}
static int frames_drawn;
- (void)drawRect:(NSRect)dirty
{
    NSRect b = self.bounds; double T = self.t; frames_drawn++;
    if (!self.cache) self.cache = [NSMutableDictionary dictionary];
    if (![self.cache[@"scale"] isEqual:@(self.scale)]) { [self.cache removeAllObjects]; self.cache[@"scale"] = @(self.scale); }
    [navy() setFill]; NSRectFill(b);
    if (self.blue) draw_fill_z(self.blue, b, 0.42, (CGFloat)(1.06 + 0.03 * sin(T * 0.09)), (CGFloat)(0.5 + 0.05 * sin(T * 0.05)), 0.6, NSImageInterpolationMedium);   /* the Load Game nebula */
    [self.gradeImage drawInRect:b fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationLow)}];
    double fade = MIN(1.0, (T - self.switchT) / 0.6); BOOL fading = fade < 1 && self.prevChosen != self.chosen && self.prevChosen < (NSInteger)self.cards.count;
    {   /* the band, its foot fading out into the nebula (a soft mask, made once) */
        NSRect hr = NSMakeRect(0, 0, b.size.width, HERO_H + 70);
        CGImageRef mask = (__bridge CGImageRef)self.cache[@"bandMask"];
        if (!mask) {
            size_t mh = 256; NSMutableData *md = [NSMutableData dataWithLength:mh]; uint8_t *m = md.mutableBytes;
            for (size_t y = 0; y < mh; y++) { double f = (double)y / (mh - 1); m[y] = (uint8_t)(255 * (f < 0.55 ? 1 : MAX(0.0, 1 - (f - 0.55) / 0.45))); }   /* row 0: the band's top */
            CGColorSpaceRef gs = CGColorSpaceCreateDeviceGray(); CGDataProviderRef dp = CGDataProviderCreateWithCFData((__bridge CFDataRef)md);
            CGImageRef mi = CGImageCreate(1, mh, 8, 8, 1, gs, (CGBitmapInfo)kCGImageAlphaNone, dp, NULL, false, kCGRenderingIntentDefault);
            CGDataProviderRelease(dp); CGColorSpaceRelease(gs);
            self.cache[@"bandMask"] = (__bridge_transfer id)mi; mask = mi;
        }
        CGContextRef cg = NSGraphicsContext.currentContext.CGContext; CGContextSaveGState(cg);
        CGContextTranslateCTM(cg, 0, NSMaxY(hr)); CGContextScaleCTM(cg, 1, -1);   /* (the mask's rows top-down in the flipped view) */
        CGContextClipToMask(cg, CGRectMake(0, 0, hr.size.width, hr.size.height), mask);
        CGContextScaleCTM(cg, 1, -1); CGContextTranslateCTM(cg, 0, -NSMaxY(hr));
        if (fading) [self band:self.cards[self.prevChosen] alpha:1];
        if (self.card.slides.count) [self band:self.card alpha:fading ? (CGFloat)fade : 1]; else starburst(hr);
        CGContextRestoreGState(cg);
    }
    [self.bandGrade drawInRect:NSMakeRect(0, 0, b.size.width, HERO_H + 70) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationLow)}];
    /* stars twinkling and turning; Kirby krackle, the comics' crackling energy, drifting */
    for (int i = 0; i < 16; i++) {
        double x = b.size.width * hash01(i * 7.13 + 2) + 10 * sin(T * 0.3 + i), y = b.size.height * (0.04 + 0.42 * hash01(i * 3.71 + 1)) + 6 * cos(T * 0.25 + i);
        double tw = pow(fabs(sin(T * (0.5 + hash01(i) * 1.2) + i * 2.1)), 4); if (tw < 0.05) continue;
        NSAffineTransform *tr = [NSAffineTransform transform]; [tr translateXBy:x yBy:y]; [tr rotateByDegrees:T * 20 * (i % 2 ? 1 : -1) + i * 17];
        [NSGraphicsContext saveGraphicsState]; [tr concat]; star(NSZeroPoint, 3 + 8 * tw, [(i % 3 ? yellow() : cream()) colorWithAlphaComponent:0.25 + 0.6 * tw]); [NSGraphicsContext restoreGraphicsState];
    }
    for (int i = 0; i < 26; i++) {
        double sp = 0.3 + hash01(i * 0.77 + 3), x = fmod(b.size.width * hash01(i * 4.4 + 1) + T * 10 * sp, b.size.width + 40) - 20, y = b.size.height * (0.10 + 0.8 * hash01(i * 2.9 + 5)) + 12 * sin(T * 0.4 * sp + i);
        double r = 2 + 6 * hash01(i * 9.1), a = 0.20 + 0.25 * fabs(sin(T * 0.8 * sp + i));
        [[(i % 4 == 0 ? red() : ink()) colorWithAlphaComponent:a] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x - r, y - r, 2 * r, 2 * r)] fill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + r * 1.4, y - r * 0.6, r, r)] fill];
    }
    /* the heroes in their comic panel (the panel is in the still part) */
    {
        NSRect in = NSInsetRect(self.portraitRect, 7, 7); FFCard *c = self.card;
        [NSGraphicsContext saveGraphicsState]; NSRectClip(in); [navy() setFill]; NSRectFill(in);
        if (self.blue) draw_fill_z(self.blue, in, 1, 1.2, (CGFloat)(0.5 + 0.1 * sin(T * 0.1)), 0.5, NSImageInterpolationMedium);
        FFCard *pc = fading ? self.cards[self.prevChosen] : nil;
        if (pc.portrait) draw_fill_z(pc.portrait, in, 1, 1.0, pc.portraitX, 0.3, NSImageInterpolationHigh);
        if (c.portrait) draw_fill_z(c.portrait, in, fading ? (CGFloat)fade : 1, (CGFloat)(1.02 + 0.02 * sin(T * 0.21)), (CGFloat)MIN(1.0, MAX(0.0, c.portraitX + 0.02 * sin(T * 0.13))), 0.25, NSImageInterpolationHigh);
        [NSGraphicsContext restoreGraphicsState];
    }
    NSString *sig = self.signature;
    if (!self.cache[@"ui"] || ![self.cache[@"uiSig"] isEqual:sig]) { self.cache[@"ui"] = offscreen(b.size, self.scale, ^{ [self drawStill]; }); self.cache[@"uiSig"] = sig; }
    [(NSImage *)self.cache[@"ui"] drawInRect:b fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    if (self.open < 0 && !self.starting) {                             /* Play's stars, pulsing */
        NSRect p = self.playRect; double k = 0.5 + 0.5 * sin(T * 3.0);
        star(NSMakePoint(p.origin.x - 6, p.origin.y - 6), 9 + 4 * k, [yellow() colorWithAlphaComponent:0.6 + 0.4 * k]);
        star(NSMakePoint(NSMaxX(p) + 6, NSMaxY(p) + 6), 13 - 4 * k, [cream() colorWithAlphaComponent:1 - 0.4 * k]);
    }
}
- (void)drawStill
{
    NSRect b = self.bounds; NSShadow *sh = soft_shadow();
    {   /* the heroes' comic panel: a yellow border, a black outline and a hard shadow; its window clear */
        NSRect pr = self.portraitRect, in = NSInsetRect(pr, 7, 7);
        [ink() setFill]; NSRectFill(NSOffsetRect(pr, 7, 7));
        [ink() setFill]; NSRectFill(pr); [yellow() setFill]; NSRectFill(NSInsetRect(pr, 2.5, 2.5));
        NSRectFillUsingOperation(NSInsetRect(in, -1.5, -1.5), NSCompositingOperationCopy);
        [ink() setFill]; NSRectFill(NSInsetRect(in, -1.5, -1.5));
        NSRectFillUsingOperation(in, NSCompositingOperationClear);
        NSRect cap = NSMakeRect(in.origin.x - 2, NSMaxY(in) - 30, in.size.width + 4, 30);   /* a caption box, as the comics' */
        comic_box(cap, pale(), 0, 2.5);
        draw_text([self.card.key isEqual:@"ff3r"] ? @"THE ALLIES · 1941" : @"PATRIOT CITY · 1962", heavy(15), ink(), NSMakeRect(cap.origin.x, cap.origin.y + 5, cap.size.width, 22), NSTextAlignmentCenter, 1.2, 0, nil);
    }
    [self drawTitle];
    draw_text(self.cards.count > 1 ? @"THE GAMES" : @"THE GAME", heavy(15), cream(), NSMakeRect(50, CARD_Y - 26, 300, 20), NSTextAlignmentLeft, 3, 2, nil);
    draw_text(self.card.title.uppercaseString, heavy(15), yellow(), NSMakeRect(b.size.width - 48 - 500, CARD_Y - 26, 500, 20), NSTextAlignmentRight, 3, 2, nil);
    for (NSInteger i = 0; i < (NSInteger)self.cards.count; i++) [self drawCard:i];
    for (NSInteger i = 0; i < (NSInteger)self.sections.count; i++) [self drawTile:i];
    [[NSColor colorWithWhite:1 alpha:0.14] setFill]; NSRectFillUsingOperation(NSMakeRect(48, BOTTOM_Y - 18, b.size.width - 96, 1), NSCompositingOperationSourceOver);
    NSString *hint = self.note.length ? self.note : (self.cards.count > 1 ? @"←/→ choose a game · ↑/↓ settings · Return plays · Esc quits" : @"↑/↓ settings · Return plays · Esc quits");
    draw_text(hint, medium(13.5), dim(), NSMakeRect(48, BOTTOM_Y + 6, NSMinX(self.quitRect) - 64, 40), NSTextAlignmentLeft, 0.2, 0, sh);
    if (self.open >= 0) {   /* an open tile: a panel over the window */
        [[NSColor colorWithWhite:0 alpha:0.62] setFill]; NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);
        NSRect f = self.flyRect; FFSection *s = self.sections[self.open];
        comic_box(f, [navy() colorWithAlphaComponent:0.97], 9, 3);
        [self drawSectionTitle:s.title in:f];
        if (s.guide) [self drawGuide:s.guide in:f]; else [self drawRows];
    }
    [self drawButton:self.quitRect title:self.open >= 0 ? @"BACK" : @"QUIT" code:self.open >= 0 ? HIT_BACK : HIT_QUIT primary:NO focused:NO];
    [self drawButton:self.playRect title:self.starting ? @"STARTING" : (self.playTitle ?: @"PLAY") code:HIT_PLAY primary:YES focused:NO];
    if (self.footer.length) draw_text(self.footer, medium(11), [dim() colorWithAlphaComponent:0.7], NSMakeRect(48, b.size.height - 22, b.size.width - 96, 16), NSTextAlignmentRight, 0.6, 0, nil);
    (void)sh;
}
@end

// ---------------------------------------------------------------- art, updates
static NSImage *trimmed(NSImage *img)
{
    CGImageRef c = [img CGImageForProposedRect:NULL context:nil hints:nil]; if (!c) return img;
    size_t w = CGImageGetWidth(c), h = CGImageGetHeight(c); uint8_t *px = calloc(w * h, 4);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB(); CGContextRef g = CGBitmapContextCreate(px, w, h, 8, w * 4, cs, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(g, CGRectMake(0, 0, w, h), c);
    size_t x0 = w, y0 = h, x1 = 0, y1 = 0;
    for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) if (px[(y * w + x) * 4 + 3] > 8) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
    CGContextRelease(g); CGColorSpaceRelease(cs); free(px);
    if (x1 < x0) return img;
    CGImageRef t = CGImageCreateWithImageInRect(c, CGRectMake(x0, y0, x1 - x0 + 1, y1 - y0 + 1));
    NSImage *r = [[NSImage alloc] initWithCGImage:t size:NSZeroSize]; CGImageRelease(t);
    return r;
}

@interface FFBlockTarget : NSObject
@property (copy) void (^fire)(NSInteger);
@end
@implementation FFBlockTarget
- (void)clicked:(NSControl *)sender { self.fire(sender.tag); }
@end

/* install.sh gives each app an updater (Contents/MacOS/update, passed in DS_UPDATER): it fetches the branch the app
 * follows (main, or nightly for Nightly) from GitHub and rebuilds the app from it, keeping the game folder, saves and
 * settings. The launcher asks GitHub (in the background, each time it opens) whether that branch moved past the commit
 * the app was built from. */
enum { UPD_NONE, UPD_CHECKING, UPD_CURRENT, UPD_AVAILABLE, UPD_ERROR };
static void on_main(dispatch_block_t b) { CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, b); CFRunLoopWakeUp(CFRunLoopGetMain()); }
static NSString *short_commit(NSString *c) { return c.length > 7 ? [c substringToIndex:7] : (c ?: @""); }
static NSString *update_check(NSString *updater)   /* the newest commit of the branch on GitHub; nil if it can't be reached */
{
    NSTask *t = [NSTask new]; t.executableURL = [NSURL fileURLWithPath:@"/bin/bash"]; t.arguments = @[updater, @"--check"];
    NSPipe *p = [NSPipe pipe]; t.standardOutput = p; t.standardError = [NSFileHandle fileHandleWithNullDevice];
    if (![t launchAndReturnError:nil]) return nil;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{ if (t.running) [t terminate]; });
    NSData *d = [p.fileHandleForReading readDataToEndOfFile]; [t waitUntilExit];
    NSString *out = [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (t.terminationStatus != 0 || !out.length) return nil;
    if (out.length >= 40) return [out substringToIndex:40];   /* a commit (an app built from source) */
    return [out rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound ? out : nil;   /* a release's tag (the downloaded app) */
}
static NSString *update_summary(int state, NSString *branch, NSString *built, NSString *latest)   /* short: it fits a tile */
{
    (void)branch; (void)latest; (void)built;
    switch (state) {
    case UPD_CHECKING: return @"Checking…";
    case UPD_CURRENT: return @"Up to date";
    case UPD_AVAILABLE: return @"Update ready";
    case UPD_ERROR: return @"Offline · retry";
    }
    return @"Built here";
}
/* the phase of install.sh's output, in words */
static NSString *update_phase(NSString *line, NSString *branch)
{
    if ([branch isEqualToString:@"release"]) {   /* the downloaded app's updater (setup/update.sh) */
        if ([line hasPrefix:@"== downloading "]) return [NSString stringWithFormat:@"Downloading %@ from GitHub", [line substringFromIndex:15]];
        if ([line hasPrefix:@"== unpacking"]) return @"Unpacking it";
        if ([line hasPrefix:@"== installing"]) return @"Installing the new app";
        return nil;
    }
    if ([line hasPrefix:@"== fetching"]) return @"Downloading the update from GitHub";
    if ([line hasPrefix:[NSString stringWithFormat:@"== %@:", branch]]) return [@"Got " stringByAppendingString:[line substringFromIndex:branch.length + 4]];
    if ([line hasPrefix:@"== analysis"]) return @"Rebuilding from your game: analysing its code (1 of 4)";
    if ([line hasPrefix:@"== lifting"]) return @"Rebuilding from your game: translating to native code (2 of 4)";
    if ([line hasPrefix:@"== compiling"]) return @"Rebuilding from your game: compiling (3 of 4)";
    if ([line hasPrefix:@"== installing"]) return @"Installing the new app (4 of 4)";
    return nil;
}
/* runs the updater with a progress window (modal); returns YES when the app was rebuilt */
static BOOL update_run(NSWindow *parent, NSString *updater, NSString *branch, NSString *logPath)
{
    NSPanel *pn = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 520, 170) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    pn.title = @"Updating";
    NSTextField *title = [NSTextField labelWithString:@"Updating to the newest version"]; title.font = [NSFont boldSystemFontOfSize:14]; title.frame = NSMakeRect(20, 128, 480, 22);
    NSTextField *status = [NSTextField wrappingLabelWithString:@"Starting..."]; status.frame = NSMakeRect(20, 64, 480, 56);
    NSProgressIndicator *spin = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(20, 44, 480, 12)]; spin.indeterminate = YES; [spin startAnimation:nil];
    NSTextField *time = [NSTextField labelWithString:@"This takes a few minutes. Your saves and settings are kept."]; time.font = [NSFont systemFontOfSize:11]; time.textColor = NSColor.secondaryLabelColor; time.frame = NSMakeRect(20, 14, 360, 18);
    NSButton *btn = [NSButton buttonWithTitle:@"Close" target:nil action:nil]; btn.frame = NSMakeRect(400, 8, 100, 30); btn.hidden = YES;
    for (NSView *x in @[title, status, spin, time, btn]) [pn.contentView addSubview:x];
    if (parent) [pn setFrameOrigin:NSMakePoint(NSMidX(parent.frame) - 260, NSMidY(parent.frame) - 85)]; else [pn center];
    [[NSFileManager defaultManager] createFileAtPath:logPath contents:nil attributes:nil];
    NSFileHandle *log = [NSFileHandle fileHandleForWritingAtPath:logPath];
    NSTask *t = [NSTask new]; t.executableURL = [NSURL fileURLWithPath:@"/bin/bash"]; t.arguments = @[updater];
    NSPipe *pipe = [NSPipe pipe]; t.standardOutput = pipe; t.standardError = pipe;
    NSMutableString *pending = [NSMutableString new], *tail = [NSMutableString new];
    pipe.fileHandleForReading.readabilityHandler = ^(NSFileHandle *h) {
        NSData *d = h.availableData; if (!d.length) return;
        [log writeData:d];
        NSString *chunk = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"";
        @synchronized (pending) {
            [pending appendString:chunk];
            NSRange nl;
            while ((nl = [pending rangeOfString:@"\n"]).location != NSNotFound) {
                NSString *line = [pending substringToIndex:nl.location]; [pending deleteCharactersInRange:NSMakeRange(0, nl.location + 1)];
                [tail appendFormat:@"%@\n", line]; if (tail.length > 600) [tail deleteCharactersInRange:NSMakeRange(0, tail.length - 600)];
                NSString *ph = update_phase(line, branch);
                if (ph) on_main(^{ status.stringValue = ph; });
            }
        }
    };
    __block BOOL ok = NO;
    __attribute__((objc_precise_lifetime)) FFBlockTarget *bt = [FFBlockTarget new];   /* a button's target is weak: kept here */
    bt.fire = ^(NSInteger tag) { (void)tag; [NSApp stopModal]; };
    btn.target = bt; btn.action = @selector(clicked:);
    t.terminationHandler = ^(NSTask *task) {
        int code = task.terminationStatus;
        on_main(^{
            pipe.fileHandleForReading.readabilityHandler = nil; [log closeFile];
            [spin stopAnimation:nil]; spin.hidden = YES; btn.hidden = NO;
            if (code == 0) { ok = YES; title.stringValue = @"Updated"; status.stringValue = @"The new version is installed. The app restarts when you press Restart."; btn.title = @"Restart"; }
            else {
                NSString *last; @synchronized (pending) { last = [[tail componentsSeparatedByString:@"\n"] componentsJoinedByString:@" "]; }
                title.stringValue = @"The update didn't finish";
                status.stringValue = [NSString stringWithFormat:@"Nothing was changed if it stopped before installing. Details: %@  (%@)", logPath,
                                      last.length > 160 ? [last substringFromIndex:last.length - 160] : last];
                time.stringValue = @"";
            }
        });
    };
    if (![t launchAndReturnError:nil]) { [log closeFile]; return NO; }
    [pn makeKeyAndOrderFront:nil];
    [NSApp runModalForWindow:pn];
    [pn orderOut:nil];
    return ok;
}

// ---------------------------------------------------------------- the second game
/* Freedom Force vs the 3rd Reich installed in the same app (install.sh --ff3r-dir): its binary beside this one and its
 * folders in Resources/launch.plist (ff3r_game, ff3r_data, ff3r_exe); FF3R_BIN, FF3R_GAME, FF3R_DATA and FF3R_EXE
 * stand in for them in a development build. nil when it isn't installed. */
NSDictionary *ff3r_install(void)
{
#ifdef FF3R_EDITION
    return nil;   /* the 3rd Reich's own binary: it is the second game */
#endif
    NSString *bin = getenv("FF3R_BIN") ? @(getenv("FF3R_BIN")) : nil, *game = getenv("FF3R_GAME") ? @(getenv("FF3R_GAME")) : nil;
    NSString *dat = getenv("FF3R_DATA") ? @(getenv("FF3R_DATA")) : nil, *exe = getenv("FF3R_EXE") ? @(getenv("FF3R_EXE")) : nil;
    NSString *res = NSBundle.mainBundle.resourcePath, *dir = NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent;
    NSDictionary *cfg = res ? [NSDictionary dictionaryWithContentsOfFile:[res stringByAppendingPathComponent:@"launch.plist"]] : nil;
    if (!bin && dir) bin = [dir stringByAppendingPathComponent:@"FreedomForce3R"];
    if (!game) game = cfg[@"ff3r_game"];
    if (!dat) dat = cfg[@"ff3r_data"];
    if (!exe && cfg[@"ff3r_exe"] && res) exe = [res stringByAppendingPathComponent:cfg[@"ff3r_exe"]];
    if (!bin || !game || !dat || !exe || ![NSFileManager.defaultManager isExecutableFileAtPath:bin]) return nil;
    return @{@"bin": bin, @"game": game, @"data": dat, @"exe": exe};
}
#ifdef FF_SUITE
/* The downloaded app (setup/make_suite.sh, host/ff_suite.m): each game's binary sets it up into ~/Games/<folder>
 * (setup/setup_ui.m, its settings in Resources/setup/<binary>.json); ready when that folder holds the library and
 * executable built from this release's code. */
NSDictionary *ff_game(NSString *which)
{
    NSString *bin = [which isEqual:@"ff3r"] ? @"FreedomForce3R" : @"FreedomForce";
    NSString *res = NSBundle.mainBundle.resourcePath ?: @"", *macos = NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent ?: @"";
    NSData *sj = [NSData dataWithContentsOfFile:[res stringByAppendingPathComponent:[NSString stringWithFormat:@"setup/%@.json", bin]]];
    NSDictionary *sc = sj ? [NSJSONSerialization JSONObjectWithData:sj options:0 error:nil] : nil;
    if (![sc isKindOfClass:NSDictionary.class] || !sc[@"folder"] || !sc[@"exe"]) return nil;
    NSString *root = [NSHomeDirectory() stringByAppendingPathComponent:[@"Games" stringByAppendingPathComponent:sc[@"folder"]]];
    NSString *lib = [root stringByAppendingPathComponent:@"recomp"], *exe = [lib stringByAppendingPathComponent:sc[@"exe"]];
    NSString *binPath = [macos stringByAppendingPathComponent:bin];
    NSData *rj = [NSData dataWithContentsOfFile:[lib stringByAppendingPathComponent:@"ready.json"]];
    NSDictionary *ready = rj ? [NSJSONSerialization JSONObjectWithData:rj options:0 error:nil] : nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL ok = [ready isKindOfClass:NSDictionary.class] && [ready[@"code"] isEqual:sc[@"code"]] && [fm fileExistsAtPath:[lib stringByAppendingPathComponent:@"libgame.dylib"]]
              && [fm fileExistsAtPath:exe] && [fm isExecutableFileAtPath:binPath];
    return @{@"bin": binPath, @"exe": exe, @"game": [root stringByAppendingPathComponent:@"game-files"], @"data": root, @"lib": lib,
             @"ready": @(ok), @"release": sc[@"release"] ?: @"", @"title": sc[@"name"] ?: bin, @"exeName": sc[@"exe"],
             @"log": sc[@"log"] ?: bin};
}
#else
/* an app installed by install.sh: Freedom Force is this binary; the 3rd Reich, when installed with it, the other */
NSDictionary *ff_game(NSString *which)
{
    if (![which isEqual:@"ff3r"]) return nil;
    NSDictionary *r = ff3r_install(); if (!r) return nil;
    NSMutableDictionary *m = [r mutableCopy]; m[@"ready"] = @YES; m[@"log"] = @"FreedomForce3R"; m[@"exeName"] = @"ffvt3r.exe"; return m;
}
#endif
static BOOL __attribute__((unused)) game_ready(NSString *which) { return [ff_game(which)[@"ready"] boolValue]; }
static NSArray<NSDictionary *> *language_choices_for(NSString *game)
{
    if ([game isEqual:@"ff3r"]) return @[@{@"value": @"English", @"label": @"English", @"note": @"The 3rd Reich's GOG release is in English"}];
    return language_choices();
}

// ---------------------------------------------------------------- the window
/* The rows and groups for the saved settings (ff_settings' keys); each change goes back into `settings`. */
/* where a game can be played from: the downloaded app's set-up games; else this binary's game, and the 3rd Reich when
 * install.sh put it in the same app */
static BOOL card_ready(NSString *k)
{
#ifdef FF_SUITE
    return game_ready(k);
#elif defined(FF3R_EDITION)
    return [k isEqual:@"ff3r"];
#else
    return [k isEqual:@"ff"] || ff3r_install() != nil;
#endif
}
/* a game's art folder: its data folder's art/ (install.sh, the downloaded app's setup); for the 3rd Reich not
 * installed beside Freedom Force, <data>/vs-3rd-reich/art */
static NSString *art_dir(NSString *k, NSString *data)
{
    NSDictionary *info = ff_game(k);
    if (info[@"data"]) return [info[@"data"] stringByAppendingPathComponent:@"art"];
#ifdef FF3R_EDITION
    if ([k isEqual:@"ff3r"]) return [data stringByAppendingPathComponent:@"art"];
    return [data.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"art"];
#else
    if ([k isEqual:@"ff3r"]) return [data stringByAppendingPathComponent:@"vs-3rd-reich/art"];
    return [data stringByAppendingPathComponent:@"art"];
#endif
}
/* The stores' art for a game whose folder lacks it (the downloaded app before a game is set up, an install made
 * offline, an install from before the card's picture was card.jpg): the Steam store's logo, a screenshot from GOG's
 * store page for the card (the Steam store's are 600x450, softer than the card), for Freedom Force GOG Galaxy's
 * full-colour banner (keyart-hd; the GOG installer's keyart.jpg is the store page's, faded to grey).
 * tools/ff_art.py fetches the same. */
static NSDictionary<NSString *, NSString *> *store_art(NSString *k)
{
    if ([k isEqual:@"ff3r"]) return @{@"logo.png": @"https://cdn.cloudflare.steamstatic.com/steam/apps/8890/logo.png",   /* the Allies in the street, 710x533 */
                                      @"card.jpg": @"https://images.gog-statics.com/6bc9e8fab399db051fcdd41a5acebf4becf3a8915d0760e463231d5e38b6422b.jpg"};
    return @{@"logo.png": @"https://cdn.cloudflare.steamstatic.com/steam/apps/8880/logo.png",                                  /* a street fight, 1920x1080 */
             @"card.jpg": @"https://images.gog-statics.com/c1bca433497368129b3971b509165cf19e3675d09f581576efe9eadf56bc874e.jpg",
             @"keyart-hd.jpg": @"https://images.gog-statics.com/4d10c4671bfb85590bae23a4e221ac2f3be3586c73ba6e353567a1c2c4c02f8b.jpg"};
}
static CGFloat pixels_wide(NSImage *im)   /* a picture's width in pixels (a drawn one: its size) */
{
    NSInteger w = 0; for (NSImageRep *r in im.representations) w = MAX(w, r.pixelsWide);
    return w > 0 ? (CGFloat)w : im.size.width;
}
static BOOL fetch_art(NSString *dir, NSString *k)   /* YES when something new arrived (runs off the main thread) */
{
    __block BOOL got = NO; NSFileManager *fm = NSFileManager.defaultManager;
    [store_art(k) enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *url, BOOL *stop) {
        NSString *path = [dir stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:path]) return;
        NSURLRequest *rq = [NSURLRequest requestWithURL:[NSURL URLWithString:url] cachePolicy:NSURLRequestUseProtocolCachePolicy timeoutInterval:20];
        dispatch_semaphore_t done = dispatch_semaphore_create(0); __block NSData *body = nil;
        [[NSURLSession.sharedSession dataTaskWithRequest:rq completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            if (!e && [(NSHTTPURLResponse *)r statusCode] == 200 && d.length > 20000) body = d; dispatch_semaphore_signal(done);
        }] resume];
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC));
        if (!body || !(body.length > 20000) || ![[NSImage alloc] initWithData:body]) return;
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        if ([body writeToFile:path atomically:YES]) got = YES;
    }];
    return got;
}
/* Freedom Force's banner: its main menu's nebula with the team over the right, as the game shows them */
static NSImage *menu_hero(NSImage *nebula, NSImage *heroes)
{
    return [NSImage imageWithSize:NSMakeSize(1600, 620) flipped:YES drawingHandler:^BOOL(NSRect d) {
        draw_cover(nebula, d, NSMakePoint(0.5, 0.5), 1);
        NSSize hs = heroes.size; CGFloat h = d.size.height + 10, w = h * hs.width / hs.height;
        NSRect hr = NSMakeRect(d.size.width - w + 40, d.size.height - h + 4, w, h);
        NSShadow *s = [NSShadow new]; s.shadowColor = [NSColor colorWithWhite:0 alpha:0.7]; s.shadowOffset = NSMakeSize(-6, -6); s.shadowBlurRadius = 12;
        [NSGraphicsContext saveGraphicsState]; [s set];
        [heroes drawInRect:hr fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
        [NSGraphicsContext restoreGraphicsState];
        return YES;
    }];
}
static void load_card_art(FFCard *c, NSString *dir)
{
    NSString *bundled = [c.key isEqual:@"ff3r"] ? @"art-ff3r" : @"art";
    NSImage *(^pic)(NSString *) = ^NSImage *(NSString *n) {
        NSMutableArray *dirs = [NSMutableArray arrayWithObject:dir];
        if (NSBundle.mainBundle.resourcePath) [dirs addObject:[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:bundled]];
        for (NSString *d in dirs) for (NSString *ext in @[@"png", @"jpg"]) {
            NSImage *i = [[NSImage alloc] initWithContentsOfFile:[[d stringByAppendingPathComponent:n] stringByAppendingPathExtension:ext]];
            if (i.size.width > 16) return i;
        }
        return nil;
    };
    NSImage *nebula = pic(@"nebula"), *heroes = pic(@"heroes"), *logo = pic(@"logo"), *keyart = pic(@"keyart-hd") ?: pic(@"keyart");
    c.shot = pic(@"card") ?: pic(@"shot");   /* (shot.jpg: the Steam screenshot installs before card.jpg had) */
    c.storeArt = YES; for (NSString *n in store_art(c.key)) if (!pic(n.stringByDeletingPathExtension)) c.storeArt = NO;
    /* the banner: the game's main menu (composed by tools/ff_art.m from the player's copy), else the store screenshot,
     * else GOG's banner (its own web cache, or the one the downloaded app's setup fetched) */
    c.hero = pic(@"hero") ?: (nebula && heroes ? menu_hero(nebula, heroes) : nil) ?: c.shot ?: keyart ?: pic(@"banner");
    c.logo = logo ? trimmed(logo) : nil;
    /* the band's slides: the main menu, the store's key art and screenshot (after the first, only pictures wide enough
     * for the band at 2x: the 3rd Reich's 710-pixel screenshot stays on its card); the panel's heroes (the menu's team;
     * the 3rd Reich's are on the right of its menu) */
    NSMutableArray *sl = [NSMutableArray array];
    for (NSImage *im in @[c.hero ?: NSNull.null, keyart ?: NSNull.null, c.shot ?: NSNull.null, pic(@"shot2") ?: NSNull.null, pic(@"shot3") ?: NSNull.null])
        if ([im isKindOfClass:NSImage.class] && ![sl containsObject:im] && (!sl.count || pixels_wide(im) >= 1600)) [sl addObject:im];
    c.slides = sl; c.portrait = heroes ?: pic(@"hero") ?: keyart;
    c.portraitX = !heroes && pic(@"hero") ? 0.97 : 0.5;
}

// ---------------------------------------------------------------- the window
/* The cards, tiles and panels for the saved settings (ff_settings' keys); each change goes back into `settings`. */
static FFLaunchView *ff_launch_view(NSMutableDictionary *settings, NSString *data)
{
    FFLaunchView *v = [[FFLaunchView alloc] initWithFrame:NSMakeRect(0, 0, WIN_W, WIN_H)];
    FFRow *(^row)(NSString *, NSString *, NSArray *) = ^FFRow *(NSString *title, NSString *key, NSArray *choices) {
        FFRow *r = [FFRow new]; r.title = title; r.key = key; r.choices = choices; r.index = index_of(choices, settings[key], 0); return r;
    };
#ifdef FF_SUITE
    if (!settings[@"gameChosen"] && !game_ready(@"ff") && game_ready(@"ff3r")) settings[@"game"] = @"ff3r";   /* first time: a game that is set up */
#elif defined(FF3R_EDITION)
    settings[@"game"] = @"ff3r";
#endif
    /* the cards */
    FFCard *ff = [FFCard new], *r3 = [FFCard new];
    ff.key = @"ff"; ff.title = @"Freedom Force"; ff.name = @"The first campaign · 2002"; ff.caption = @"Patriot City";
    ff.era = @"Patriot City on Metal · your GOG copy, recompiled";
    r3.key = @"ff3r"; r3.title = @"Freedom Force vs the 3rd Reich"; r3.name = @"The sequel · 2005"; r3.caption = @"vs the 3rd Reich";
    r3.era = @"The war years on Metal · your GOG copy, recompiled";
    for (FFCard *c in @[ff, r3]) {
        c.ready = card_ready(c.key);
#ifdef FF_SUITE
        c.badge = c.ready ? nil : @"SET UP";
#else
        c.badge = c.ready ? nil : @"NOT INSTALLED";
#endif
        load_card_art(c, art_dir(c.key, data));
    }
    v.cards = @[ff, r3]; v.chosen = [settings[@"game"] isEqual:@"ff3r"] ? 1 : 0;
    NSString *blueDir = art_dir(@"ff", data);
    v.blue = [[NSImage alloc] initWithContentsOfFile:[blueDir stringByAppendingPathComponent:@"blue.png"]]
             ?: [[NSImage alloc] initWithContentsOfFile:[art_dir(@"ff3r", data) stringByAppendingPathComponent:@"blue.png"]];
    /* the rows */
    FFRow *res = row(@"Resolution", @"resolution", resolution_choices(settings[@"resolution"])), *lang = row(@"Language", @"language", language_choices_for(settings[@"game"]));
    FFRow *window = row(@"Window", @"fullscreen", window_choices()), *notch = row(@"Notch", @"notch", notch_choices());
    FFRow *fps = row(@"Frame Rate", @"frameRate", framerate_choices()), *vsync = row(@"Vertical Sync", @"vsync", vsync_choices());
    NSArray *cc = crashlog_choices();   /* the crash log (crash_log.h) */
    FFRow *crash = row(@"Crash Log", @"crashLog", @[@{@"value": @YES, @"label": cc[0][@"label"], @"note": cc[0][@"note"]}, @{@"value": @NO, @"label": cc[1][@"label"], @"note": cc[1][@"note"]}]);
    NSArray<FFRow *> *all = @[res, lang, window, notch, fps, vsync, crash];
    for (FFRow *r in all) settings[r.key] = r.choices[r.index][@"value"];   /* a saved value no longer offered: the first choice */
    v.onChange = ^{ for (FFRow *r in all) settings[r.key] = r.choices[r.index][@"value"]; };
    /* the tiles */
    FFSection *display = [FFSection new], *language = [FFSection new], *guide = [FFSection new], *files = [FFSection new], *updates = [FFSection new];
    display.title = @"Display"; display.rows = notch_height() > 0 ? @[res, window, notch, fps, vsync] : @[res, window, fps, vsync];
    display.summary = ^NSString * {
        NSString *rs = [res.choices[res.index][@"value"] isEqual:@"display"] ? @"This Display" : res.choices[res.index][@"label"];
        return [NSString stringWithFormat:@"%@ · %@ · %@%@", window.choices[window.index][@"label"], rs, fps.choices[fps.index][@"label"],
                [vsync.choices[vsync.index][@"value"] boolValue] ? @" · VSync" : @""];
    };
    __weak FFLaunchView *wv0 = v;
    language.title = @"Language"; language.summary = ^NSString * { return lang.choices[lang.index][@"label"]; };
    language.activate = ^{   /* the next language the chosen game has */
        if (lang.choices.count < 2) return;
        lang.index = (lang.index + 1) % (NSInteger)lang.choices.count; settings[@"language"] = lang.choices[lang.index][@"value"];
        wv0.needsDisplay = YES;
    };
    guide.title = @"Key Guide"; guide.guide = key_guide(); guide.summary = ^NSString * { return @"Mouse and camera"; };
    FFRow *(^open)(NSString *, NSString *, NSString *, NSString *(^)(void)) = ^FFRow *(NSString *title, NSString *label, NSString *note, NSString *(^path)(void)) {
        FFRow *r = [FFRow new]; r.title = title; r.choices = @[@{@"value": @"", @"label": label, @"note": note}];
        r.activate = ^{ NSString *p = path(); if (p) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:p]]]; };
        return r;
    };
    files.title = @"Files"; files.summary = ^NSString * { return @"Saves and logs"; };
    NSString *(^here)(void) = ^NSString * {   /* the chosen game's data folder */
        NSDictionary *r = ff_game(settings[@"game"]); return r ? r[@"data"] : data;
    };
    files.rows = @[open(@"Saved Games", @"Show", @"Your campaigns, kept across updates", ^NSString * {
                        NSString *p = [here() stringByAppendingPathComponent:@"game/data/SaveGames"];
                        [NSFileManager.defaultManager createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:nil]; return p; }),
                   open(@"Data Folder", @"Show", @"Settings, language files, crash reports", ^NSString * { return here(); }),
                   open(@"Last Play Log", @"Show", @"What the last game wrote: for bug reports", ^NSString * {
                        NSString *l = getenv("DS_LOG_FILE") ? @(getenv("DS_LOG_FILE")) : nil;
                        NSDictionary *gi = ff_game(settings[@"game"]);
                        if (gi[@"log"]) l = [gi[@"data"] stringByAppendingPathComponent:[gi[@"log"] stringByAppendingString:@".log"]];
                        if (l && [NSFileManager.defaultManager fileExistsAtPath:l]) return l;
                        NSAlert *a = [NSAlert new]; a.messageText = @"No play log yet"; a.informativeText = @"The app writes one each time the game runs. Press Play, then come back here.";
                        [a runModal]; return nil; })];
    updates.title = @"Updates";
    FFSection *crashSec = [FFSection new]; crashSec.title = @"Crash Log"; crashSec.rows = @[crash]; crashSec.caption = CRASHLOG_CAPTION;
    crashSec.summary = ^NSString * { return [crash.choices[crash.index][@"value"] boolValue] ? @"On · Nothing personal; sent only if you choose" : @"Off · No log is kept"; };
    v.sections = @[display, language, guide, files, crashSec, updates]; v.open = -1; v.focus = -1; v.hover = v.pressed = HIT_NONE;
    void (^chosen)(NSString *) = ^(NSString *k) {   /* a card chosen: its languages, the Play button's word */
        settings[@"game"] = k;
        lang.choices = language_choices_for(k); lang.index = index_of(lang.choices, settings[@"language"], 0);
        settings[@"language"] = lang.choices[lang.index][@"value"];
#ifdef FF_SUITE
        wv0.playTitle = card_ready(k) ? nil : @"SET UP";
        wv0.note = card_ready(@"ff") && card_ready(@"ff3r") ? nil : @"Drop a game's GOG folder on this window to set it up.";
#endif
        wv0.needsDisplay = YES;
    };
    chosen(settings[@"game"]);
    v.onGame = chosen;
    return v;
}

/* which game a dropped folder holds: its executable at most 4 levels down */
static BOOL holds_exe(NSString *dir, NSString *exe, int depth)
{
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *n in [fm contentsOfDirectoryAtPath:dir error:nil]) {
        if ([n caseInsensitiveCompare:exe] == NSOrderedSame) return YES;
        NSString *sub = [dir stringByAppendingPathComponent:n]; BOOL isdir = NO;
        if (depth < 4 && ![n hasPrefix:@"."] && ![n.pathExtension isEqualToString:@"app"] && [fm fileExistsAtPath:sub isDirectory:&isdir] && isdir && holds_exe(sub, exe, depth + 1)) return YES;
    }
    return NO;
}
NSString *ff_dropped_folder, *ff_dropped_game;   /* the downloaded app: a game folder dropped on the window (ds_launcher_run returns 8) */
NSString *ff_drop_game(NSString *path)            /* "ff" or "ff3r" for a folder holding that game, else nil */
{
    if (holds_exe(path, @"ffvt3r.exe", 0)) return @"ff3r";
    if (holds_exe(path, @"fforce.exe", 0)) return @"ff";
    return nil;
}

int ds_launcher_run(const char *game_dir, const char *data_dir)
{
    NSString *data = @(data_dir), *plist = [data stringByAppendingPathComponent:@"launcher.plist"]; (void)game_dir;
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:plist] ?: @{};
    NSMutableDictionary *settings = [ff_settings(saved) mutableCopy];
    if (saved[@"game"]) settings[@"gameChosen"] = @YES;   /* (not saved: ff_launch_view's first choice of game) */
    const char *shot = getenv("DS_LAUNCHER_SHOT");
    if (getenv("DS_NO_LAUNCHER") && !shot) { if (!getenv("FF_SETTINGS_SET")) ff_apply_settings(settings); return 1; }
    FFLaunchView *v = ff_launch_view(settings, data);
    [settings removeObjectForKey:@"gameChosen"];
    NSString *updater = getenv("DS_UPDATER") ? @(getenv("DS_UPDATER")) : nil, *branch = getenv("DS_UPDATE_BRANCH") ? @(getenv("DS_UPDATE_BRANCH")) : @"main";
    NSString *built = getenv("DS_BUILT_COMMIT") ? @(getenv("DS_BUILT_COMMIT")) : @"";
    if (![NSFileManager.defaultManager isExecutableFileAtPath:updater ?: @""]) updater = nil;
    BOOL nightly = [branch isEqualToString:@"nightly"];
    v.tagline = nightly ? @"NIGHTLY · NATIVE FOR APPLE SILICON" : @"NATIVE FOR APPLE SILICON";
    v.footer = [NSString stringWithFormat:@"BUILD %@ · METAL", built.length ? short_commit(built) : @DS_BUILD];
    {   /* a game without its art yet (the downloaded app before setup): the stores' pictures, fetched while the window shows */
        __weak FFLaunchView *wf = v;
        for (FFCard *c in v.cards) {
            if (c.storeArt) continue;
            NSString *dir = art_dir(c.key, data);
            if (shot) { if (fetch_art(dir, c.key)) load_card_art(c, dir); continue; }
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                if (fetch_art(dir, c.key)) on_main(^{ load_card_art(c, dir); wf.backdrop = nil; wf.needsDisplay = YES; });
            });
        }
    }
    FFSection *upd = v.sections.lastObject;
    __block int ustate = updater ? UPD_CHECKING : UPD_NONE; __block NSString *latest = nil;
    __weak FFLaunchView *wv = v;
    upd.summary = ^NSString * { return update_summary(ustate, branch, built, latest); };
    void (^check)(void) = ^{
        if (!updater) return;
        ustate = UPD_CHECKING; wv.needsDisplay = YES;
        void (^done)(NSString *) = ^(NSString *l) { latest = l; ustate = !l ? UPD_ERROR : [l isEqualToString:built] ? UPD_CURRENT : UPD_AVAILABLE; wv.needsDisplay = YES; };
        if (shot) { done(update_check(updater)); return; }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ NSString *l = update_check(updater); on_main(^{ done(l); }); });
    };
    upd.activate = ^{
        if (ustate == UPD_CHECKING || !updater) return;
        if (ustate != UPD_AVAILABLE) { check(); return; }
        int lock = ff_session_lock(data, YES);
        if (lock < 0) { NSAlert *a = [NSAlert new]; a.messageText = @"Freedom Force is running"; a.informativeText = @"Quit the game before updating."; [a runModal]; return; }
        NSAlert *a = [NSAlert new];
        a.messageText = [NSString stringWithFormat:@"Update to the newest %@?", nightly ? @"Nightly" : @"version"];
        a.informativeText = [branch isEqualToString:@"release"] ? [NSString stringWithFormat:@"%@ is downloaded from GitHub and replaces this app. Your game, saves and settings are kept; if the game's code changed, it is rebuilt from your copy when the app starts again.", latest]
                          : [NSString stringWithFormat:@"The %@ branch (%@) is downloaded from GitHub and the app is rebuilt from your own copy of the game, "
                             "which takes a few minutes. Your game folder, saved games and settings are kept. The app restarts when it is done.", branch, short_commit(latest)];
        [a addButtonWithTitle:@"Update"]; [a addButtonWithTitle:@"Cancel"];
        if ([a runModal] != NSAlertFirstButtonReturn) { close(lock); return; }
        BOOL ok = update_run(wv.window, updater, branch, [data stringByAppendingPathComponent:@"update.log"]);
        close(lock);
        if (ok) {
            NSString *app = updater.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
            NSTask *o = [NSTask new]; o.executableURL = [NSURL fileURLWithPath:@"/usr/bin/open"]; o.arguments = @[@"-n", app];
            [o launchAndReturnError:nil]; [o waitUntilExit];
            exit(0);
        }
        check();
    };
    if (shot) {   /* development: the window as an image; no update is checked or installed */
        updater = nil; ustate = getenv("DS_UPDATER") ? UPD_CURRENT : UPD_NONE;
        const char *openName = getenv("DS_LAUNCHER_OPEN") ?: getenv("DS_LAUNCHER_SECTION");
        if (openName) for (NSInteger i = 0; i < (NSInteger)v.sections.count; i++) if ([v.sections[i].title caseInsensitiveCompare:@(openName)] == NSOrderedSame) v.open = i;
        if (getenv("DS_LAUNCHER_FOCUS")) v.focus = atoi(getenv("DS_LAUNCHER_FOCUS"));
        if (getenv("DS_LAUNCHER_GAME")) [v choose:atoi(getenv("DS_LAUNCHER_GAME"))];
        if (getenv("DS_LAUNCHER_HOVER")) v.hover = atoi(getenv("DS_LAUNCHER_HOVER"));
        v.t = getenv("DS_LAUNCHER_TIME") ? atof(getenv("DS_LAUNCHER_TIME")) : 4.0; v.switchT = -10; v.prevChosen = v.chosen;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)v.bounds.size.width * 2 pixelsHigh:(NSInteger)v.bounds.size.height * 2
                                                                    bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        rep.size = v.bounds.size;
        [v displayRectIgnoringOpacity:v.bounds inContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
        if (getenv("DS_LAUNCHER_TIMING")) {
            double t0 = CACurrentMediaTime();
            for (int k = 0; k < 60; k++) { v.t += 1.0 / 60; [v displayRectIgnoringOpacity:v.bounds inContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]]; }
            fprintf(stderr, "frame: %.1f ms\n", (CACurrentMediaTime() - t0) * 1000 / 60);
        }
        BOOL ok = [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(shot) atomically:YES];
        fprintf(stderr, "Freedom Force launcher preview: %s\n", ok ? "saved" : "failed");
        return 0;
    }
    NSWindow *w = [[NSWindow alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskFullSizeContentView
                                                backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO; w.titlebarAppearsTransparent = YES; w.titleVisibility = NSWindowTitleHidden; w.movableByWindowBackground = YES;
    w.title = nightly ? @"Freedom Force Nightly" : @"Freedom Force"; w.backgroundColor = navy(); w.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    w.contentView = v; [w center]; [w makeFirstResponder:v];
    __block int result = 0;
    v.onPlay = ^{
        NSError *error = nil;
        if (![settings writeToURL:[NSURL fileURLWithPath:plist] error:&error]) fprintf(stderr, "Freedom Force launcher: settings not saved: %s\n", error.localizedDescription.UTF8String);
#ifndef FF_SUITE
        if (!wv.card.ready) {   /* an app installed without that game */
            NSAlert *a = [NSAlert new]; a.messageText = [NSString stringWithFormat:@"%@ isn't installed", wv.card.title];
            a.informativeText = [wv.card.key isEqual:@"ff3r"] ? @"Add it from your GOG copy with the project's installer:\n\n./install.sh --ff3r-dir \"/path/to/Freedom Force vs the 3rd Reich\"\n\nFreedom Force stays as it is."
                                                         : @"This app holds only Freedom Force vs the 3rd Reich."; [a runModal]; return;
        }
#endif
#ifdef FF3R_EDITION
        result = 1; [NSApp stopModal];                                  /* this binary is the 3rd Reich */
#else
        result = [settings[@"game"] isEqual:@"ff3r"] ? 4 : 1; [NSApp stopModal];   /* 4: the 3rd Reich (host/main.m, ff_suite.m) */
#endif
    };
    v.onQuit = ^{ result = 0; [NSApp stopModal]; };
#ifdef FF_SUITE
    [v registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    v.onDrop = ^BOOL(NSArray<NSString *> *paths) {
        for (NSString *p in paths) { NSString *g = ff_drop_game(p); if (!g) continue;
            ff_dropped_folder = p; ff_dropped_game = g; settings[@"game"] = g;
            [settings writeToURL:[NSURL fileURLWithPath:plist] error:nil];
            result = 8; [NSApp stopModal]; return YES; }
        NSAlert *a = [NSAlert new]; a.messageText = @"That isn't one of the games";
        a.informativeText = @"Drop the folder of your GOG copy of Freedom Force or Freedom Force vs the 3rd Reich on the window."; [a runModal];
        return NO;
    };
#endif
    id closeObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSWindowWillCloseNotification object:w queue:nil usingBlock:^(NSNotification *n) { (void)n; [NSApp stopModal]; }];
    check();
    [NSApp activateIgnoringOtherApps:YES]; [w makeKeyAndOrderFront:nil];
    if (getenv("DS_LAUNCHER_PLAY")) {   /* development: Play pressed once the window is up (no keystrokes needed) */
        void (^press)(void) = v.onPlay; unsetenv("DS_LAUNCHER_PLAY");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (press) press(); });
    }
    /* the animation, 60 times a second, in the modal loop's mode too */
    v.switchT = -10; v.prevChosen = v.chosen; double t0 = CACurrentMediaTime();
    NSTimer *anim = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer *tm) {
        FFLaunchView *sv = wv; if (!sv) return; double t = sv.t = CACurrentMediaTime() - t0; sv.needsDisplay = YES;
        /* a controller drives the same keys: A Return, B Escape (back, then Quit), D-pad or left stick the arrows */
        static uint32_t was; uint32_t now = 0;
        for (GCController *c in GCController.controllers) { GCExtendedGamepad *g = c.extendedGamepad; if (!g || !NSApp.active) continue;
            now |= (g.buttonA.pressed ? 1u : 0) | (g.buttonB.pressed ? 2u : 0) |
                   (g.dpad.up.pressed || g.leftThumbstick.yAxis.value > 0.6 ? 4u : 0) | (g.dpad.down.pressed || g.leftThumbstick.yAxis.value < -0.6 ? 8u : 0) |
                   (g.dpad.left.pressed || g.leftThumbstick.xAxis.value < -0.6 ? 16u : 0) | (g.dpad.right.pressed || g.leftThumbstick.xAxis.value > 0.6 ? 32u : 0); }
        static const unsigned short codes[6] = {0x24, 0x35, 0x7e, 0x7d, 0x7b, 0x7c};
        for (int b = 0; b < 6; b++) if ((now & ~was) & (1u << b)) [sv key:codes[b]];
        was = now;
        static double lastT; if (getenv("DS_LAUNCHER_TIMING") && t - lastT >= 1) { fprintf(stderr, "fps: %.0f\n", frames_drawn / (t - lastT)); frames_drawn = 0; lastT = t; }
    }];
    [[NSRunLoop currentRunLoop] addTimer:anim forMode:NSRunLoopCommonModes];
    [NSApp runModalForWindow:w];
    [anim invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:closeObserver];
    v.onPlay = nil; v.onQuit = nil; v.onChange = nil; v.onDrop = nil;
    if (result == 1 || result == 4) { v.starting = YES; v.needsDisplay = YES; [w displayIfNeeded]; ff_apply_settings(settings); }
    [w orderOut:nil];
    return result;
}
