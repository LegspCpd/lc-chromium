# ===========================================================================
# scripts/package-windows.ps1
# ---------------------------------------------------------------------------
# 仅限 GitHub Actions 使用！
# 把 Windows 构建产物整理成 payload.zip（供在线/离线安装包使用）。
# ===========================================================================
$ErrorActionPreference = 'Stop'

if ($env:GITHUB_ACTIONS -ne 'true') {
    Write-Error 'scripts/package-windows.ps1 只允许在 GitHub Actions 中运行。'
    exit 1
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$chromiumRoot = if ($env:CHROMIUM_ROOT) { $env:CHROMIUM_ROOT } else { Join-Path $repoRoot '.cache\chromium' }
$out = Join-Path $chromiumRoot 'src\out\Release'
$distDir = if ($env:DIST_DIR) { $env:DIST_DIR } else { Join-Path $repoRoot 'dist' }
$payloadName = 'lc-chromium-win-x64-payload.zip'

if (-not (Test-Path (Join-Path $out 'chrome.exe'))) {
    Write-Error "找不到构建产物：$out\chrome.exe"
    exit 1
}

$stage = Join-Path $distDir 'stage-win'
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
New-Item -ItemType Directory -Force -Path $stage | Out-Null

Write-Host '==> 拷贝 Windows 运行文件'
# robocopy 退出码 < 8 都算成功
robocopy $out $stage /E /NFL /NDL /NJH /NJS /NP `
    /XD obj gen ``
    /XF *.pdb *.lib *.exp *.ilk *.o *.ninja *.ninja_deps *.ninja_log args.gn build.ninja | Out-Null
if ($LASTEXITCODE -ge 8) { Write-Error "robocopy 失败：$LASTEXITCODE"; exit 1 }

New-Item -ItemType Directory -Force -Path $distDir | Out-Null
$payload = Join-Path $distDir $payloadName
if (Test-Path $payload) { Remove-Item -Force $payload }

# 优先使用 7z（速度远快于 Compress-Archive）
$sevenZip = Get-Command 7z -ErrorAction SilentlyContinue
if ($sevenZip) {
    Write-Host '==> 使用 7z 打包'
    & 7z a -tzip -mx=1 $payload (Join-Path $stage '*') | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Error '7z 打包失败'; exit 1 }
} else {
    Write-Host '==> 使用 Compress-Archive 打包（较慢）'
    Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $payload -CompressionLevel Fastest
}

Remove-Item -Recurse -Force $stage
$size = [math]::Round((Get-Item $payload).Length / 1MB, 1)
Write-Host "==> 生成 $payload（$size MB）"
