# ===========================================================================
# scripts/fix-windows-sdk.ps1
# ---------------------------------------------------------------------------
# 仅限 GitHub Actions 使用！
#
# 新镜像里的 Visual Studio 18 期望 Windows SDK 10.0.28000.0，但镜像只装了
# 较低版本的 SDK，导致 Chromium 的 setup_toolchain.py 报：
#   Path "...\Windows Kits\10\include\10.0.28000.0\um" ... does not exist
#
# 这里用目录联接（junction）把缺失版本映射到实际已安装的最新 SDK，
# 让 VS 的工具链脚本能正常找到头文件、库和工具。
# ===========================================================================
$ErrorActionPreference = 'Stop'

if ($env:GITHUB_ACTIONS -ne 'true') {
    Write-Error 'scripts/fix-windows-sdk.ps1 只允许在 GitHub Actions 中运行。'
    exit 1
}

$kits = 'C:\Program Files (x86)\Windows Kits\10'
if (-not (Test-Path $kits)) {
    Write-Host '未找到 Windows Kits，跳过'
    exit 0
}

$requiredVersions = @('10.0.28000.0')

$includeDir = Join-Path $kits 'Include'
$installed = @(Get-ChildItem $includeDir -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^10\.\d+' } |
    Sort-Object Name)
if ($installed.Count -eq 0) {
    Write-Host '未发现任何已安装的 SDK include，跳过'
    exit 0
}
$latest = $installed[-1].Name
Write-Host "已安装 SDK：$($installed.Name -join ', ')；将使用 $latest"

$pairs = @(
    @{ Root = 'Include'; Sub = '' },
    @{ Root = 'Lib';     Sub = 'um' },
    @{ Root = 'Lib';     Sub = 'ucrt' },
    @{ Root = 'bin';     Sub = '' }
)

foreach ($ver in $requiredVersions) {
    if ($ver -eq $latest) { continue }
    foreach ($p in $pairs) {
        $base = Join-Path $kits $p.Root
        $target = if ($p.Sub) { Join-Path (Join-Path $base $ver) $p.Sub } else { Join-Path $base $ver }
        $source = if ($p.Sub) { Join-Path (Join-Path $base $latest) $p.Sub } else { Join-Path $base $latest }

        if (-not (Test-Path $source)) { continue }
        if (Test-Path $target) { continue }

        New-Item -ItemType Directory -Force -Path (Split-Path $target -Parent) | Out-Null
        try {
            New-Item -ItemType Junction -Path $target -Target $source | Out-Null
            Write-Host "已创建联接：$target -> $source"
        } catch {
            Write-Host "创建联接失败（可忽略）：$target -> $source : $($_.Exception.Message)"
        }
    }
}

Write-Host 'Windows SDK 检查完成'
