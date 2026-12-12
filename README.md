<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/icon-dark.png">
    <img src="docs/icon-light.png" width="128" alt="Riot Switch icon">
  </picture>
</p>

<h1 align="center">Riot Switch</h1>

A small macOS app for switching between Riot accounts and copying League of Legends in-game
settings from one account to another. Built with SwiftUI and Liquid Glass.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/accounts-dark.png">
    <img src="docs/accounts-light.png" width="400" alt="Account list with two saved accounts">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/copy-settings-dark.png">
    <img src="docs/copy-settings-light.png" width="400" alt="Copying settings from one account to another">
  </picture>
</p>

## Features

- Switch accounts with one click, or with the `1`–`9` keys
- Copy keybinds, HUD, sound and camera settings between accounts, with a backup you can restore
- Shows each account's Riot ID, level and profile icon
- Warns before switching during a match
- Includes `riot-switch`, a command-line version that shares the same profiles

## Requirements

- macOS 26 or later
- Python 3 for copying settings (included with Xcode's command line tools: `xcode-select --install`)
- Xcode 26 or later, only to build it yourself

## Install

Download the zip from the [latest release](https://github.com/mert4x4/riot-switch/releases/latest),
unzip it and move **Riot Switch** to Applications.

The app isn't notarized by Apple, so macOS blocks it the first time. Try to open it once, then go to
**System Settings → Privacy & Security** and choose **Open Anyway**.

### Build from source

```bash
./build.sh --install
```

This builds the app, copies it to `/Applications` and installs the CLI to `~/.local/bin/riot-switch`.
Run `./build.sh` without the flag to only build into `build/`.

## How it works

The Riot Client keeps its "Stay signed in" session in a single file. Each profile is a saved copy of
that file; switching closes Riot, swaps the file and reopens Riot. In-game settings are read and
written through the League client's local API.

All account-changing logic lives in `Resources/riot-switch`. The app calls that script.

## Good to know

- Profiles are stored in `~/.riot-profiles` and contain sign-in tokens. Don't share or sync that folder.
- League's local API is unofficial and may change with any update.
- Runes and item sets are not copied.

## License

[MIT](LICENSE). The profile icons shown in the screenshots belong to Riot Games and are not covered by it.

Riot Switch is not affiliated with or endorsed by Riot Games.
