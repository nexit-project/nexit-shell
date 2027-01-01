# Progress

What is done and how it was checked. What comes next is in [PLAN.md](PLAN.md).

## Klara Files (2027-01-01)

The file manager and the icons on the desktop, rewritten from Dart in C++ and
QML.

| Part | State |
|---|---|
| Views: Icons, List, Columns, Gallery | Done |
| Sidebar, toolbar, path, search | Done |
| Preview, Properties, questions, progress | Done |
| Copy, move, rename, duplicate, link, compress, extract, Trash, undo | Done |
| Open With, clipboard, menus, keys | Done |
| Icons on the desktop | Done |
| Dragging files | Done; a file dragged from the desktop to Documents was moved |
| Disks (mount, eject), pods, AppImages, file chooser for other programs | Not there yet |

### Next to the original

Both versions drew the same files on a screen of 1440 × 900. A pixel counts as
different when its brightness differs by more than 16 of 255.

| Screen | Different pixels |
|---|---|
| Home | 0.85 % |
| Icons | 1.00 % |
| List | 2.35 % |
| Columns | 1.05 % |
| Columns with a preview | 3.65 % |
| Gallery | 0.89 % |
| Preview | 1.41 % |
| Question before deleting | 1.08 % |
| Properties | 1.58 % |
| Dark mode | 1.55 % |

Pictures: [screenshots](screenshots), and next to the original in
[screenshots/vs-flutter](screenshots/vs-flutter), ours on the left.

Why they differ:

- Qt draws letters a little heavier than Flutter. This is most of it.
- Only in the test of the original: it has no clock and no font for code, so
  the preview of a text shows black blocks.
- Open With lists programs by name; the original has them in the order in which
  the disk returns them, so another one can be first.
- In dark mode a file was selected in one picture and not in the other.

### Problems found and fixed

- Cut and paste copied the file instead of moving it where the system does not
  say who owns the clipboard. Cut files now carry the same mark as in KDE.
- Preview did not open with Space.
- Small pictures were enlarged in Gallery and Preview.
- The path at the bottom was on the left instead of the right.
- The wallpaper did not shine in at the edges of the sidebar.
- Esc did not close a menu opened with the right button, and keys went to the
  desktop instead of the window.
- The strip in Gallery was 10 pixels too high.

### Open

- Icons: 2 of 10 pictures differed by 5.4 % instead of 1.0 %, both times in the
  first run of a series. Not found out why yet; it did not happen again in six
  more runs.

### Checks

| Check | Result |
|---|---|
| Tests (`ctest`) | 6 of 6 passed |
| Messages from QML while running | None |
| Mouse and keys: menu and Esc, rename, delete, undo of both, selecting with a rectangle on the desktop | Work |
| Dragging a file from the desktop to Documents | 6 of 6 in a row. Two earlier tries failed, probably because the real mouse crossed the test window |
| Memory errors (ASan, UBSan; clang 18) | None in Klara: all tests, all views, and the actions above. One in a test, fixed |
| With `--wayland`, next to real programs | Not yet |
| Compiling with the Qt of nexit | No errors; all libraries that it needs are there. Not started in nexit yet |

## Windows and shell

Windows and their style, Dock, Pane, menus, Overview, Workspaces, Alt+Tab, app
grid, animations, the Wayland compositor, and the style of GTK and Qt programs.

- Tests passed, no memory errors.
- 0.3 to 0.6 % of the pixels differ from the original on most screens; 2.0 % in
  dark mode and 5.1 % in the app grid.
