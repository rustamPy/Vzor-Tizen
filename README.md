<p align="center">
  <img src="brand/kinolet-icon.png" width="112" alt="Kinolet">
</p>

<h1 align="center">Kinolet (Кинолёт)</h1>

<p align="center">
  Фильмы, сериалы, мультфильмы и аниме на телевизорах Samsung и Android TV.<br>
  Бесплатно, без рекламы, с открытым кодом. Управляется обычным пультом.
</p>

<p align="center">
  <img src="docs/tv-home.jpg" width="49%" alt="Главная">
  <img src="docs/tv-shelf.jpg" width="49%" alt="Полки с фильмами">
</p>
<p align="center">
  <img src="docs/tv-title.jpg" width="49%" alt="Страница сериала">
  <img src="docs/tv-menu.jpg" width="49%" alt="Меню">
</p>

# Установка

Нужны компьютер в той же сети и один из телевизоров:

- **Samsung** 2021 года или новее (Tizen 6.0+) и бесплатная учётная запись Samsung.
- **Android TV** или приставка с Android 7 или новее: Xiaomi, TCL, Sony и другие. Подходят и старые, слабые модели, учётная запись не нужна.

# Mac

Открой «Терминал», вставь команду и нажми Enter:

```sh
curl -fsSL https://raw.githubusercontent.com/rustamPy/KinoLet-TV/main/install.sh | sh
```

Перетащи **Kinolet Installer** в папку Applications и запусти его оттуда.

# Windows

Открой PowerShell, вставь команду и нажми Enter:

```powershell
irm https://raw.githubusercontent.com/rustamPy/KinoLet-TV/main/install.ps1 | iex
```

Установщик скачается и откроется сам.

# Дальше в установщике

1. Он сам найдёт телевизор, поймёт, Samsung это или Android TV, и покажет, что на нём включить.
2. Нажми «Установить Kinolet». На Samsung войди в учётную запись на открывшейся странице, на Android TV разреши отладку на экране телевизора. Остальное программа сделает сама.

Без команды: [Mac с чипом Apple](https://github.com/rustamPy/KinoLet-TV/releases/latest/download/Kinolet-mac-apple.dmg) · [Mac с Intel](https://github.com/rustamPy/KinoLet-TV/releases/latest/download/Kinolet-mac-intel.dmg) · [Windows 10 и 11](https://github.com/rustamPy/KinoLet-TV/releases/latest/download/Kinolet-windows.exe)

Чтобы обновить приложение, открой установщик ещё раз.

**Смотреть на самом Mac, без телевизора:** скачай [Kinolet для Mac](https://github.com/rustamPy/KinoLet-TV/releases/latest/download/Kinolet-for-mac.dmg) (macOS 12 и новее, Apple и Intel), перетащи **Kinolet** в папку Applications и открой. Новую версию ставь так же, поверх старой: списки и история останутся.

**Компьютер не открывает установщик или Kinolet?** У них нет платной подписи Apple и Microsoft.
- Mac: Системные настройки → «Конфиденциальность и безопасность» → «Всё равно открыть». Доступ к локальной сети разреши.
- Windows: «Подробнее» → «Выполнить в любом случае».

**Зачем вход в Samsung?** Телевизор принимает только приложения с сертификатом, который Samsung выдаёт для него. Пароль установщик не видит, сертификат остаётся на твоём компьютере.

## Что умеет

- «Что посмотреть»: выбери жанры, годы и рейтинг IMDb, две руки перемешают карты, а нейросеть по твоему вкусу выберет пять фильмов, которых ты ещё не видел.
- Два каталога: Kinogo и HDRezka, переключаются в настройках.
- Выбор озвучки, качества и субтитров, следующая серия включается сама.
- Списки, оценки и история, вход с телефона по QR-коду, совместный просмотр.
- Фильмы HDRezka, где все озвучки по подписке Premium, отмечены звёздочкой, их можно скрыть.

## Технические детали

- **Приложение:** Flutter и [flutter-tizen](https://github.com/flutter-tizen/flutter-tizen), код в `app/`. На Samsung видео играет плеер самого телевизора, на Android TV libmpv.
- **Установщик:** C# и Avalonia, код в `installer/`, движок для Samsung [Apps2Samsung](https://github.com/Apps2Samsung/Apps2Samsung).
- **Синхронизация:** [Supabase](supabase/README.md), хранит только списки и прогресс.

Посмотреть на Mac и собрать для телевизора:

```sh
cd app
flutter run -d macos
flutter-tizen build tpk --device-profile tv --release
```

Как прислать изменения: [CONTRIBUTING.md](CONTRIBUTING.md).

## Важно

Это неофициальный клиент, он не связан с Samsung, Kinogo и HDRezka. Своих видео и серверов с видео у него нет: всё загружается с сайтов прямо на телевизор, за содержимое отвечают их владельцы.

Лицензия [GPL-3.0](LICENSE). Установщик использует код Apps2Samsung, © Patrick Stel и участники, GPL-3.0. Шрифт [Sofia Sans](app/assets/fonts/SofiaSans-OFL.txt), OFL.


# ENGLISH

<p align="center">
  <img src="brand/kinolet-icon.png" width="112" alt="Kinolet">
</p>

<h1 align="center">Kinolet (Кинолёт)</h1>

<p align="center">
  Movies, TV shows, cartoons, and anime on Samsung Smart TVs and Android TV.<br>
  Free, ad-free, and open-source. Controlled with your regular TV remote.
</p>

<p align="center">
  <img src="docs/tv-home.jpg" width="49%" alt="Home screen">
  <img src="docs/tv-shelf.jpg" width="49%" alt="Movie collections">
</p>
<p align="center">
  <img src="docs/tv-title.jpg" width="49%" alt="TV show details">
  <img src="docs/tv-menu.jpg" width="49%" alt="Menu">
</p>

# Installation

You need a computer on the same network and one of these TVs:

- **Samsung** from 2021 or later (Tizen 6.0+), and a free Samsung account.
- **Android TV** or a box with Android 7 or later: Xiaomi, TCL, Sony and others. Old, weak models are fine, and no account is needed.

# Mac

Open Terminal, paste the following command, and press Enter:

```sh
curl -fsSL https://raw.githubusercontent.com/rustamPy/KinoLet-TV/main/install.sh | sh
```

Drag **Kinolet Installer** into the Applications folder and launch it from there.

# Windows

Open PowerShell, paste the following command, and press Enter:

```powershell
irm https://raw.githubusercontent.com/rustamPy/KinoLet-TV/main/install.ps1 | iex
```

The installer will download and launch automatically.

# Using the installer

1. The installer finds your TV, tells Samsung from Android TV by itself, and shows what to switch on.
2. Click "Install Kinolet". For Samsung, sign in to your account on the page that opens; for Android TV, allow debugging on the TV's screen. The installer will take care of the rest.

Direct downloads: [Mac with Apple Silicon](https://github.com/rustamPy/KinoLet-TV/releases/latest/download/Kinolet-mac-apple.dmg) · [Intel Mac](https://github.com/rustamPy/KinoLet-TV/releases/latest/download/Kinolet-mac-intel.dmg) · [Windows 10 and 11](https://github.com/rustamPy/KinoLet-TV/releases/latest/download/Kinolet-windows.exe)

To update the application, simply launch the installer again.

**To watch on the Mac itself, without a TV:** download [Kinolet for Mac](https://github.com/rustamPy/KinoLet-TV/releases/latest/download/Kinolet-for-mac.dmg) (macOS 12 or later, Apple Silicon and Intel), drag **Kinolet** into the Applications folder and open it. Install a new version the same way, over the old one: your lists and history stay.

**Can't open the installer or Kinolet on your computer?** They do not have paid Apple or Microsoft code-signing certificates.

- Mac: System Settings → Privacy & Security → Open Anyway. Allow local network access when prompted.
- Windows: More Info → Run Anyway.

**Why do I need to sign in to Samsung?** Samsung TVs only accept applications signed with a certificate issued by Samsung for the specific device. The installer never sees your password, and the certificate remains on your computer.

## Features

- "What to watch tonight": choose a genre, year and rating, and get three titles you have not seen yet.
- Two content catalogs: Kinogo and HDRezka. Switch between them in Settings.
- Select audio tracks, video quality, and subtitles. Automatically play the next episode.
- Watchlists, ratings, viewing history, QR-code sign-in from your phone, and watch parties.
- HDRezka titles whose audio tracks are exclusively available through a Premium subscription are marked with a star and can be hidden.

## Technical Details

- **Application:** Flutter and [flutter-tizen](https://github.com/flutter-tizen/flutter-tizen). Source code is located in `app/`. Video is played by the TV's native player on Samsung and by libmpv on Android TV.
- **Installer:** C# and Avalonia, powered by [Apps2Samsung](https://github.com/Apps2Samsung/Apps2Samsung). Source code is located in `installer/`.
- **Synchronization:** [Supabase](supabase/README.md), which stores only watchlists and viewing progress.

Run the application on Mac and build it for Samsung TVs:

```sh
cd app
flutter run -d macos
flutter-tizen build tpk --device-profile tv --release
```

To contribute, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Disclaimer

This is an unofficial client and is not affiliated with Samsung, Kinogo, or HDRezka. It does not host any video content or operate video servers. All content is loaded directly from third-party websites onto the TV. The respective website owners are responsible for their content.

Kinolet is a fork of (форк проекта) [Vzor](https://github.com/nanomolydev/Vzor). Licensed under [GPL-3.0](LICENSE).

The installer uses code from Apps2Samsung, © Patrick Stel and contributors, licensed under GPL-3.0.

The [Sofia Sans](app/assets/fonts/SofiaSans-OFL.txt) font is licensed under the SIL Open Font License (OFL).