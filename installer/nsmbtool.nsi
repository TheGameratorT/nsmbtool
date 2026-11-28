; NSIS installer for nsmbtool.
;
; Driven from build_installer.cmake, which passes every path/version in via /D:
;   VERSION        x.y.z (also used for the exe's version resource)
;   VIVERSION      x.y.z.0 (VIProductVersion needs four fields)
;   STAGE_DIR      a portable `cmake --install` of the build, native path
;   UNINSTALL_LIST an include of Delete/RMDir lines for every staged file
;   LICENSE_FILE   the GPLv3 text shown on the license page
;   ICON           optional .ico for the installer and uninstaller
;   OUTFILE        where to write the Setup exe
;
; nsmbtool drives git for the reference store, but git is not carried here:
; it is a large install of its own with its own installer and updates, and most
; people who build DS ROM hacks already have it. The installer only warns when
; it cannot find one.

Unicode true
SetCompressor /SOLID lzma

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "WinMessages.nsh"
!include "x64.nsh"

!ifndef VERSION
  !define VERSION "0.0.0"
!endif
!ifndef VIVERSION
  !define VIVERSION "0.0.0.0"
!endif

!define REG_KEY "Software\nsmbtool"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\nsmbtool"
!define POWERSHELL "$SYSDIR\WindowsPowerShell\v1.0\powershell.exe"

Name "nsmbtool"
BrandingText "nsmbtool ${VERSION}"
OutFile "${OUTFILE}"
InstallDir "$PROGRAMFILES64\nsmbtool"
InstallDirRegKey HKLM "${REG_KEY}" "InstallDir"
RequestExecutionLevel admin

VIProductVersion "${VIVERSION}"
VIAddVersionKey "ProductName" "nsmbtool"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "CompanyName" "TheGameratorT"
VIAddVersionKey "LegalCopyright" "GNU General Public License v3"
VIAddVersionKey "FileDescription" "nsmbtool Setup"
VIAddVersionKey "FileVersion" "${VERSION}"

!ifdef ICON
  !define MUI_ICON "${ICON}"
  !define MUI_UNICON "${ICON}"
!endif
!define MUI_ABORTWARNING

!insertmacro MUI_PAGE_LICENSE "${LICENSE_FILE}"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

; Adds DIR to the machine PATH, or removes it, through path.ps1. Expects the
; script to have been extracted into $PLUGINSDIR already.
!macro EditPath ACTION DIR
    nsExec::ExecToLog '"${POWERSHELL}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$PLUGINSDIR\path.ps1" -Action ${ACTION} -Dir "${DIR}"'
    Pop $0
    ${If} $0 != 0
        DetailPrint "Could not update PATH for ${DIR} (exit code $0)"
    ${EndIf}
!macroend

Section "nsmbtool" SecMain
    SectionIn RO

    ; A 32-bit installer would otherwise see SysWOW64 as $SYSDIR, and run the
    ; 32-bit PowerShell from there.
    ${DisableX64FSRedirection}

    SetOutPath "$INSTDIR"
    ; The whole portable install: the binary, the schemas, and the docs.
    File /r "${STAGE_DIR}\*"

    InitPluginsDir
    File "/oname=$PLUGINSDIR\path.ps1" "${__FILEDIR__}\path.ps1"
    !insertmacro EditPath Add "$INSTDIR"

    WriteRegStr HKLM "${REG_KEY}" "InstallDir" "$INSTDIR"
    WriteUninstaller "$INSTDIR\Uninstall.exe"

    ; Add/Remove Programs entry.
    WriteRegStr HKLM "${UNINST_KEY}" "DisplayName" "nsmbtool"
    WriteRegStr HKLM "${UNINST_KEY}" "DisplayVersion" "${VERSION}"
    WriteRegStr HKLM "${UNINST_KEY}" "Publisher" "TheGameratorT"
    WriteRegStr HKLM "${UNINST_KEY}" "URLInfoAbout" "https://github.com/TheGameratorT/nsmbtool"
    WriteRegStr HKLM "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\nsmbtool.exe"
    WriteRegStr HKLM "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
    WriteRegStr HKLM "${UNINST_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
    WriteRegStr HKLM "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
    WriteRegDWORD HKLM "${UNINST_KEY}" "NoModify" 1
    WriteRegDWORD HKLM "${UNINST_KEY}" "NoRepair" 1

    ; Every `reference` command needs git. Said here rather than refused in
    ; .onInit, because git may well be installed after nsmbtool.
    SearchPath $0 "git.exe"
    ${If} $0 == ""
        DetailPrint "git was not found on PATH; nsmbtool reference needs it"
        IfSilent +2
        MessageBox MB_ICONINFORMATION|MB_OK "nsmbtool is installed, but git was not found on PATH.$\r$\n$\r$\nThe reference commands need it. Git for Windows is at https://git-scm.com/download/win"
    ${EndIf}

    ; Without this a terminal opened afterwards would not see the new PATH
    ; until the next sign-in.
    SendMessage ${HWND_BROADCAST} ${WM_SETTINGCHANGE} 0 "STR:Environment" /TIMEOUT=5000
SectionEnd

Function .onInit
    ${IfNot} ${RunningX64}
        MessageBox MB_ICONSTOP|MB_OK "This installer is for 64-bit Windows. Use the 32-bit zip release instead."
        Abort
    ${EndIf}
FunctionEnd

Section "Uninstall"
    ${DisableX64FSRedirection}

    InitPluginsDir
    File "/oname=$PLUGINSDIR\path.ps1" "${__FILEDIR__}\path.ps1"
    !insertmacro EditPath Remove "$INSTDIR"

    ; Exactly the files this installer put there, rather than RMDir /r on
    ; $INSTDIR, which would take anything else the user had kept in it along.
    ; The reference store lives in %LOCALAPPDATA%\nsmbtool and is left alone:
    ; it is the user's data, and `nsmbtool reference gc` is how it shrinks.
    !include "${UNINSTALL_LIST}"
    Delete "$INSTDIR\Uninstall.exe"
    RMDir "$INSTDIR"

    DeleteRegKey HKLM "${UNINST_KEY}"
    DeleteRegKey HKLM "${REG_KEY}"

    SendMessage ${HWND_BROADCAST} ${WM_SETTINGCHANGE} 0 "STR:Environment" /TIMEOUT=5000
SectionEnd
