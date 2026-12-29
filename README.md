<p align="center"><img src="ios/Empo/Assets.xcassets/AppIcon.appiconset/icon-1024.png" alt="EmuRPG icon" width="128" /></p>

# EmuRPG

Plays RPG Maker games on iPhone and iPad. Import a game, tap it, play.

| Made with                           | Engine in the app                                                     |
| ----------------------------------- | --------------------------------------------------------------------- |
| RPG Maker 2000, 2003                | [EasyRPG Player](https://easyrpg.org)                                 |
| RPG Maker XP, VX, VX Ace            | [mkxp-z](https://github.com/mateo-m/mkxp-z-apple-mobile)              |
| RPG Maker MV, MZ                    | [the web view of iOS](https://github.com/mateo-m/mvmz-apple-mobile)   |
| Pokémon Essentials, PSDK            | mkxp-z, [LiteRGSS2](https://github.com/mateo-m/psdk-apple-mobile)     |
| WOLF RPG Editor                     | [EasyWolf](https://github.com/Mysterken/EasyWolf) in the web view     |

The app holds no games. Use games that you own or that their authors give away.

## Install

EmuRPG is not on the App Store. You need iOS 17 or later, and a sideloading tool that signs the app with your Apple Account.

1. Download `EmuRPG.ipa` from the [latest release](https://github.com/enonkappa/emurpg/releases/latest).
2. Install it with one of these tools:
   - [Sideloadly](https://sideloadly.io) on Windows or a Mac: connect the device with a cable, drop the `.ipa` on the window, and press Start.
   - [AltStore](https://altstore.io) or [SideStore](https://sidestore.io) on the device: open **My Apps**, tap **+**, and pick the `.ipa`.
3. On the device, open **Settings > General > VPN & Device Management**, tap your Apple Account, and tap **Trust**.
4. On iOS 16 or later, turn on **Settings > Privacy & Security > Developer Mode**, and restart.

With a free Apple Account, the app stops opening after 7 days. Install it again with the same tool and the same account. Do not delete the app first: that deletes your games and saves.

## Play

1. Copy the game to the device, for example with the Files app, AirDrop, or a download in Safari. A `.zip`, `.7z`, or `.rar` file, a self-extracting `.exe`, or a folder works.
2. In EmuRPG, tap **+** and pick it. The app finds the engine that the game needs.
3. Tap the game. You can move and resize the buttons on the screen. Game controllers and keyboards work too.
4. For cheats, tap **More** during a game, then **Show cheats**. RPG Maker 2000, 2003, PSDK, and WOLF games have none.

RPG Maker 2000 and 2003 games need no RTP download. The app has the free replacement from the EasyRPG project. Some XP, VX, and VX Ace games need the RTP: add it in **Settings > RPG Maker files**.

## Limits

- After a game made with XP, VX, VX Ace, or PSDK, close EmuRPG from the app switcher before you start another game. Games made with 2000, 2003, MV, MZ, and WOLF do not have this limit.
- WOLF support is new. EasyWolf cannot open games with the Pro protection of WOLF RPG Editor, reads the whole game into memory at the start, and ignores the fast-forward button. WOLF saves go to the game's `Save` folder.
- A game that calls Windows programs or its own `.dll` files can fail in part or in full.
- Only backups to your own WebDAV server or S3 storage work. The app has no iCloud, Dropbox, or Google Drive.

## Build

The [iOS app workflow](.github/workflows/ios.yml) builds the unsigned `.ipa` on GitHub. On a Mac with Xcode 27.1, run `./setup.sh`, then `scripts/build-ipa.sh`. [`cores/easyrpg`](cores/easyrpg) holds the EasyRPG engine build, and [`ios/Empo/docs/cores.md`](ios/Empo/docs/cores.md) explains how the app opens an engine.

## License

EmuRPG is a modified version of Empo:

> Empo, Copyright (C) 2026 Mateo M., https://github.com/mateo-m/empo-app

Mateo M. does not make, approve, or support EmuRPG. Do not send reports about EmuRPG to the Empo project. Open an [issue here](https://github.com/enonkappa/emurpg/issues).

The changes add the RPG Maker 2000 and 2003 engine, change the name and the icon, and remove the paid and hosted services. Many folders and files keep the name Empo, so that changes from Empo merge without conflicts. The `docs`, `landing`, and `api` folders are the website and the server of Empo, and this app does not use them.

The code is under the [GNU GPL, version 3](LICENSE), with the [additional terms](ADDITIONAL-TERMS.md) of Empo. The licenses of the engines are in the app, under **Settings > Open-source licenses**.

RPG Maker is a trademark of Gotcha Gotcha Games. This project has no connection with them.
