# Riot Switch

A small macOS app for switching between Riot accounts and copying League of Legends in-game
settings from one account to another. Built with SwiftUI and Liquid Glass.

## Features

- Switch accounts with one click, or with the `1`–`9` keys
- Copy keybinds, HUD, sound and camera settings between accounts, with a backup you can restore
- Shows each account's Riot ID, level and profile icon
- Warns before switching during a match
- Includes `riot-switch`, a command-line version that shares the same profiles

## Requirements

- macOS 26 or later
- Xcode 26 or later to build
- Python 3 (included with Xcode's command line tools)

## Install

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

Riot Switch is not affiliated with or endorsed by Riot Games.
