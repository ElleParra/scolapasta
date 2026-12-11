<p align="center"><img src="AppIcon.png" width="160" alt="Scolapasta icon"></p>

# Scolapasta

**Drains your camera cards. Safely.**

Scolapasta (Italian for *colander*) is a free macOS menu-bar app that backs up your camera cards for you.
Put a card in, type a shoot name, click once: it creates the dated folder, puts video and photos where they
belong, checks every file against the card, and tells you when the card is safe to format.

## Download

Get **Scolapasta.dmg** from the [latest release](../../releases/latest), open it and drag Scolapasta into Applications.

The app is free and isn't signed with a paid Apple developer account, so macOS asks once:
open the app, click **Done**, then go to **System Settings › Privacy & Security** and click **Open Anyway**.
(On macOS 13–14: right-click the app › Open › Open.) The installer includes a picture guide.

Requires macOS 13 Ventura or newer, on Apple Silicon or Intel.

## How it works

1. Put a card in. You get a notification like *"294 files aren't on your drive yet. Don't format."*
2. Click the menu-bar icon › **Back up…**: choose Personal or Client, tick Video and/or Photos, type a shoot name.
3. Scolapasta creates `26_12_10_Napoli` (the date comes from the card) in the right folders:
   - video, plus separate audio such as DJI Mic recordings → your video folder
   - photos → your photo folder
4. Every file is copied, then read back from the drive and compared with the card (SHA-256).
5. The card turns green: **Safe to format**. Click Eject.

### Features

- Separate folders for personal and client work, and for video and photos (photo and client folders are optional)
- Folder layouts, with a live preview: a folder per client (`Client Name / 26_12_11_Promo`), by year,
  by year and month, or your own custom layout using tags like `{client}/{year}/{date}_{shoot}`
- Choose your date style: `YY_MM_DD_ShootName`, `YYYY-MM-DD_ShootName`, …
- Optional camera folder inside each shoot (e.g. `ZV-E1`)
- Add to an existing shoot folder
- Detects Sony and DJI cameras; works with most cards that use a `DCIM` folder
- **Move** mode: deletes files from the card only after each copy has been verified
- Checksum logs (CSV), saved in `~/Library/Logs/Scolapasta` or in each shoot folder
- Opens at login if you want

## Build from source

Needs Apple's command line tools (`xcode-select --install`).

```bash
git clone https://github.com/ElleParra/scolapasta.git
cd scolapasta
./build.sh
```

`build.sh` builds a universal app (Apple Silicon + Intel), installs it in `/Applications`, and creates
`Scolapasta.dmg` on your Desktop.

## Releasing (for the maintainer)

```bash
./release.sh 1.1
```

Builds the app, creates the `.dmg` and publishes a GitHub release with it attached.
Needs the GitHub CLI (`gh`), signed in once with `gh auth login`. Release notes come from `release-notes/<version>.md`.

## Disclaimer

Provided as is, without warranty. Always keep a second backup of footage that matters.

## License

MIT © 2026 Elle Parra · [@elle_parra](https://www.instagram.com/elle_parra/)
