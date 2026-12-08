# ===========================================================================
# scripts/fix-windows-sdk.ps1
# ---------------------------------------------------------------------------
# 仅限 GitHub Actions 使用！
#
# 新镜像里的 Visual Studio 18 期望 Windows SDK 10.0.28000.0，但镜像并未安装。
# 这里按微软官方方式安装该 SDK（与 ungoogled-chromium-windows 的做法一致）；
# 若安装失败，再退化为「目录联接」到已安装的 SDK，保证 gn gen 能继续。
# ===========================================================================
$ErrorActionPreference = 'Stop'

if ($env:GITHUB_ACTIONS -ne 'true') {
    Write-Error 'scripts/fix-windows-sdk.ps1 只允许在 GitHub Actions 中运行。'
    exit 1
}

$kits = 'C:\Program Files (x86)\Windows Kits\10'
$required = '10.0.28000.0'
$target = Join-Path $kits "Include\$required"

if (Test-Path $target) {
    Write-Host "Windows SDK $required 已安装"
    exit 0
}

try {
    $installer = "$env:TEMP\winsdksetup.exe"
    Invoke-WebRequest -Uri 'https://download.microsoft.com/download/38ab8f6d-3676-4860-ae84-3361308b9d7f/KIT_BUNDLE_WINDOWSSDK_MEDIACREATION/winsdksetup.exe' -OutFile $installer
    $features = '/features OptionId.DesktopCPPx64 OptionId.DesktopCPPx86 OptionId.DesktopCPPArm64 OptionId.WindowsDesktopDebuggers OptionId.UWPCPP OptionId.SigningTools /q /norestart /ceip off'
    $proc = Start-Process -FilePath $installer -ArgumentList $features -PassThru -Wait
    if ($proc.ExitCode -ne 0) { throw "winsdksetup.exe 退出码 $($proc.ExitCode)" }
    if (Test-Path $target) {
        Write-Host "Windows SDK $required 安装完成"
        exit 0
    }
    throw '安装完成后仍未找到 SDK 目录'
} catch {
    Write-Host "官方 SDK 安装失败：$($_.Exception.Message)，改用目录联接兜底"
}

# ---- 兜底：把缺失版本联接到已安装的最新 SDK -------------------------------
$includeDir = Join-Path $kits 'Include'
$installed = @(Get-ChildItem $includeDir -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^10\.\d+' } | Sort-Object Name)
if ($installed.Count -eq 0) {
    Write-Host '未发现任何已安装 SDK，无法兜底'
    exit 1
}
$latest = $installed[-1].Name
Write-Host "将 $required 联接到已安装的 $latest"

foreach ($sub in @('Include', 'Lib\um', 'Lib\ucrt', 'bin')) {
    $root = Join-Path $kits $sub
    $link = Join-Path $root $required
    $src = Join-Path $root $latest
    if (-not (Test-Path $src)) { continue }
    if (Test-Path $link) { continue }
    New-Item -ItemType Directory -Force -Path $root | Out-Null
    New-Item -ItemType Junction -Path $link -Target $src | Out-Null
    Write-Host "已联接 $link -> $src"
}
