; A real NSIS installer around the probe, silent so that tests need no clicks.
; Build: makensis setup.nsi   (expects d3d11probe64.exe next to it)
Unicode true
Name "Probe Game"
OutFile "ProbeGameSetup.exe"
SilentInstall silent
RequestExecutionLevel admin
InstallDir "$PROGRAMFILES64\Probe Game"
Section
  SetOutPath "$INSTDIR"
  File /oname=ProbeGame.exe d3d11probe64.exe
  WriteUninstaller "$INSTDIR\uninstall.exe"
  CreateShortcut "$DESKTOP\Probe Game.lnk" "$INSTDIR\ProbeGame.exe"
SectionEnd
Section Uninstall
  RMDir /r "$INSTDIR"
SectionEnd
