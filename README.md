# Doppel – Your setup, cloned to every character

Blizzard keeps a lot of settings per character: options, nameplates, the resource bar, damage meter,
Cooldown Manager, chat windows and more. *Doppel* saves them once into a profile and loads them on any
other character, and you tick what to load.

Built for and tested on **WoW: Forever**.

## Quick start

1. On the character with your setup, open `/doppel` and press **Save this character as new**.
2. Log in on another character, select the profile, tick what you want and press **Load selected**.

Saving always stores everything. Loading only applies what you tick, and only what actually differs.
The UI reloads only if a changed setting needs it.

## What it syncs

| Group | Contents |
| --- | --- |
| Layout | Edit Mode layout (switches to the saved one), chat windows (tabs, channels, message types, colours, layout) |
| Combat | Cooldown Manager, damage meter, resource display, nameplates |
| Controls | Keybindings, character macros, action bar contents |
| Game | Per-character game options, such as action bar toggles |
| Addons | Positions of addon windows the game remembers, and the addon on/off list. Off by default |

Addon settings themselves are not synced, only which addons are enabled and where their windows sit.

## Classes

Spells differ between classes, so action bars, the Cooldown Manager layout and spell keybinds are
stored per class inside the profile. To add a class to an existing profile, open the `...` menu and
choose **Save this class only**. Everything else in the profile stays as it is.

## Profiles

Keep one main profile for the layout most characters share. To go further on one character, use
**Duplicate** in the `...` menu and **Update from this character** on the copy.

## Load at login

On the **Characters** tab, link a character to a profile with **Load at login**. When the profile has
changed and something differs, Doppel asks before loading. Doppel never writes to a profile by itself.

## Minimap button and options

Left-click opens the window, right-click hides the icon, drag to move it. There is also a page under
*Options → AddOns*, and `/doppel minimap` brings the icon back.

## Commands

`/doppel` or `/dop`

| Command | What it does |
| --- | --- |
| `/doppel` | Show / hide the window |
| `/doppel save [profile]` | Save this character into a profile (created if new) |
| `/doppel saveclass [profile]` | Save only this class's data into a profile |
| `/doppel apply [profile]` | Load a profile using your ticked groups |
| `/doppel use <profile>` | Link this character to a profile for load at login |
| `/doppel list` | List profiles |
| `/doppel minimap` | Show / hide the minimap button |
| `/doppel debug` | Show what each group captures on this character |

## License

MIT, see `LICENSE`. Copyright (c) 2026 Lanjelin.
