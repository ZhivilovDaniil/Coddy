# 🏝 Coddy

**A developer's workspace island in the MacBook notch.** A black "island" around the screen notch: at rest it blends in, on hover it smoothly expands and shows what you need for a second, without switching windows.

![Swift](https://img.shields.io/badge/Swift_6-F05138?logo=swift&logoColor=white) ![SwiftUI](https://img.shields.io/badge/SwiftUI-0D96F6?logo=swift&logoColor=white) ![AppKit](https://img.shields.io/badge/AppKit-000?logo=apple&logoColor=white) ![macOS](https://img.shields.io/badge/macOS_14+-000?logo=apple&logoColor=white)

## Features

- 🤖 **Claude Code status.** The notch tells you when Claude has finished, is waiting for your input or hit an error, with the project name. One click jumps to the right session in VS Code or Terminal. Multiple sessions are queued; usage limits are shown.
- 🔋 **Battery.** Plug in the charger: ⚡ and the percentage. Low battery: a gentle warning.
- 📊 **System monitor.** CPU, memory, Wi-Fi, disk.
- 📁 **File pocket.** Drop a file into the notch, go where you need it, drag it out.
- 🎵 **Yandex Music.** Now playing and controls, on its own carousel page.

**Lightweight:** 0% CPU at rest, 500 events in a row processed in 0.03 s. No third-party dependencies, public Apple APIs only.

**Next:** a Claude assistant right in the notch, signals to your phone.

## Requirements

- A MacBook with a notch (on Macs without one, the island is drawn at the top center).
- macOS 14 or later.
- Command Line Tools (`xcode-select --install`). Xcode is not required.

## Build and run

```sh
git clone https://github.com/ZhivilovDaniil/Coddy.git
cd Coddy
./scripts/run.sh        # build build/Coddy.app and launch it
```

Install it to run like a regular app (Spotlight → "Coddy"):

```sh
./scripts/install.sh    # build and copy to /Applications
```

Just check that it compiles: `swift build`.
Quit: right-click the notch → Quit, or `pkill -x Coddy`.

There's no Dock icon: Coddy lives in the notch.

## Docs (Russian)

- [AGENTS.md](AGENTS.md): project rules
- [docs/idea.md](docs/idea.md): the idea
- [docs/specs/](docs/specs/): feature specs
- [docs/log.md](docs/log.md): dev log
