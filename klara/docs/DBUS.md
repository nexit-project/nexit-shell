# D-Bus договорът на Klara

Всичко в Klara говори през D-Bus: чуждите програми през интерфейсите на
freedesktop.org (виж [ARCHITECTURE.md](ARCHITECTURE.md#freedesktoporg-и-d-bus)), а
собствените услуги през двата интерфейса тук. И двата са на **session bus**.

| Име = интерфейс | Обект | Процес |
|---|---|---|
| `org.klara.Apps1` | `/org/klara/Apps1` | `appd` |
| `org.klara.Session1` | `/org/klara/Session1` | `sessiond` |

Несъвместима промяна означава ново име (`Apps2`). Нов ключ в `a{sv}` или нов
метод не чупи нищо; непознат ключ се пропуска.

## org.klara.Apps1

| Метод | Вход | Изход |
|---|---|---|
| `List` | | `aa{sv}` приложения |
| `Install` | `s` файл, `b` замени | `a{sv}` приложение |
| `Launch` | `s` пакет, `a{sv}` настройки | `s` копие, `s` cgroup |
| `Stop` | `s` пакет, `s` копие (празно: всички), `b` веднага | |
| `Uninstall` | `s` пакет, `b` веднага | |
| `WindowOpened` | `x` прозорец, `s` пакет, `s` копие | |
| `WindowClosed` | `x` прозорец | |

Настройки: `args` (`as`), `uri`, `wayland_display`, `limits` (`memory_max_mb`,
`cpu_weight`).

Приложение: `package_id`, `name`, `version`, `file_path`, `icon_path`, `comment`,
`categories`, `mime_types`, `is_running`, `instances` (`aa{sv}`) …

| Сигнал | Аргументи |
|---|---|
| `AppRegistered`, `AppUpdated` | `a{sv}` приложение |
| `AppRemoved` | `s` пакет |
| `AppInvalid` | `s` файл, `s` код, `s` обяснение |
| `Installing` | `s` пакет, `s` име, `x` готово, `x` общо (байтове) |
| `InstallFinished` | `s` пакет, `b` успех |
| `Starting` | `s` пакет |
| `Bound`, `Exited` | `a{sv}` копие |
| `LaunchFailed` | `a{sv}`: `package_id`, `reason`, `detail` … |

## org.klara.Session1

| Метод | Вход | Изход |
|---|---|---|
| `Info` | | `a{sv}`: `account`, `can`, `auth` |
| `Lock` | | |
| `Unlock` | `h` парола | |
| `Power` | `s`: `sleep`, `restart`, `shutdown` | |
| `Authenticate` | `h` парола, `s` въпрос | |
| `CancelAuthentication` | `s` въпрос | |
| `ListAccounts` | | `aa{sv}` акаунти, `b` може ли да се променят |
| `UpdateAccount` | `s` акаунт, `a{sv}` промени | |
| `SetPassword` | `h` стара, `h` нова, `s` акаунт | |
| `CreateAccount` | `h` парола, `s` акаунт, `s` име, `b` администратор | |
| `DeleteAccount` | `s` акаунт, `b` и файловете | |

Сигнали: `LockRequested`, `Unlocked`, `Woke`, `AuthRequested` (`a{sv}`),
`AuthFinished` (`s`), `AccountsChanged`.

`Lock` значи „екранът вече е покрит“. Дали е заключено решава Sora.

## Грешки

`org.klara.Error.<код>` с тяло `s` текст за показване и `a{sv}` подробности.
Кодът е за програмата (`wrong_password`, `throttled` с `retry_after`,
`already_installed`, `denied` …).

## Сигурност

- **Пароли.** Съобщенията в session bus могат да се подслушват от всяка програма
  на човека (`busctl --user monitor`). Затова паролата минава по pipe: в
  съобщението има само дескриптор (`h`). Услугата приема само pipe, до 4 KiB и до
  5 секунди. Дескрипторите са винаги първи: `package:dbus` 0.8.1 не ги подравнява
  след низ и шината затваря връзката.
- **Кой вика.** Услугата пита шината за процеса и чете неговата cgroup. AppImage
  (`app-klara.pod-…`) може да вика само `List`; ако cgroup не се чете, отговорът
  е отказ.
- **Кой отговаря.** Приложение може да вземе името преди услугата. Затова Sora
  проверява и притежателя на името, вика точно тази връзка и приема сигнали само
  от нея.
- Останалите програми на същия потребител са доверени, както във всеки Linux
  десктоп.

## Кой пуска услугите

`klara-session` ги държи пуснати, докато трае сесията. `appd` се пуска и сам, когато
някой го извика (`dbus-1/services`). `sessiond` не: той е за една сесия за вход. Ако
името е заето, вторият процес чака и поема, щом първият свърши.

## Как се добавя услуга

Go: `bus.NewService` с таблица от методи; проверката на викащия, грешките и
introspection идват оттам. Dart: `BusService` от `packages/klara_pod`. Тестовете
вървят с истински `dbus-daemon` (`internal/testbus`, `klara_pod/testing.dart`).
