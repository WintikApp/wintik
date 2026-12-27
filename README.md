<p align="center"><img src="docs/icon.png" width="128" alt="Vintik, a smiling screw"></p>

<h1 align="center">Wintik</h1>

<p align="center"><b>Windows games on your Mac. Free.</b><br>
A free, open-source alternative to CrossOver for Macs with Apple silicon.</p>

<p align="center">
<a href="https://github.com/WintikApp/wintik/releases/latest/download/Wintik.dmg"><img src="docs/button-download.png" height="44" alt="Download for Mac"></a>
<a href="https://wintik.app/"><img src="docs/button-site.png" height="44" alt="Website: wintik.app"></a>
<a href="https://ko-fi.com/wintik"><img src="docs/button-beer.png" height="44" alt="Buy me a beer"></a>
</p>

<p align="center"><b>English</b> · <a href="README.ru.md">Русский</a></p>

![Wintik's library: Heroes of Might & Magic III with a Play button, and covers of Grand Theft Auto IV, Need for Speed, Counter-Strike and other games below](docs/library.webp)

## Start playing

1. Download the `.dmg`, open it and drag Wintik to Applications.
2. Open Wintik and press **Install Steam**. It downloads everything it needs by itself.
3. Sign in to Steam and download a game. It shows up in Wintik: press **Play**.

You can also drop an installer, an `.exe`, a `.zip` or a whole folder on the window.

**You need** a Mac with an Apple chip (M1 or later) and macOS 15 or later. You don't need Windows.

## What runs

Not every game does. Unless noted, these were started and played by a person on a Mac with an M1 chip and 16 GB of memory:

| Game | How it runs |
| --- | --- |
| Call of Duty: Modern Warfare 3 (2011), campaign | Works. Multiplayer isn't tested |
| Command & Conquer Generals Zero Hour | Works, as a player with an M2 Pro and 16 GB told us. We haven't run it ourselves |
| Command & Conquer Remastered Collection | Great |
| Contraband Police | Great |
| Cossacks 3 | Works, with the speed-up |
| Cossacks: Art of War | Works, as a player with an M2 Pro and 16 GB told us. We haven't run it ourselves |
| Counter-Strike 1.6 | Great |
| Grand Theft Auto IV: The Complete Edition | Runs, but lags on the M1 Mac with 16 GB we tested on. Newer Macs aren't tested. Rockstar's launcher opens first |
| Heroes of Might & Magic III: HD Edition | Great |
| 93, Kuindzhi | Works with sound, on low graphics settings on our M1 Mac. Needs DirectX 12 (see below), otherwise it is too dark |
| Left 4 Dead 2 | Great |
| MECCHA CHAMELEON | Great, online too |
| Need for Speed: Most Wanted (2012) | Great, with the speed-up. Needs an EA account |
| Serious Sam 3: BFE | Great, with the speed-up |
| Spore | Great |
| Age of Empires II: Definitive Edition | Great, with its own speed-up. Play it offline only: online it may put your account at risk. A Mac version is sold on Steam as well |
| Sleeping Dogs (2012) | Doesn't start because of Steam's copy protection |

Often doesn't work: online games with anti-cheat. Not supported yet: Epic Games, GOG Galaxy and Battle.net.
DirectX 12 is experimental and needs a free file from Apple; Settings shows which one. With that file added,
Wintik turns DirectX 12 on by itself for 93, Kuindzhi; other 64-bit games have a switch in their settings.

Your game isn't here? Try it. After you quit, Wintik asks whether it worked, and the answers help others.

## Good to know

- **Speed-up.** Old 32-bit games can be slow on Apple chips. Wintik turns the speed-up on by itself for
  games where it was tested; for others there is a button next to Play.
- **Microphone** is off for games until you turn it on in Settings.
- **Updates** install themselves, never while a game is running.
- **Removing.** "Delete Everything" in Settings erases the app, the games and every file it made. If you just
  drag Wintik to the Trash, it offers to do the same.

## What Wintik sends

No account, no ads, no tracking. Wintik sends something only when you press the button:

- your answer to "Did the game work?": the game, yes or no, the versions of Wintik and macOS, the Mac's model
  and memory;
- a game's log, if you choose to add it to a report. You see it first, with names, folders and accounts removed.

To work, it contacts GitHub (its engine and updates) and Steam (the installer and game covers).

## Something is broken?

Press **Report a Problem** in the app: a short form opens, no account needed. Or open an
[issue](https://github.com/WintikApp/wintik/issues).

## Buy me a beer

Wintik is free and stays free. If it got your old favourite running,
[buy me a beer](https://ko-fi.com/wintik). Coffee counts too.

## Build it yourself

You need a Mac with Apple silicon, macOS 15 or later and Apple's Command Line Tools (`xcode-select --install`).
Xcode isn't required.

```sh
scripts/test.sh      # runs the tests
scripts/package.sh   # makes dist/Wintik-<version>.dmg
```

`Sources/LauncherKit` does the work (engine, bottles, Steam, updates), `Sources/Launcher` is the interface,
`Sources/Cleaner` removes the app's files, `Shim` holds small libraries loaded into Wine.

## Thanks

Wintik stands on [Wine](https://www.winehq.org), [DXMT](https://github.com/3Shain/dxmt),
[DXVK](https://github.com/doitsujin/dxvk), [MoltenVK](https://github.com/KhronosGroup/MoltenVK),
[x87sidecar](https://github.com/athei/x87sidecar) and the engine builds of
[frankea/Whisky](https://github.com/frankea/Whisky). The full list with licences is in
[THIRD-PARTY.md](THIRD-PARTY.md).

## Licence

[GPL-3.0](LICENSE); third-party parts keep their own licences.

Wintik is not affiliated with CodeWeavers, Microsoft, Valve or Apple. CrossOver is a trademark of CodeWeavers,
Windows of Microsoft, Steam of Valve, Mac of Apple. Game covers in the pictures belong to their publishers.
