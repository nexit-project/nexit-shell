# Klara in C++ and QML

The Klara desktop from `klara/` (Dart/Flutter), rewritten in C++23, Qt 6 and
QML. So far: the windows, their style, everything around them (Dock, Pane,
menus, Overview, Workspaces, Alt+Tab, app grid), search, and the login window.
Klara Files and the terminal Skal are programs in `nexit-apps`. `klara/` stays as
the reference.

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
`loginwindow` of `nexit-core` starts it on the compositor of `nexit-wayland`
(`session/` has the service). `--login` is the login window instead of the desktop.

The wallpapers are the photos in `assets/wallpapers` (from Unsplash, named after
the photographer); right click on the desktop → Change Wallpaper….
`KLARA_WALLPAPER=picture.jpg` sets another one.

## Keys

| | |
|---|---|
| F4 | Apps |
| F3 | Overview |
| Super+S | Search apps, settings and files; Ctrl+Return shows a file in its folder |
| Shift+Super+V | Clipboard history |
| Ctrl+Super+Q | Lock the screen |
| Super+F3 | Show the desktop |
| Ctrl+Down | Windows of this app |
| Alt+Tab | Switch windows |
| Super+Arrows | Window to a side or corner |
| Ctrl+Left, Ctrl+Right | Workspaces |
| Ctrl+Super+F | Full screen |
| Ctrl+Super+D | Dark mode |
| Shift while minimizing | Slow motion |

The programs are in `nexit-apps`. Klara Files is started with the desktop, for
it draws the icons on the wallpaper; if it ends it is started again.

## Login, lock and sleep

`klara` cannot check a password. Who starts it gives it a socket in
`NEXIT_LOGIN_FD` and answers there; `src/session/login_link.h` describes how.
Without one there is no Lock Screen and no Sleep. The screen locks by itself
after 10 minutes without mouse and keyboard, and before the computer sleeps;
`lock_after` in `~/.local/state/klara/session.json` has the minutes, 0 is never.

The clipboard history is only in memory. What a password manager marks as secret
is not in it, and a switch turns it off.

## Leaving

Log Out, Restart and Shut Down ask first, then close the apps and remember what
was open. The desktop only ends; its exit status tells who started it what to do
next: 90 restart, 91 shut down. They can be chosen when `NEXIT_SESSION_LEAVES=1`.

## Where things are

| | |
|---|---|
| `src/core` | The state of the desktop; no interface |
| `src/search` | Search and the clipboard history |
| `src/session` | The login window, lock screen, log out, restart, shut down, opening again |
| `src/ui` | Models and items for QML: windows, Dock, glass, genie |
| `src/wayland` | The compositor, and the style given to programs |
| `src/style`, `style/` | The Qt style and the GTK theme |
| `qml/`, `shaders/` | The interface |
