# GymDesk

A native desktop desk for running a gym: RFID check-ins, member records, membership plans, payments and attendance, all in one local SQLite file.

Built with Qt 6 and Qt Quick. On Linux it follows Omarchy's theme (dark or light, accent colour, window rounding) and language live; on Windows it runs natively with the same features.

## Features

- **Check-in** — scan an RFID card to check a member in, scan again to check them out. Live occupancy, today's visits, and a kiosk mode for a front-desk tablet or second screen.
- **Members** — searchable list with status filters (active, expiring, expired, frozen, cancelled), membership details, visit history and payments in one panel. Add, edit, freeze, cancel, re-activate, renew or delete members.
- **Plans** — unlimited or visit-limited memberships with price, duration, colour and description. Archive plans you no longer sell without touching existing members.
- **Payments** — record payments with method and note, optionally applying or renewing a plan in the same step. Monthly totals, a six-month revenue chart, and delete with confirmation.
- **Attendance** — filterable visit log with durations; delete a visit and get its plan visit back. Auto check-out closes forgotten sessions after a configurable number of hours.
- **Overview** — today's check-ins, members in the gym, active memberships, expiring soon, recent activity and latest payments at a glance.
- **Settings** — gym name, currency symbol, expiry warning window, auto check-out, RFID reader mode, serial port with detected ports, demo data, CSV exports and a full data reset.
- **Extras** — CSV exports (members, plans, payments, attendance) to `Downloads/GymDesk/`, a demo dataset for trying things out, keyboard shortcuts, and an accessible help dialog (`F1`).
- **Languages** — English and Danish, following Omarchy's language setting on Linux; English elsewhere.

## Download (Windows)

Grab `GymDesk-Windows.zip` from the [latest release](../../releases/latest), unzip it anywhere, and run `gymdesk.exe`. Everything it needs is bundled. A build is also attached to each CI run as an artifact.

The build is unsigned, so Windows SmartScreen may ask for confirmation the first time you run it (*More info → Run anyway*).

## Build from source

Requires Qt 6 (Core, Gui, Network, Sql, Qml, Quick, QuickControls2, SerialPort, Svg, Test), CMake 3.21+, and a C++17 compiler.

### Linux (Arch / Omarchy)

```sh
sudo pacman -S --needed qt6-base qt6-declarative qt6-svg qt6-serialport cmake ninja
bin/build                                 # configure + build in ./build
bin/test                                  # build + run the test suite offscreen
cmake --install build --prefix ~/.local   # install binary, .desktop entry and icon
```

The installed app appears in your launcher as **GymDesk**. On other Linux distributions install the equivalents (for example `qt6-base-dev qt6-declarative-dev libqt6svg6-dev qt6-serialport-dev` on Debian/Ubuntu).

### Windows

With Qt 6 installed (for example under `C:\Qt\6.8.0\msvc2022_64`), from a Developer Command Prompt:

```bat
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=C:\Qt\6.8.0\msvc2022_64
cmake --build build
ctest --test-dir build --output-on-failure
```

To make a portable folder, copy `build\gymdesk.exe` into an empty folder and run `windeployqt --release --qmldir src gymdesk.exe` there. CI (`.github/workflows/test.yml`) builds and tests both Linux and Windows, and attaches a ready-to-run zip to each release tag.

## Running

```sh
gymdesk                                  # use the default database
gymdesk --db /path/to/gym.sqlite         # use a specific database
gymdesk --page checkin                   # open on a page: overview, checkin, members,
                                         # plans, payments, attendance, settings
```

From the build tree: `./build/gymdesk` (Linux) or `build\gymdesk.exe` (Windows).

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `F1` | Help & shortcuts |
| `Ctrl+1` … `Ctrl+7` | Go to Overview, Check-in, Members, Plans, Payments, Attendance, Settings |
| `Ctrl+N` | New member |
| `Ctrl+F` | Search members |
| `Ctrl+P` | Record a payment |
| `K` (on Check-in) | Toggle kiosk mode |
| `Esc` | Leave kiosk mode / close dialog |
| `Ctrl+W` / `Ctrl+Q` | Close window / quit |

## RFID readers

**USB keyboard-wedge readers** work out of the box: they type the card ID and press Enter. Keep focus out of text fields on the Check-in page; the app captures the burst and handles the card. A simulated scan is available on the Check-in page for trying the flow.

**Serial readers** are configured under Settings → Card reader: choose *Serial reader*, pick the port (Settings lists ports it detects, and you can type one), choose a baud rate, save, and reconnect. Typical ports are `/dev/ttyUSB0` or `/dev/ttyACM0` on Linux (your user usually needs to be in the `dialout` group) and `COM3` or `COM4` on Windows (see *Ports (COM & LPT)* in Device Manager).

Cards are assigned to members in the member dialog (Card ID field, or the Scan button to capture the next card).

## Data, exports and reset

- Everything is stored locally in SQLite. The default database lives in the platform's app data directory (`~/.local/share/GymDesk/gymdesk/gymdesk.sqlite` on Linux, `%APPDATA%\GymDesk\gymdesk\gymdesk.sqlite` on Windows); `--db` overrides it.
- CSV exports (members, plans, payments, attendance) are written to `~/Downloads/GymDesk/` (`%USERPROFILE%\Downloads\GymDesk` on Windows).
- Settings → Data → *Load demo data* replaces everything with a sample gym; *Erase all data* wipes members, payments and visits and restores default plans and settings. Both are confirmed first and cannot be undone.

## Translations

The UI ships in English and Danish, following Omarchy's language setting (`~/.config/omarchy/language`, e.g. `en` or `da`) and updating live when it changes. Catalogs live in `src/i18n/en.json` and `src/i18n/da.json`; the tests verify that every `qsTr()` / `tr()` string has an entry and that both catalogs share the same keys and placeholders.

## License

MIT — see [LICENSE](LICENSE).
