# 🏝 Coddy

**Рабочий остров разработчика в вырезе MacBook.** Чёрная «чёлка» вокруг выреза экрана: в покое сливается с ним, при наведении плавно раскрывается и показывает то, что нужно на секунду, без переключения окон.

![Swift](https://img.shields.io/badge/Swift_6-F05138?logo=swift&logoColor=white) ![SwiftUI](https://img.shields.io/badge/SwiftUI-0D96F6?logo=swift&logoColor=white) ![AppKit](https://img.shields.io/badge/AppKit-000?logo=apple&logoColor=white) ![macOS](https://img.shields.io/badge/macOS_14+-000?logo=apple&logoColor=white)

## Что умеет

- 🤖 **Статус Claude Code.** Чёлка сама сообщает, что Claude закончил, ждёт ответа или упал, с именем проекта. Клик открывает нужную сессию в VS Code или Терминале. Несколько сессий идут по очереди, показываются лимиты.
- 🔋 **Батарея.** Подключил зарядку: ⚡ и процент. Мало заряда: мягкое предупреждение.
- 📊 **Мониторинг.** Процессор, память, Wi-Fi, диск.
- 📁 **Карман для файлов.** Перетащил файл в чёлку, перешёл в нужное место, вытащил.
- 🎵 **Яндекс Музыка.** Что играет и управление, отдельной страницей карусели.

**Лёгкий:** в покое 0% CPU, 500 событий подряд обрабатываются за 0,03 с. Без внешних зависимостей, только публичные API Apple.

**Дальше:** Claude-помощник прямо в чёлке, сигналы на телефон.

## Требования

- MacBook с вырезом (на Маке без выреза чёлка рисуется сверху по центру).
- macOS 14 или новее.
- Command Line Tools (`xcode-select --install`). Xcode не нужен.

## Сборка и запуск

```sh
git clone https://github.com/ZhivilovDaniil/Coddy.git
cd Coddy
./scripts/run.sh        # собрать build/Coddy.app и запустить
```

Установить, чтобы запускать как обычное приложение (Spotlight → «Coddy»):

```sh
./scripts/install.sh    # собрать и положить в /Applications
```

Только проверить, что компилируется: `swift build`.
Остановить: правый клик по чёлке → «Выйти», или `pkill -x Coddy`.

Иконки в Dock нет — Coddy живёт в чёлке.

## Документация

- [AGENTS.md](AGENTS.md) — правила работы над проектом
- [docs/idea.md](docs/idea.md) — идея
- [docs/specs/](docs/specs/) — спеки функций
- [docs/log.md](docs/log.md) — журнал
