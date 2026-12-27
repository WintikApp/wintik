# Third-party components

Wintik's own code is GPL-3.0. It ships none of the components in this table. On first
start the app downloads the engine archive from its maintainers' release page and
checks it against a pinned SHA-256 (`Sources/LauncherKit/Engine.swift`).

| Component | Where it comes from | Licence |
| --- | --- | --- |
| Engine build (runtime v4.8.11) | https://github.com/frankea/Whisky/releases/tag/v4.8.11 | archive of the components below |
| Wine 11.19 with CrossOver's open-source macOS patches | https://github.com/frankea/winecx-gptk | LGPL-2.1-or-later |
| DXMT 0.80 | https://github.com/3Shain/dxmt | MIT |
| DXVK 1.10.3 for macOS | https://github.com/Gcenx/DXVK-macOS | zlib |
| MoltenVK | https://github.com/KhronosGroup/MoltenVK | Apache-2.0 |
| GStreamer and codecs | https://gstreamer.freedesktop.org | LGPL and others |

The app itself includes these third-party works:

- the Rubik typeface (ExtraBold), copyright 2015 The Rubik Project Authors, SIL Open Font
  License 1.1 (`Fonts/OFL.txt`);
- x87sidecar, https://github.com/athei/x87sidecar, which speeds up old 32-bit games you choose,
  copyright 2025 Lifeisawful, MIT licence (`x87sidecar-LICENSE.txt`; source in `Vendor/x87sidecar`),
  and its fork https://github.com/NerRobDog/x87sidecar for Age of Empires II: Definitive Edition
  (same licence, source in `Vendor/x87sidecar-softfault`);
- a repaired part of DXMT 0.80, copyright 2023 Feifan He, MIT licence, and a changed part of
  Wine 11.19, LGPL-2.1-or-later. Patches, origin and licences are in `engine-fixes` inside the app and
  in `Vendor/engine-fixes`; the complete source of the changed Wine is attached to each release as
  `wintik-wine-11.19-source.tar.xz`.

Steam is downloaded from Valve when you press its button. Its
logos are not part of Wintik: a card shows the icon of the program installed on your Mac. Rosetta and D3DMetal
belong to Apple; D3DMetal is never downloaded or shipped by Wintik, you add it yourself.

Wintik is not affiliated with CodeWeavers, Microsoft, Valve or Apple. CrossOver is a
trademark of CodeWeavers, Windows of Microsoft, Steam of Valve, Mac of Apple.
