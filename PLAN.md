# Plan

Klara, rewritten in C++23, Qt 6 and QML, becomes the desktop of
[nexit](https://github.com/nexit-project/nexit): its layer "Shell and programs".
It runs there with the Wayland of `nexit-wayland` and the Qt of `nexit-qt`.

## Where we are (2027-01-01)

| Part | State |
|---|---|
| Windows and their style, Dock, Pane, menus, Overview, Workspaces, Alt+Tab, app grid, animations | Done |
| Wayland compositor for programs, style of GTK and Qt programs | Done |
| Klara Files and the icons on the desktop | Works; see [PROGRESS.md](PROGRESS.md) |
| Build for nexit | Compiles with its Qt 6.12.1; not started there yet |

What nexit has already:

- Qt 6.12.1 with all that Klara uses: QML, Quick, Shader Tools, SVG,
  `WaylandCompositor`.
- `nexit-compositor`, on wlroots: opens the screens and shows windows. It has no
  mouse, keyboard or `layer-shell`.
- No graphics drivers (`drm-kmod`), so only tests without a screen.

## Which compositor (proposed, not decided)

There are two: Klara's own, on Qt, and `nexit-compositor`.

**Proposed: both, one inside the other.** Klara stays the compositor for
programs. `nexit-compositor` has the screen, mouse and keyboard, and shows Klara
on the whole screen.

- Glass, window style and animations stay as they are.
- `layer-shell` is not needed: the panels are inside Klara.
- The cost is one more step between a program and the screen. To be measured.

**The other way:** Klara as an ordinary program on wlroots. Glass, shadows and
the animations of windows would have to be written again in wlroots, and
`nexit-compositor` would need `layer-shell`.

## Steps

### 1. Finish Klara Files

- [x] Build and run all tests with the last fixes: keys while a menu is open,
      keys after a click in a window, the strip in Gallery
- [x] Try with the mouse: menu, rename, select with a rectangle, delete, undo
- [x] Check for memory errors (ASan)
- [ ] Try it with `--wayland`, next to real programs
- [x] Final pictures next to the Flutter original

### 2. Klara in nexit

- [x] Compile with `cmake --preset nexit`
- [ ] Start in QEMU without a screen, as `nexit-compositor` is tested
- [ ] Mouse and keyboard in `nexit-compositor`, and a program on the whole
      screen (changes `nexit-wayland`)
- [ ] `nexit-shell` as a part of the build and the disk image (changes `nexit`)
- [ ] Klara as a service of `launchd` (changes `nexit`)
- [ ] Tests for it in `tests/` of `nexit`
- [ ] Graphics drivers (`drm-kmod`) for a real screen (changes `nexit-core`)

### 3. The rest of Klara

- [ ] Settings
- [ ] Applets, notifications, clipboard history, search, screenshots
- [ ] Lock screen, login, end of session
- [ ] Choosing a wallpaper; more than one screen
- [ ] File chooser for other programs
- [ ] Disks: mount and eject. The original uses udisks; on nexit it has to be
      something else, such as Apple's DiskArbitration
- [ ] Skal, the terminal
- [ ] Pods and AppImages

Some of these use D-Bus in the original. Whether nexit keeps D-Bus is still open
there (`nexit-core/TODO.md`).

### 4. Optimize

After it runs in nexit: start time, memory, the cost of glass and blur, and of
the second compositor.

## Rules

- New code is in the root of this repository. `klara/` is the original, for
  reference, and is not changed.
- It has to look and behave like the original.
- C++23, CMake, LLVM. It builds with Qt 6.8 and newer, on Linux and for nexit.
