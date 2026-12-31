# Klara Desktop Suite

Версия 0.0.30. Автор: Ivan Ivanov <me@ivanov.pro>.

Десктоп система за Linux с Wayland. Обвивката е изцяло на Dart/Flutter.

| Компонент | Какво е |
|---|---|
| **Klara** | системата / композиторът |
| **Sora** | десктоп обвивката (`sora/`) |
| **Dock** | `packages/klara_dock` |
| **Klara Files** | файловият мениджър и живият десктоп (`packages/klara_files`) |
| **Pane** | горният панел с менюта (`packages/klara_pane`) |
| **Аплети** | Wi-Fi, VPN, Bluetooth, звук, яркост, батерия, език, часовник и др. горе вдясно (`packages/klara_applets`) |
| **Skal** | терминалът: табове, панели, търсене, профили (`packages/klara_skal`, `skal/`) |
| **Стил** | GTK и Qt програмите изглеждат и се държат като прозорците на Klara ([`style/`](style/), [`klara/styles/`](klara/styles/)) |
| **Pod** | инсталира и управлява AppImage приложенията ([Pod/README.md](Pod/README.md)) |
| **Сесия** | вход, изход, заключване и акаунти ([session/README.md](session/README.md)) |

Архитектура и поведение: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Спецификации: [specs/](specs/).

## Стартиране (Windows/Linux за разработка)

```sh
cd sora
flutter pub get
flutter run -d windows     # или: -d linux
```

Dev клавиши: `Ctrl+Super+T` включва и изключва Reduce Transparency,
`Ctrl+Super+D` превключва тъмния режим, `Ctrl+←/→` сменя Workspace,
`Ctrl+↑` (или F3) отваря Overview, `Ctrl+↓` прозорците на приложението,
`Space` Preview, `Esc` затваря. Всички клавиши на Klara Files са в
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

`Alt+Tab` сменя прозорците (в Klara; Windows го взима за себе си).
`Super+←/→/↑/↓` или влачене до ръба на екрана прилепва прозореца.

`Super+S` търси програми, настройки и файлове.
`Super+Shift+V` показва копираните текстове и картинки.

`F4` отваря Apps (всички програми), `Super+Ctrl+Q` заключва, `Super+Shift+Q` е изход.

`Print` снима всички екрани, `Shift+Print` или `Super+Shift+S` избрана част или
прозорец, `Alt+Print` активния прозорец. Снимката е в `Pictures/Screenshots` и в
клипборда.

**Внимание:** Klara Files работи с истинските файлове на потребителя: мести,
преименува и трие. Повечето действия се връщат с `Ctrl+Z`; изпразването на
коша и „Delete Immediately“ не се връщат.
Двете настройки са и в Quick Settings в Pane, както и в Klara Settings → Menu Bar.

## Klara: истински композитор (Linux / WSLg)

Всичко нужно за сглобяване и работа се инсталира с един скрипт. Той разпознава
системата (Ubuntu, Debian, Fedora, openSUSE, FreeBSD) и пуска нейния
`install/install_*.sh`; `--dry-run` само показва какво ще направи. За FreeBSD
има [отделни бележки](#freebsd).

```sh
sh install/install.sh
```

После един скрипт сглобява всичко и го инсталира като сесия (`--deps` пуска и
горния, `--build-only` само сглобява, `--uninstall` маха инсталираното):

```sh
./make.sh
```

`klara/` е wlroots композитор с вграден Flutter engine. Sora е целият екран, а
Wayland клиентите се показват в прозорци с рамката на Sora. За вида на Qt
програмите инсталирайте `qt6-base-dev` (и `qtbase5-dev`) преди `meson setup`.

Същото стъпка по стъпка, за разработка:

```sh
klara/tools/build-sora.sh --debug           # Sora и Flutter engine; без --debug: release
meson setup klara/build klara && ninja -C klara/build
(cd Pod && go build -o bin/ ./cmd/...)      # AppImage и сесията, Go 1.27
klara/tools/run-nested.sh -s klara/build/klara-demo-client
```

Като истинска сесия с екран за вход: [session/README.md](session/README.md).
Зависимостите и подробностите са в
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#klara--композиторът).

### FreeBSD

FreeBSD 14 или 15, само amd64. От конзола, с обикновен потребител:

```sh
./freebsd.sh            # инсталира каквото липсва и пуска Klara
./freebsd.sh --update   # сглобява наново след git pull и пуска
```

`--setup` само подготвя, `--run` само пуска, `--window` пуска в прозорец.

- **Flutter се сглобява от изходен код.** Готов няма нито от Google, нито от
  FreeBSD. `install/flutter-freebsd.sh` ползва неофициалния порт
  [rclenzi/freebsd-flutter](https://github.com/rclenzi/freebsd-flutter), закован
  на един commit. Иска часове, около 20 GB диск и 8 GB памет, само първия път.
- **Пакетите са от `latest`.** `dart` още го няма в `quarterly`; скриптът казва
  как се сменя.
- **Преди вход:** драйверът (`drm-kmod`), `dbus`, `seatd` и групата `video`.
  Скриптът печата командите накрая. Без екран за вход: `klara-session` от конзола.
- **Заключване:** паролата проверява `klara-checkpass` (`session/checkpass.c`),
  малка setuid root програма, защото там само root може. Без нея Klara не
  заключва.
- **Няма:** AppImage, екран за вход на Klara (greetd), изключване и приспиване
  от менюто (logind), Wi-Fi и Bluetooth в Pane, яркост, `klara-report`.

## Проба на истински компютър

Списъкът за проба е в [docs/TESTING.md](docs/TESTING.md). `klara-report`
проверява компютъра и събира логовете в един файл.

## Тестове

GitHub ги пуска при всеки push в `main` и при pull request
([tests.yml](.github/workflows/tests.yml)). На Windows част от тях не минават,
защото искат Linux.

```sh
cd packages/klara_dock && flutter test   # също klara_applets, klara_pane, klara_core, klara_files, klara_wayland, klara_pod, klara_session, klara_skal, klara_vt, sora
flutter analyze sora packages
(cd Pod && go test -race ./...)       # appd, sessiond и D-Bus договорът
meson test -C klara/build              # C тестовете на Klara (в Linux)
```

## Икони

Иконите в `sora/assets/icons` са подмножество от
[Papirus](https://github.com/PapirusDevelopmentTeam/papirus-icon-theme)
(GPL-3.0, вижте `sora/assets/icons/LICENSE-Papirus`).
