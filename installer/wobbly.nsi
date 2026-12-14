; Wobbly Hours setup (NSIS). Built by the release workflow:
;   makensis -DVER=1.38 -DPAYLOAD=<folder with WobblyLauncher.exe, launcher.json, game\> -DOUT=<setup.exe> installer/wobbly.nsi
;
; Installs for the current user (no admin needed, and the launcher can update the game in place) into
; %LOCALAPPDATA%\Programs\Wobbly Hours, with Start menu + desktop shortcuts, an uninstaller and an
; entry in Settings > Apps. Saves and settings (AppData\Roaming\Godot\...) are left alone on uninstall.

Unicode true
SetCompressor /SOLID lzma
RequestExecutionLevel user
ManifestDPIAware true

!ifndef VER
  !define VER "0.0"
!endif
!ifndef PAYLOAD
  !define PAYLOAD "payload"
!endif
!ifndef OUT
  !define OUT "WobblyHoursSetup.exe"
!endif

!define APP "Wobbly Hours"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\WobblyHours"

!include "MUI2.nsh"
!include "FileFunc.nsh"
!include "LogicLib.nsh"

Name "${APP}"
Caption "${APP} ${VER} Setup"
BrandingText "${APP} ${VER}"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\${APP}"
InstallDirRegKey HKCU "Software\WobblyHours" "InstallDir"
VIProductVersion "${VER}.0.0"
VIAddVersionKey "ProductName" "${APP}"
VIAddVersionKey "FileDescription" "${APP} Setup"
VIAddVersionKey "FileVersion" "${VER}"
VIAddVersionKey "ProductVersion" "${VER}"
VIAddVersionKey "LegalCopyright" "Scouted444"

!define MUI_ICON "wobbly.ico"
!define MUI_UNICON "wobbly.ico"
!define MUI_WELCOMEFINISHPAGE_BITMAP "side.bmp"
!define MUI_UNWELCOMEFINISHPAGE_BITMAP "side.bmp"
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP "header.bmp"
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TITLE "Welcome to ${APP}!"
!define MUI_WELCOMEPAGE_TEXT "This will install ${APP} ${VER} and its launcher.$\r$\n$\r$\nThe launcher keeps the game up to date by itself, so this is the only time you need to run a setup.$\r$\n$\r$\nClick Next to continue."
!define MUI_FINISHPAGE_RUN "$INSTDIR\WobblyLauncher.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Start ${APP}"
!define MUI_FINISHPAGE_TITLE "${APP} is installed"
!define MUI_FINISHPAGE_TEXT "Find it in the Start menu (and on your desktop if you kept that box ticked).$\r$\n$\r$\nThe first time you host a party, Windows may ask about the firewall: click Allow."

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"


Section "${APP} (required)" SecMain
  SectionIn RO
  SetOutPath "$INSTDIR"
  ; a previous install's half-finished update must not survive
  RMDir /r "$INSTDIR\game_new"
  RMDir /r "$INSTDIR\game_old"
  File "${PAYLOAD}\WobblyLauncher.exe"
  File "${PAYLOAD}\launcher.json"
  File "wobbly.ico"
  SetOutPath "$INSTDIR\game"
  File /r "${PAYLOAD}\game\*.*"
  SetOutPath "$INSTDIR"
  WriteUninstaller "$INSTDIR\Uninstall.exe"

  CreateDirectory "$SMPROGRAMS\${APP}"
  CreateShortcut "$SMPROGRAMS\${APP}\${APP}.lnk" "$INSTDIR\WobblyLauncher.exe" "" "$INSTDIR\wobbly.ico" 0
  CreateShortcut "$SMPROGRAMS\${APP}\Uninstall ${APP}.lnk" "$INSTDIR\Uninstall.exe" "" "$INSTDIR\wobbly.ico" 0

  WriteRegStr HKCU "Software\WobblyHours" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayName" "${APP}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayVersion" "${VER}"
  WriteRegStr HKCU "${UNINST_KEY}" "Publisher" "Scouted444"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\wobbly.ico"
  WriteRegStr HKCU "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINST_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoRepair" 1
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0
  WriteRegDWORD HKCU "${UNINST_KEY}" "EstimatedSize" "$0"
SectionEnd

Section "Desktop shortcut" SecDesk
  CreateShortcut "$DESKTOP\${APP}.lnk" "$INSTDIR\WobblyLauncher.exe" "" "$INSTDIR\wobbly.ico" 0
SectionEnd

!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecMain} "The game and the launcher that keeps it up to date."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecDesk} "Put a ${APP} icon on your desktop."
!insertmacro MUI_FUNCTION_DESCRIPTION_END

Section "Uninstall"
  Delete "$DESKTOP\${APP}.lnk"
  RMDir /r "$SMPROGRAMS\${APP}"
  RMDir /r "$INSTDIR\game"
  RMDir /r "$INSTDIR\game_new"
  RMDir /r "$INSTDIR\game_old"
  Delete "$INSTDIR\WobblyLauncher.exe"
  Delete "$INSTDIR\WobblyLauncher.new.exe"
  Delete "$INSTDIR\launcher.json"
  Delete "$INSTDIR\launcher_settings.json"
  Delete "$INSTDIR\self_update.bat"
  Delete "$INSTDIR\wobbly.ico"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "${UNINST_KEY}"
  DeleteRegKey HKCU "Software\WobblyHours"
SectionEnd
