# Klara in C++ and QML

The Klara desktop from `klara/` (Dart/Flutter), rewritten in C++23, Qt 6 and
QML. So far: the windows, their style, everything around them (Dock, Pane,
menus, Overview, Workspaces, Alt+Tab, app grid), and Klara Files with the icons
on the desktop. `klara/` stays as the reference.

## Build

Needs CMake, Ninja, LLVM (clang and lld) and Qt 6.8 or newer with Shader Tools
and SVG; Wayland Compositor to run programs, and Widgets for the style of Qt
programs.

```sh
cmake --preset release -DCMAKE_PREFIX_PATH=$HOME/Qt/6.8.3/gcc_64
cmake --build --preset release
ctest --preset release
```

`KLARA_LLVM=21` in the environment picks `clang++-21` and its tools.

## Run

```sh
build/release/bin/klara             # the desktop with simulated windows
build/release/bin/klara --wayland   # a Wayland compositor: real programs
```

With `--wayland` it prints the name of its socket; programs started from the
Dock and the app grid connect by themselves, others with
`WAYLAND_DISPLAY=klara-0 program`. They get Klara's GTK theme and Qt style.

`--fullscreen` takes the whole screen. That is how it runs on nexit, where
`launchd` starts it (`session/`) on the compositor of `nexit-wayland`.

`KLARA_WALLPAPER=picture.jpg` sets another wallpaper.

## Keys

| | |
|---|---|
| F4 | Apps |
| F3 | Overview |
| Super+F3 | Show the desktop |
| Ctrl+Down | Windows of this app |
| Alt+Tab | Switch windows |
| Super+Arrows | Window to a side or corner |
| Ctrl+Left, Ctrl+Right | Workspaces |
| Ctrl+Super+F | Full screen |
| Ctrl+Super+D | Dark mode |
| Shift while minimizing | Slow motion |

In Klara Files and on the desktop:

| | |
|---|---|
| Ctrl+1, 2, 3, 4 | Icons, List, Columns, Gallery |
| Space | Preview |
| F2, Enter | Rename |
| Ctrl+O, Alt+Down | Open |
| Alt+Up, Ctrl+[, Ctrl+] | Parent folder, back, forward |
| Ctrl+Shift+N | New folder |
| Ctrl+C, Ctrl+X, Ctrl+V | Copy, cut, paste; Ctrl+Alt+V moves |
| Ctrl+D | Duplicate |
| Delete, Shift+Delete | To the Trash, delete for good |
| Ctrl+Shift+Backspace | Empty the Trash |
| Ctrl+Z | Undo |
| Ctrl+I | Properties |
| Ctrl+F | Search |
| Ctrl+Shift+. | Hidden files |
| Alt while dropping | Copy instead of move |

`~/.config/klara/files.json` says how new windows look. Not there yet: mounting
and ejecting disks, pods and AppImages, the file chooser for other programs, and
Skal; for programs in a terminal `KLARA_TERMINAL` names one.

## Where things are

| | |
|---|---|
| `src/core` | The state of the desktop; no interface |
| `src/files` | Klara Files: what it does with files, and its models |
| `src/ui` | Models and items for QML: windows, Dock, glass, genie |
| `src/wayland` | The compositor, and the style given to programs |
| `src/style`, `style/` | The Qt style and the GTK theme |
| `qml/`, `shaders/` | The interface |
