; ===========================================================================
; installers/windows/lc-chromium.nsi
; ---------------------------------------------------------------------------
; lc-chromium Windows 安装程序（NSIS 3 / Unicode）
;
; 特点：
;   1. 安装前先让用户选择盘符，然后在所选盘符下强制创建 lc-chromium 目录
;      （不再默认安装到 C:\Program Files）
;   2. 支持两种产物：
;        - offline：安装包内嵌完整 payload.zip，可离线安装
;        - online ：运行时优先从 GitHub Releases 下载 payload，
;                   失败时自动切换到图床备用地址
;
; 编译（仅限 GitHub Actions，scripts/make-installers.sh 调用）：
;   makensis -DLC_VARIANT=offline -DPAYLOAD_FILE=... -DAPP_VERSION=... ...
; ===========================================================================

Unicode true
SetCompressor zlib
SetCompress off            ; payload 本身已是压缩包，避免二次压缩浪费时间
SetDatablockOptimize on

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "nsDialogs.nsh"
!include "FileFunc.nsh"

; ---- 构建期注入的宏 -------------------------------------------------------
!ifndef APP_VERSION
!define APP_VERSION "0.0.0"
!endif
!ifndef LC_VARIANT
!define LC_VARIANT "online"
!endif
!ifndef PAYLOAD_FILE
!define PAYLOAD_FILE ""
!endif
!ifndef GITHUB_PAYLOAD_URL
!define GITHUB_PAYLOAD_URL ""
!endif
!ifndef IMGBED_PAYLOAD_URL
!define IMGBED_PAYLOAD_URL ""
!endif

Name "lc-chromium ${APP_VERSION}"
OutFile "lc-chromium-win-x64-${LC_VARIANT}-setup.exe"
InstallDir "$PROGRAMFILES64\lc-chromium"
InstallDirRegKey HKCU "Software\lc-chromium" "InstallLocation"
RequestExecutionLevel user

Var DriveCombo
Var SelectedDrive

; ---- 安装界面 -------------------------------------------------------------
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TEXT "本安装程序将安装 lc-chromium ${APP_VERSION}（${LC_VARIANT} 版）。$\r$\n$\r$\n下一步请选择安装盘符，安装目录固定为该盘符下的 lc-chromium 文件夹。$\r$\n$\r$\n安装程序不会使用系统默认的 Program Files 目录。"

!insertmacro MUI_PAGE_WELCOME
Page custom DrivePageCreate DrivePageLeave
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

; 首选简体中文，同时保留英文
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

; ---- 初始化 ---------------------------------------------------------------
Function .onInit
  ReadRegStr $0 HKCU "Software\lc-chromium" "InstallLocation"
  ${If} $0 != ""
    StrCpy $INSTDIR $0
  ${EndIf}
FunctionEnd

; ---- 盘符选择页面 ---------------------------------------------------------
Function DrivePageCreate
  !insertmacro MUI_HEADER_TEXT "选择安装磁盘" "请选择安装盘符，安装目录固定为 <盘符>:\lc-chromium"
  nsDialogs::Create 1018
  Pop $0
  ${If} $0 == error
    Abort
  ${EndIf}

  ${NSD_CreateLabel} 0 0 100% 24u "请选择安装盘符：安装目录固定为 <盘符>:\lc-chromium，所有文件都安装在该目录。$\r$\n不使用系统默认的 Program Files 目录。"
  Pop $0

  ${NSD_CreateComboBox} 0 32u 100% 14u
  Pop $DriveCombo

  ; 枚举 C: 到 Z: 中可用的盘符
  StrCpy $R0 "CDEFGHIJKLMNOPQRSTUVWXYZ"
  StrCpy $R1 0
  drive_loop:
    StrCpy $R2 $R0 1 $R1
    StrCmp $R2 "" drive_loop_done
    IfFileExists "$R2:\*.*" 0 drive_next
      SendMessage $DriveCombo ${CB_ADDSTRING} 0 "STR:$R2:"
    drive_next:
    IntOp $R1 $R1 + 1
    Goto drive_loop
  drive_loop_done:

  SendMessage $DriveCombo ${CB_SETCURSEL} 0 0

  ${NSD_CreateLabel} 0 56u 100% 20u "卸载时只删除所选盘符下的 lc-chromium 目录，不影响其他程序。"
  Pop $0

  nsDialogs::Show
FunctionEnd

Function DrivePageLeave
  ${NSD_GetText} $DriveCombo $0
  StrCpy $SelectedDrive $0 1
  ${If} $SelectedDrive == ""
    StrCpy $SelectedDrive "C"
  ${EndIf}
FunctionEnd

; ---- 在线版：下载 payload（GitHub 优先，图床兜底） ------------------------
Function DownloadPayload
  FileOpen $R9 "$TEMP\lc-chromium-download.ps1" w
  FileWrite $R9 "$$ErrorActionPreference = 'Stop'$\r$\n"
  FileWrite $R9 "$$urls = @('${GITHUB_PAYLOAD_URL}', '${IMGBED_PAYLOAD_URL}')$\r$\n"
  FileWrite $R9 "$$out = Join-Path $$env:TEMP 'lc-chromium-payload.zip'$\r$\n"
  FileWrite $R9 "foreach ($$u in $$urls) {$\r$\n"
  FileWrite $R9 "  if ([string]::IsNullOrWhiteSpace($$u)) { continue }$\r$\n"
  FileWrite $R9 "  try {$\r$\n"
  FileWrite $R9 "    Write-Host ('Downloading ' + $$u)$\r$\n"
  FileWrite $R9 "    Invoke-WebRequest -Uri $$u -OutFile $$out -UseBasicParsing$\r$\n"
  FileWrite $R9 "    exit 0$\r$\n"
  FileWrite $R9 "  } catch { Write-Host ('Download failed: ' + $$_) }$\r$\n"
  FileWrite $R9 "}$\r$\n"
  FileWrite $R9 "exit 1$\r$\n"
  FileClose $R9

  nsExec::ExecToLog 'powershell -NoProfile -ExecutionPolicy Bypass -File "$TEMP\lc-chromium-download.ps1"'
  Pop $R8
FunctionEnd

; ---- 解压 payload ----------------------------------------------------------
Function ExtractPayload
  FileOpen $R9 "$TEMP\lc-chromium-extract.ps1" w
  FileWrite $R9 "$$ErrorActionPreference = 'Stop'$\r$\n"
  FileWrite $R9 "Expand-Archive -LiteralPath '$TEMP\lc-chromium-payload.zip' -DestinationPath '$INSTDIR' -Force$\r$\n"
  FileClose $R9

  nsExec::ExecToLog 'powershell -NoProfile -ExecutionPolicy Bypass -File "$TEMP\lc-chromium-extract.ps1"'
  Pop $R8
FunctionEnd

; ---- 安装 -----------------------------------------------------------------
Section "Install"
  StrCmp $SelectedDrive "" 0 +2
    StrCpy $SelectedDrive "C"

  StrCpy $INSTDIR "$SelectedDrive:\lc-chromium"
  CreateDirectory "$INSTDIR"
  SetOutPath "$INSTDIR"

!if "${LC_VARIANT}" == "offline"
  ; 离线版：payload 已内嵌在安装包中
  File /oname=payload.zip "${PAYLOAD_FILE}"
  Rename "$INSTDIR\payload.zip" "$TEMP\lc-chromium-payload.zip"
!else
  ; 在线版：安装时下载完整 payload
  Call DownloadPayload
  ${If} $R8 != 0
    MessageBox MB_ICONSTOP "下载安装文件失败，请检查网络后重试。$\r$\n$\r$\n也可以改用离线安装包。"
    Abort
  ${EndIf}
!endif

  Call ExtractPayload
  ${If} $R8 != 0
    MessageBox MB_ICONSTOP "解压安装文件失败：$TEMP\lc-chromium-payload.zip"
    Abort
  ${EndIf}
  Delete "$TEMP\lc-chromium-payload.zip"
  Delete "$TEMP\lc-chromium-download.ps1"
  Delete "$TEMP\lc-chromium-extract.ps1"

  ; 快捷方式
  CreateShortCut "$DESKTOP\lc-chromium.lnk" "$INSTDIR\chrome.exe"
  CreateDirectory "$SMPROGRAMS\lc-chromium"
  CreateShortCut "$SMPROGRAMS\lc-chromium\lc-chromium.lnk" "$INSTDIR\chrome.exe"
  CreateShortCut "$SMPROGRAMS\lc-chromium\卸载 lc-chromium.lnk" "$INSTDIR\Uninstall.exe"

  ; 卸载程序与注册表
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "Software\lc-chromium" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "Software\lc-chromium" "Version" "${APP_VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\lc-chromium" "DisplayName" "lc-chromium ${APP_VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\lc-chromium" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\lc-chromium" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\lc-chromium" "DisplayIcon" "$INSTDIR\chrome.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\lc-chromium" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\lc-chromium" "Publisher" "LegspCpd"
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\lc-chromium" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\lc-chromium" "NoRepair" 1
SectionEnd

; ---- 卸载 -----------------------------------------------------------------
Section "Uninstall"
  Delete "$DESKTOP\lc-chromium.lnk"
  Delete "$SMPROGRAMS\lc-chromium\lc-chromium.lnk"
  Delete "$SMPROGRAMS\lc-chromium\卸载 lc-chromium.lnk"
  RMDir "$SMPROGRAMS\lc-chromium"

  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\lc-chromium"
  DeleteRegKey HKCU "Software\lc-chromium"

  RMDir /r "$INSTDIR"
SectionEnd
