# Fixes for the engine

Wintik downloads its engine ready-made (see `Sources/LauncherKit/Engine.swift`). These files
replace a few of its parts; `Sources/LauncherKit/EngineFixes.swift` puts them in place.

| File | What it cures | Built from |
| --- | --- | --- |
| `x64/d3d11.dll`, `x32/d3d11.dll` | Half-missing pictures and text; games that Steam's overlay made close or stay black; windows drawn with Direct2D on a GDI device context (Rockstar Games Launcher) | https://github.com/3Shain/dxmt tag v0.80 + `patches/dxmt-0.80-wintik.patch`, MIT, `DXMT-LICENSE.txt` |
| `ntdll.dll`, `ntdll.so` | The slow start and menus of Age of Empires II: Definitive Edition | https://github.com/dappermint/winecx commit 9f3f6447844add700bc0dde650e4f398fd5f69ab + the patches of https://github.com/frankea/winecx-gptk for runtime v4.8.11 + `patches/wintik-wine-11.19-fast-exceptions.patch`, LGPL-2.1-or-later, `LGPL-2.1.txt` |

The Wine patch is a port of the work of Marc Ibrahim (https://github.com/NerRobDog/wine-aoe4) and
https://github.com/kyrios/TrebuchetApp, LGPL. The fixed `ntdll` is used for that one game only, and
only if the person turned it on.

The complete Wine source with all of these patches is attached to each Wintik release as
`wintik-wine-11.19-source.tar.xz`.

## Rebuilding

- `d3d11.dll`: DXMT's own Meson build with mingw-w64 (`build-win64.txt`, `build-win32.txt`), target
  `src/d3d11/d3d11.dll`, then `strip`. The Metal shader library inside equals that of the 0.80 release.
- `ntdll.dll`: `configure --enable-archs=i386,x86_64` and `make dlls/ntdll/x86_64-windows/ntdll.dll`.
- `ntdll.so`: on a Mac, `configure --host=x86_64-apple-darwin --enable-archs=none` with
  `CC="clang -arch x86_64"`, `make dlls/ntdll/ntdll.so`, linked with the extra rpath `@loader_path/../../`.
