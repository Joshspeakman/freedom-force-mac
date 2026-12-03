/* Freedom Force's launch window as the downloaded app's own executable (setup/make_suite.sh, setup/suite.json): one
 * app for Freedom Force and Freedom Force vs the 3rd Reich, like GTA Classics. The window is the games' own launch
 * window (ff_launcher.m, built here with FF_SUITE): its Game row chooses which one Play starts, a game that isn't set up
 * yet says so, and a game folder dropped on the window or on the app sets that game up.
 *
 * Each game's binary sits beside this one (Contents/MacOS/FreedomForce, FreedomForce3R), with its settings in
 * Resources/setup/<binary>.json. Play on a game that is ready opens a fresh instance of this app that execs the game's
 * binary at once (exec_game), as GTA Classics does: the app in the Dock is the game, and macOS keeps Game Mode on. Play
 * on a game that isn't set up execs its binary with DS_SUITE set: it shows its setup window (Drop, Choose, Search;
 * setup/setup_ui.m), builds the game from the player's copy into ~/Games/<folder>, and comes back here.
 * The window's choices are kept in ~/Games/Freedom Force/launcher.plist and given to the game in its environment
 * (ff_apply_settings; FF_SETTINGS_SET keeps the game's own launch code from replacing them).
 *
 * Development: DS_LAUNCHER_SHOT=<png> renders the window to an image (ff_launcher.m); FFS_DRY=1 prints what Play would
 * run instead of running it. */
#define FF_SUITE 1
#pragma clang diagnostic ignored "-Wunused-function"   /* ff_launch_settings.h: the game side's helpers */
#include "ff_launcher.m"
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>

static NSArray<NSString *> *pending_open;   /* folders dropped on the app before its window was made */

/* the game's instance (see play): straight into the game, its stderr in the game's log (the previous one kept as .old
 * past 5 MB), the game's library (built by its setup in ~/Games/<folder>/recomp) bound */
static void exec_game(void)
{
    const char *names[5] = {"FFS_PLAY_BIN", "FFS_PLAY_EXE", "FFS_PLAY_GAME", "FFS_PLAY_DATA", "FFS_PLAY_LIB"};
    char *v[5]; for (int k = 0; k < 5; k++) { const char *e = getenv(names[k]); if (!e) return; v[k] = strdup(e); unsetenv(names[k]); }
    mkdir(v[3], 0755);
    const char *log = getenv("DS_LOG_FILE");
    if (log) {
        struct stat st;
        if (!stat(log, &st) && st.st_size > 5000000) { char old[2048]; snprintf(old, sizeof old, "%.*s.old.log", (int)(strlen(log) - 4), log); rename(log, old); }
        int fd = open(log, O_WRONLY | O_APPEND | O_CREAT, 0644); if (fd >= 0) { dup2(fd, 2); close(fd); }
    }
    setenv("DYLD_LIBRARY_PATH", v[4], 1);
    char *const argv[] = {v[0], "--exe", v[1], "--game", v[2], "--data", v[3], 0};
    execv(v[0], argv);
    fprintf(stderr, "Freedom Force: %s did not start: %s\n", v[0], strerror(errno));
}

static void say(NSString *msg, NSString *info) { NSAlert *a = [NSAlert new]; a.messageText = msg; a.informativeText = info; [NSApp activateIgnoringOtherApps:YES]; [a runModal]; }

/* a game that isn't set up: its own binary shows its setup window (given the folder dropped, if any) and comes back */
static void set_up(NSDictionary *g, NSString *folder)
{
    setenv("DS_SUITE", NSBundle.mainBundle.executablePath.fileSystemRepresentation, 1);
    if (folder) setenv("DS_SETUP_FOLDER", folder.fileSystemRepresentation, 1); else unsetenv("DS_SETUP_FOLDER");
    unsetenv("DS_NO_LAUNCHER");
    const char *bin = [g[@"bin"] fileSystemRepresentation]; char *const av[] = {(char *)bin, NULL};
    if (getenv("FFS_DRY")) { printf("set up: %s %s\n", bin, folder.UTF8String ?: ""); fflush(stdout); exit(0); }
    execv(bin, av);
    say(@"Setup did not start", @(strerror(errno)));
}

static void play(NSDictionary *g)
{
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:[g[@"game"] stringByAppendingPathComponent:g[@"exeName"]]]) {
        say(@"The game files are missing", [NSString stringWithFormat:@"Expected %@ in %@. Drop your game folder on the window to set it up again.", g[@"exeName"], g[@"game"]]);
        return;
    }
    NSMutableDictionary *env = [NSProcessInfo.processInfo.environment mutableCopy];
    for (NSString *k in @[@"DS_RESOLUTION", @"DS_WINDOWED", @"DS_NOTCH", @"DSR_FPSCAP", @"DSR_VSYNC", @"FF_LANGUAGE", @"FF_SETTINGS_SET"])
        if (getenv(k.UTF8String)) env[k] = @(getenv(k.UTF8String));                     /* the window's choices (ff_apply_settings) */
    env[@"DS_NO_LAUNCHER"] = @"1";
    env[@"DS_LOG_FILE"] = [g[@"data"] stringByAppendingPathComponent:[g[@"log"] stringByAppendingString:@".log"]];
    env[@"FFS_PLAY_BIN"] = g[@"bin"]; env[@"FFS_PLAY_EXE"] = g[@"exe"]; env[@"FFS_PLAY_GAME"] = g[@"game"]; env[@"FFS_PLAY_DATA"] = g[@"data"]; env[@"FFS_PLAY_LIB"] = g[@"lib"];
    [env removeObjectForKey:@"DS_SUITE"]; [env removeObjectForKey:@"DS_SETUP_FOLDER"];
    if (getenv("FFS_DRY")) {
        for (NSString *k in [env.allKeys sortedArrayUsingSelector:@selector(compare:)]) if ([k hasPrefix:@"DS"] || [k hasPrefix:@"FF"]) printf("%s=%s\n", k.UTF8String, [env[k] UTF8String]);
        fflush(stdout); exit(0);
    }
    /* a fresh instance of this app that never shows a window: it execs the game at once (main below). A full-screen game
     * window from the process that showed this window can stay black and off the front (as in the Diablo II port). */
    NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
    cfg.createsNewApplicationInstance = YES; cfg.environment = env; cfg.activates = YES;
    dispatch_semaphore_t done = dispatch_semaphore_create(0); __block NSError *failed = nil;
    [NSWorkspace.sharedWorkspace openApplicationAtURL:NSBundle.mainBundle.bundleURL configuration:cfg completionHandler:^(NSRunningApplication *app, NSError *err) {
        if (!app) failed = err ?: [NSError errorWithDomain:@"FreedomForce" code:1 userInfo:nil];
        dispatch_semaphore_signal(done);
    }];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    if (!failed) exit(0);
    say(@"The game did not start", failed.localizedDescription);
}

@interface FFSuite : NSObject <NSApplicationDelegate>
@end
@implementation FFSuite
- (void)application:(NSApplication *)app openFiles:(NSArray<NSString *> *)paths { pending_open = paths; [app replyToOpenOrPrint:NSApplicationDelegateReplySuccess]; }
- (void)applicationDidFinishLaunching:(NSNotification *)n
{
    dispatch_async(dispatch_get_main_queue(), ^{ [self run]; });   /* after a drop on the app's icon has been delivered */
}
- (void)run
{
    NSDictionary *ff = ff_game(@"ff");
    NSString *home = ff[@"data"] ?: [NSHomeDirectory() stringByAppendingPathComponent:@"Games/Freedom Force"];
    if (!getenv("DS_LAUNCHER_SHOT")) [NSFileManager.defaultManager createDirectoryAtPath:home withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *macos = NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent, *upd = [macos stringByAppendingPathComponent:@"update"];
    if ([NSFileManager.defaultManager isExecutableFileAtPath:upd]) {   /* the Updates panel: this release's updater (setup/update.sh) */
        setenv("DS_UPDATER", upd.fileSystemRepresentation, 1); setenv("DS_UPDATE_BRANCH", "release", 1);
        setenv("DS_BUILT_COMMIT", [ff[@"release"] ?: @"" UTF8String], 1);
    }
    for (NSString *p in pending_open) {                                    /* a folder dropped on the app's icon */
        NSString *which = ff_drop_game(p); NSDictionary *g = which ? ff_game(which) : nil;
        if (!g) { say(@"That isn't one of the games", @"Drop the folder of your GOG copy of Freedom Force or Freedom Force vs the 3rd Reich on the app."); continue; }
        if (![g[@"ready"] boolValue]) { pending_open = nil; set_up(g, p); }
        break;
    }
    pending_open = nil;
    for (;;) {
        int r = ds_launcher_run("", home.fileSystemRepresentation);
        if (r == 0) break;
        if (r == 8) {                                                      /* a folder dropped on the window */
            NSDictionary *g = ff_game(ff_dropped_game);
            if (g && ![g[@"ready"] boolValue]) set_up(g, ff_dropped_folder);
            continue;                                                      /* set up already: the window again, on that game */
        }
        NSDictionary *g = ff_game(r == 4 ? @"ff3r" : @"ff");
        if (!g) { say(@"This app is incomplete", @"Its games' settings (Resources/setup) are missing: download it again."); break; }
        if (![g[@"ready"] boolValue]) set_up(g, nil); else play(g);
    }
    [NSApp terminate:nil];
}
@end

int main(int argc, const char **argv)
{
    (void)argc; (void)argv;
    if (getenv("FFS_PLAY_BIN")) { exec_game(); return 1; }
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
            { NSMenu *bar = [NSMenu new]; NSMenuItem *it = [NSMenuItem new]; [bar addItem:it]; NSMenu *m = [NSMenu new];   /* Command-Q quits the launch window */
            [m addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"]; it.submenu = m; app.mainMenu = bar; }
        app.activationPolicy = NSApplicationActivationPolicyRegular;
        FFSuite *s = [FFSuite new]; app.delegate = s;
        [app run];
    }
    return 0;
}
