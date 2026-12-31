# Pod

Инсталира, индексира, пуска и спира AppImage приложенията на Klara. Моделът е
като `.dmg` + Applications: едно приложение е един файл в `~/Applications`.

| Програма | Роля |
|---|---|
| `appd` | каталогът и процесите |
| `podctl` | същото от терминал |
| `sessiond` | заключване, захранване и акаунти (виж [session/README.md](../session/README.md)) |

```sh
go build -o bin/ ./cmd/...
go test -race ./...
bin/appd &
bin/podctl install ~/Downloads/Krita.AppImage
bin/podctl list
bin/podctl launch krita            # podctl ps, stop, uninstall, watch
```

`klara-session` пуска двете услуги сам. Без него: програмите в `~/.local/bin`, файловете от `systemd/` в
`~/.config/systemd/user/`, после `systemctl --user enable --now appd sessiond`.

## Как работи

- **Индексиране.** `appd` следи `~/Applications` и `/opt/ShellApps` с inotify.
  Име, версия, икона и MIME типове се четат с `unsquashfs`, **без файлът да се
  изпълнява**. Файл, копиран направо в папката, също се появява и получава `+x`.
- **Инсталиране.** Копие под временно име, проверка, после преименуване. Друга
  версия на същото приложение се сменя само с `replace`.
- **Пускане.** Всяко копие е в собствен `app-klara.pod-<пакет>-<копие>.scope`.
  Без работещ FUSE се ползва `--appimage-extract-and-run` в `~/.cache/shell/run/`.
- **Спиране.** SIGTERM до цялата cgroup, три секунди, после `cgroup.kill`.
- **Рестарт на `appd`** не спира приложенията; новият процес ги поема.
- Дневници: `~/.cache/shell/logs/<пакет>/`, последните пет.

## D-Bus

`appd` е `org.klara.Apps1`, `sessiond` е `org.klara.Session1` на session bus.
Методите, сигналите и правата са в [docs/DBUS.md](../docs/DBUS.md). Описани са в
кода (`methods()` в `internal/orchestrator` и `internal/session`) и се виждат с:

```sh
busctl --user introspect org.klara.Apps1 /org/klara/Apps1
```

## Ограничения

- **Това не е sandbox.** Приложенията имат правата на потребителя. Услугите само
  не им дават да командват други приложения.
- Подписите на AppImage не се проверяват.
- Само AppImage тип 2. Пускат се за Wayland; приложения само за X11 не тръгват оттук.
- Забило приложение не се открива автоматично.
