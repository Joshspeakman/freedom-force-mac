# Freedom Force for macOS (native Metal port)

![Freedom Force, native on Apple Silicon](media/hero.jpg)

> This repository holds no game files. You need your own copy of *Freedom Force* (GOG 1.3); the build reads it from
> your game folder and checks it against [`game/MANIFEST.txt`](game/MANIFEST.txt).

The goal is a native Apple Silicon build of *Freedom Force* (Irrational Games, 2002) drawing with Metal. It's made the
way the other ports were (Dungeon Siege, Dungeon Siege II, Diablo II, Fallout: New Vegas, The Sims, The Sims 2):
- the game's x86 code is statically recompiled to C, then compiled for arm64;
- a small Windows layer runs it;
- its Direct3D 8 drawing becomes Metal.

Players use their own copy. GOG's comes first; Steam's comes later.

- [`docs/PLAN.md`](docs/PLAN.md): the intent, what is known about the game, the phases, and which work needs the Mac.
- [`recomp/README.md`](recomp/README.md): the recompiler, the Windows layer and the hosts, imported from
  `sims-2-macos`, and how to build (`recomp/build_ff.sh`).
- `src/`: the renderers (Metal, and OpenGL for the Linux development host) and their command protocol.
- `game/MANIFEST.txt`: every file the GOG 1.3 installer (build 19478) installs, with its hash and size. The recompiler
  reads `fforce.exe`, the game's own `Standard.dll` and `Sound.dll`, and `python15.dll` from your game folder
  (`recomp/build_ff.sh "/path/to/Freedom Force"`), and checks each against this list.

## Screenshots

| | |
|---|---|
| ![The launch window](media/screenshots/screenshot-launcher.png) | ![Park](media/screenshots/screenshot-01-park.jpg) |
| ![Park fight](media/screenshots/screenshot-02-park-fight.jpg) |  |

## Status and installing

Plays in test mode on an Apple Silicon Mac: a new campaign reaches mission 1 and plays, saves load, every map (68)
loads and was toured, and the coverage test runs every character, power, state and effect without a crash. Not yet
checked on screen: real full screen and the notch, the Retina cursor, listening to the sound, a whole campaign. The
log is [`docs/PLAN.md`](docs/PLAN.md)'s "Done so far"; it is the status, not this paragraph. Installing needs the
Xcode command line tools:

```sh
./install.sh --gog-installer "setup_freedom_force_1.3_(19478).exe"   # GOG's offline installer (brew install innoextract)
./install.sh --game-dir "/path/to/Freedom Force"                     # or a game folder copied from Windows
./install.sh --nightly                                               # "Freedom Force Nightly.app", from the nightly branch
./install.sh --game-dir "/path/to/Freedom Force" --ff3r-dir "/path/to/Freedom Force vs the 3rd Reich"   # both games
```

*Freedom Force vs the 3rd Reich* (GOG 1.0, build 22094) goes into the same app with `--ff3r-dir`. The launch window is
laid out like the GTA Classics and Ghost Recon ones: a card for each game (its Steam screenshot and logo), the chosen
game's main menu art across the top (the 3rd Reich's composed from its own menu layers at install time), a row of tiles
(Display, Language, Key Guide, Files, Updates) and Quit / Play. The sequel's saves and settings go to
`~/Games/FreedomForceNative/vs-3rd-reich`; reinstalls, updates and `--nightly` keep it. The drag-and-drop app
(`recomp/setup/make_suite.sh` with `setup/suite.json`) is the same window as its own program (`recomp/host/ff_suite.m`):
a game not set up yet shows Set Up, and dropping either game's GOG folder on the window or the app sets that game up.

The app goes to `~/Applications`, and saves, settings and logs to `~/Games/FreedomForceNative`; the game folder is only
read. For developers, `recomp/tools/ff_iterate.sh` builds and runs a short test session (`DS_TEST=1`, muted audio, a
scratch data folder).

## Crash log

The launch window's **Crash Log** setting ("Keep a crash log") is on unless you turn it off. When the game stops
unexpectedly, a short log is saved in the data folder's `crash-logs` folder (the newest 20 are kept) and shown to you,
with Copy, Show the file and **Send report…**. It holds the game and its build, how it ended, where it stopped, your
macOS version and Mac model, the display options and the end of the session log. Nothing personal is collected: the
home folder, account and computer names, drive names and network addresses are removed, and no files or game media are
included. Nothing is sent on its own: Send report opens a GitHub issue page with the text filled in, which you read and
submit yourself (it needs a GitHub account). With the setting off, crashes are handled as before.
