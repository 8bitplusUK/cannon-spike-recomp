# Cannon Spike — native Windows recompilation

Brought to you by **8bitplus** ([www.8bitplus.co.uk](https://www.8bitplus.co.uk)).

A static recompilation of the Sega Dreamcast game *Cannon Spike* (USA, T1215N) to a native
Windows program, built with [dream-recomp](https://github.com/phobos665/dream-recomp).
dream-recomp translates the game's SH-4 machine code into C++. It also emulates the console's
hardware: the PowerVR2 graphics on Vulkan, and the AICA sound chip.

**This repository contains no game data.** You need your own copy of the disc, dumped to a
`.gdi` image. The installer reads the game's program from that image and compiles it on your
machine. Nothing from the disc leaves your computer or goes into this repository.

## Status

Playable. Long play tests (up to 13 minutes) reached Mission 6 with Cammy and part of a run
with Simone, with no crashes. Each character plays the stages and bosses in a different order,
so other characters' runs may still find bugs.

- Graphics, sound, memory-card saves, keyboard and game controller (an Xbox controller works).
- Runs at the original 60 Hz.

## Requirements

- Windows 10 or 11, 64-bit.
- A GPU with a Vulkan driver (any recent NVIDIA, AMD or Intel GPU).
- Your *Cannon Spike* disc image: **USA release, T1215N, `.gdi` format**. The installer
  checks the game program on the disc and refuses other versions, because the recompilation
  settings are specific to this exact program.
- About 1 GB of free disk space for the build. A few minutes of compiling.
- [MSYS2](https://www.msys2.org/) for the compiler. If it is missing, the installer offers to
  install it with `winget` and then adds the packages it needs. It is only needed to build the
  game, not to play it.

## Install

1. Download this repository (**Code → Download ZIP**) and extract it to a folder of your
   choice, for example `C:\Games\Cannon Spike Recomp`. Cloning it with git also works.
2. **Copy your disc image into that same folder**, next to `install.cmd`: the `.gdi` file
   *and all the track files it lists* (`.bin` and `.raw`). A `.gdi` is only a small index;
   the game is in the track files, and they must stay together. Any file name works, for
   example `Cannon Spike v1.001 (2000)(Capcom)(US)[!].gdi`.

   ```
   Cannon Spike Recomp\
     install.cmd
     install.ps1
     README.md
     dream-recomp\
     Cannon Spike v1.001 (2000)(Capcom)(US)[!].gdi     <- your disc image
     ...the track files (.bin / .raw) listed in it
   ```
3. Double-click **`install.cmd`**. It finds the `.gdi` in the folder by itself. If there is
   none, or more than one, it asks you to choose.
4. Wait for it to finish. It takes several minutes and shows a progress bar and an elapsed time.
   The step counter stops near the end for a few minutes while the largest file compiles.
   That is normal.

The installer:

1. checks the build tools (MSYS2 UCRT64: GCC, CMake, Ninja, SDL3, Vulkan, shaderc, Python);
2. checks that the disc is the USA release;
3. extracts the files to `dream-recomp\games\cannonspike\extracted\`;
4. verifies the game program's SHA-256;
5. recompiles the game;
6. puts the finished game in the **`Cannon Spike`** folder, as `Cannon Spike.exe` with the
   libraries it needs, and offers to put a shortcut on the desktop.

Logs of each step are kept in `install-logs\`. Include them if you report a problem.

Options: `install.cmd -Gdi "D:\path\game.gdi"` uses a disc image somewhere else. Use
`install.cmd -Msys D:\msys64` if MSYS2 is installed somewhere other than `C:\msys64`.

Keep the disc image where it is after installing. The game reads stage data and music from it
while it runs. If it is in the folder as described above, you can move the whole folder. If
you move the disc image on its own, run `install.cmd` again.

## Play

Double-click **`Cannon Spike\Cannon Spike.exe`**, or the desktop shortcut. It is a normal
Windows program, and MSYS2 is not needed to run it.

- The memory card and a log of the last session are saved in `Cannon Spike\saves\`.
- Controller: plugged-in game controllers work. Press View (Back) or F1 to change the bindings.
- From a command prompt, the exe takes options, for example
  `"Cannon Spike.exe" --config cannonspike.toml --window --scale 2` to render at twice the
  resolution. `--help` lists them all.

## What is in this repository

| Path | What |
|---|---|
| `install.cmd`, `install.ps1` | First-run recompile |
| `dream-recomp/` | dream-recomp at upstream commit `51ca276` plus the local changes below |
| `dream-recomp/games/cannonspike/cannonspike.toml` | The game's recompilation settings |
| `patches/dream-recomp-local-changes.patch` | Every change made to upstream dream-recomp, as one diff |

Local changes to dream-recomp (details in the patch and in comments marked "Local patch"):

- **Translator:** interrupts delivered on resume now record the resume address. This fixed
  freezes after difficulty select and during boss explosions.
- **Memory:** a fast path for main RAM, about 2x faster.
- **Audio:** buffer priming and pacing fixes. This removed the crackle.
- **Windows:** requests the performance cores on hybrid Intel CPUs.
- **Renderer:** translucent-polygon sorting uses the visible depth. This fixed clipping on the
  title logo.
- **Renderer:** the texture cache evicts old textures. This fixed white, untextured stages late
  in long sessions.
- **Launcher:** a window-presentation fix, and the dev flag `--screenshot-every`.
- **Launcher:** started with no options and with one game config beside it, the exe plays that
  game in a window, saves beside itself and hides its console. This is what makes
  `Cannon Spike.exe` double-clickable.

## Licence

dream-recomp is licensed under the GNU GPL v2 (`dream-recomp/LICENSE`). This repository is a
modified copy of it and is distributed under the same licence. The bundled libchdr is under
its own BSD licence (`dream-recomp/third_party/libchdr/LICENSE.txt`).

*Cannon Spike* is © Capcom / Psikyo. This project is not affiliated with or endorsed by Capcom
or Sega, and it does not distribute any part of the game.
