# ===========================================================================
# scripts/windows-build-stage.ps1
# ---------------------------------------------------------------------------
# 仅限 GitHub Actions 使用！
#
# Windows 全量编译在 4 核 runner 上往往超过单个 Job 的 6 小时上限。
# 这里把编译切成若干「阶段」：每阶段限时编译，结束后把 out\Release 打包成
# build-cache.zip，下一阶段恢复后继续（ninja 依据已有产物增量推进）。
#
# 环境变量：
#   CHROMIUM_ROOT    Chromium 工作区（默认 .cache\chromium）
#   GN_ARGS_FILE     GN 参数文件（args\windows.gn）
#   STAGE_BUDGET     本阶段编译预算（分钟）
# ===========================================================================
param(
    [int]$BudgetMinutes = 0
)

$ErrorActionPreference = 'Stop'
# pwsh 7.4+ 在 $ErrorActionPreference=Stop 下，任何原生命令写 stderr 都会直接
# 终止脚本（ninja/gn 的 stderr 极常见）。这里显式关掉该行为，stderr 由各调用
# 点自行用 cmd /c "... 2>&1" 合并进 stdout。
$PSNativeCommandUseErrorActionPreference = $false

if ($env:GITHUB_ACTIONS -ne 'true') {
    Write-Error 'scripts/windows-build-stage.ps1 只允许在 GitHub Actions 中运行。'
    exit 1
}

if ($BudgetMinutes -le 0) {
    $BudgetMinutes = if ($env:STAGE_BUDGET) { [int]$env:STAGE_BUDGET } else { 180 }
}

$repoRoot = if ($env:GITHUB_WORKSPACE) { $env:GITHUB_WORKSPACE } else { $PWD.Path }
$chromiumRoot = if ($env:CHROMIUM_ROOT) { $env:CHROMIUM_ROOT } else { Join-Path $repoRoot '.cache\chromium' }
$src = Join-Path $chromiumRoot 'src'
$out = Join-Path $src 'out\Release'
$chromeExe = Join-Path $out 'chrome.exe'

if (-not (Test-Path $src)) {
    Write-Error "找不到 Chromium 源码目录：$src"
    exit 1
}

if (Test-Path $chromeExe) {
    Write-Host 'chrome.exe 已存在，本阶段无需编译'
    exit 0
}

$depotTools = if ($env:DEPOT_TOOLS_DIR) { $env:DEPOT_TOOLS_DIR } else { Join-Path $repoRoot '.cache\depot_tools' }
$env:PATH = "$depotTools;$env:PATH"

# 与本仓库 build.sh 相同的工具链设置
$env:DEPOT_TOOLS_WIN_TOOLCHAIN = '0'
$env:GYP_MSVS_VERSION = '2022'
if (-not $env:GYP_MSVS_OVERRIDE_PATH) {
    $vswhere = 'C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path $vswhere) {
        $vs = & $vswhere -latest -version '[17.0,18.0)' -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
        if (-not $vs) {
            $vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
        }
        if ($vs) { $env:GYP_MSVS_OVERRIDE_PATH = $vs.Trim() }
    }
}

Push-Location $src
try {
    # gn 参数变更时（如切换 ninja/siso 后端）需要重新生成清单。
    # 用参数哈希做标记：仅在有变化时 gn gen，避免每段重生成清单。
    $gnArgsFile = Join-Path $repoRoot ($(if ($env:GN_ARGS_FILE) { $env:GN_ARGS_FILE } else { 'args\windows.gn' }))
    $gnArgs = Get-Content $gnArgsFile -Raw
    $argsHash = (Get-FileHash (Resolve-Path $gnArgsFile).ProviderPath).Hash
    $hashFile = 'out/Release/.lc-args-hash'
    if ((Test-Path 'out/Release/build.ninja') -and (Test-Path $hashFile) -and
        ((Get-Content $hashFile -Raw).Trim() -eq $argsHash)) {
        Write-Host '==> gn 参数未变化，复用已有 build.ninja'
    } else {
        Write-Host "==> gn gen（参数来自 $gnArgsFile）"
        & cmd.exe /c "gn gen out/Release --args=`"$gnArgs`"" 2>&1 | Select-Object -Last 5 | Write-Host
        if ($LASTEXITCODE -ne 0) { throw "gn gen 失败：$LASTEXITCODE" }
        Set-Content -Path $hashFile -Value $argsHash -NoNewline -Encoding ascii
    }

    # 后端选择：优先 Chromium 自带的 ninja.exe（siso 时代 gn 仍会生成
    # ninja 兼容清单）；bundled ninja 不可用时退回 autoninja（旧行为）。
    # 候选与版本探测全部走 cmd 文件重定向，绝不让原生命令的 stderr
    # 进入 PowerShell 管道（pwsh 7.4+ 的 Stop 行为会当场杀掉阶段）。
    $backend = 'autoninja'
    $ninjaExe = $null
    $local = Join-Path $src 'third_party\ninja\ninja.exe'
    if (Test-Path $local) { $ninjaExe = $local }
    if (-not $ninjaExe) {
        $cmdNinja = (Get-Command 'ninja.exe' -ErrorAction SilentlyContinue)
        if ($cmdNinja -and (Test-Path $cmdNinja.Source)) { $ninjaExe = $cmdNinja.Source }
    }
    if ($ninjaExe) {
        & cmd.exe /c "`"$ninjaExe`" --version >ninja-ver.log 2>&1"
        $ver = (Get-Content 'ninja-ver.log' -ErrorAction SilentlyContinue | Select-Object -First 1)
        Write-Host "==> ninja --version：$ver"
        if ($ver -match '\d+\.\d+\.\d+') { $backend = 'ninja' }
    }
    Write-Host "==> 构建后端：$backend"

    # 中和 build.ninja 的 regenerate 规则：真实编译启动时 ninja 会先执行它，
    # gn 重生成清单后命令哈希全变、整棵树被判过期（每段全量重编、永不收敛）。
    # 定位方式：先找 "build build.ninja ...: <rule>" 行，再回到 rule 块改 command。
    $manifestPath = 'out/Release/build.ninja'
    if (Test-Path $manifestPath) {
        $mFull = Join-Path (Get-Location).ProviderPath 'out\Release\build.ninja'
        $lines = [System.IO.File]::ReadAllLines($mFull)
        # 收集所有「产出 .ninja 清单」的规则名（每个工具链一条 regen 边）
        $regenRules = @{}
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match '^build\s+([^:]+):\s*(\S+)') {
                if ($Matches[1] -match '\.ninja\b') { $regenRules[$Matches[2]] = $true }
            }
        }
        Write-Host ("==> 发现清单生成规则：{0} 个（{1}）" -f $regenRules.Count, (($regenRules.Keys | Select-Object -First 5) -join ', '))
        $patchedCount = 0
        foreach ($r in @($regenRules.Keys)) {
            $esc = [regex]::Escape($r)
            for ($i = 0; $i -lt $lines.Count; $i++) {
                if ($lines[$i] -match ('^rule\s+' + $esc + '\s*$')) {
                    $patched = $false
                    for ($j = $i + 1; $j -lt $lines.Count; $j++) {
                        if ($lines[$j] -notmatch '^\s') { break }
                        if ($lines[$j] -match '^(\s*)command\s*=') {
                            if (-not $patched -and $patchedCount -eq 0) {
                                Write-Host '==> regenerate 原命令：'
                                Write-Host ('    ' + $lines[$j].Substring(0, [Math]::Min(200, $lines[$j].Length)))
                            }
                            $lines[$j] = $Matches[1] + 'command = cmd.exe /c exit 0'
                            $patched = $true; $patchedCount++
                        }
                    }
                    break
                }
            }
        }
        if ($patchedCount -gt 0) {
            [System.IO.File]::WriteAllLines($mFull, $lines)
            Write-Host "==> 已把 $patchedCount 个 regenerate 规则替换为空操作（防止清单重生成引爆全量重编）"
        } else {
            Write-Host '==> 未找到 regenerate 规则块，跳过'
        }
    }

    # 诊断：查询剩余需要构建的步骤数，用于判断缓存是否真正保留了进度。
    # 与真实编译用同一个二进制，并保留原始输出供排查。
    # （清单稳定性由「源码树时间戳归一化 + 参数哈希复用 gn gen」保证。）
    $dryLog = Join-Path $repoRoot 'ninja-dry.log'
    if ($backend -eq 'ninja') {
        & cmd.exe /c "`"$ninjaExe`" -C out/Release -n chrome >ninja-dry.log 2>&1"
        $dryCode = $LASTEXITCODE
        $dry = @(Get-Content 'ninja-dry.log' -ErrorAction SilentlyContinue | ForEach-Object { "$_" })
    } else {
        $dry = & cmd.exe /c "autoninja -C out/Release -n chrome 2>&1"
        $dry = @($dry | ForEach-Object { "$_" })
        $dryCode = $LASTEXITCODE
    }
    $dry | Set-Content -Path $dryLog -Encoding utf8
    $raw = @($dry | Where-Object { $_ -and ($_.Trim() -ne '') })
    Write-Host "==> dry-run 退出码：$dryCode，原始行数：$($raw.Count)"
    Write-Host '==> dry-run 原始输出（前 5 行）：'
    $raw | Select-Object -First 5 | ForEach-Object { Write-Host "    $_" }
    $remaining = @($raw | Where-Object { $_ -notmatch '(?i)^ninja[.: ]' }).Count
    Write-Host "==> 剩余构建步骤（dry-run）：$remaining"
    if ($remaining -gt 1000) {
        # 全量过期的场景：让构建后端自己说出「为什么脏」，并按原因归类统计
        Write-Host '==> ninja -d explain（脏原因）：'
        if ($backend -eq 'ninja') {
            & cmd.exe /c "`"$ninjaExe`" -C out/Release -n -d explain chrome >ninja-explain.log 2>&1"
            $exp = @(Get-Content 'ninja-explain.log' -ErrorAction SilentlyContinue | ForEach-Object { "$_" })
        } else {
            $exp = & cmd.exe /c "autoninja -C out/Release -n -d explain chrome 2>&1"
            $exp = @($exp | ForEach-Object { "$_" })
        }
        $exp | Select-Object -First 30 | ForEach-Object { Write-Host "    $_" }
        $hist = @{}
        foreach ($line in ($exp | Where-Object { $_ -match 'explain:' } | Select-Object -First 8000)) {
            $r = ($line -replace '^.*explain:\s*', '') `
                -replace '[^\s"]*[\\/][^\s"]*', '<path>' `
                -replace '"[^"]*"', '"..."' `
                -replace '\b[\w.\-]+\.(obj|dll|exe|lib|stamp|pak|h|js|json|dat|py|mojo)\b', '<file>'
            if (-not $hist.ContainsKey($r)) { $hist[$r] = 0 }
            $hist[$r]++
        }
        Write-Host '==> 脏原因分布（前 12 类）：'
        $hist.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 12 |
            ForEach-Object { Write-Host ("{0,8}  {1}" -f $_.Value, $_.Key) }
    }

    $log = Join-Path $repoRoot 'ninja-stage.log'
    Write-Host "==> 编译（预算 ${BudgetMinutes} 分钟）"
    # 限制并行度：16GB 内存的 runner 上 -j4 容易在链接阶段把 agent 挤爆（runner 失联）
    $jobs = if ($env:LC_NINJA_JOBS) { $env:LC_NINJA_JOBS } else { '3' }
    Write-Host "==> ninja 并行度：$jobs"
    if ($backend -eq 'ninja') {
        $proc = Start-Process -FilePath $ninjaExe -ArgumentList "-j $jobs -C out/Release chrome" `
            -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    } else {
        $proc = Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', "autoninja -j $jobs -C out/Release chrome" -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    }
    $timeoutMs = $BudgetMinutes * 60 * 1000
    if (-not $proc.WaitForExit($timeoutMs)) {
        Write-Host '本阶段预算用完，终止并保存进度'
        & taskkill.exe /T /F /PID $proc.Id | Out-Null
        Start-Sleep -Seconds 10
    } else {
        Write-Host "编译进程退出码：$($proc.ExitCode)"
    }

    # 起始边能说明 ninja 从图的哪里开始重建（判断缓存是否真正被采纳）
    Write-Host '==> ninja 本段日志（前 20 行）：'
    Get-Content $log -TotalCount 20 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host $_ }
    Write-Host '==> ninja 本段日志（后 40 行）：'
    Get-Content $log -Tail 40 -ErrorAction SilentlyContinue

    if (Test-Path $chromeExe) {
        Write-Host '编译完成'
        'true' | Out-File -FilePath (Join-Path $repoRoot 'build-finished.txt') -Encoding ascii
        exit 0
    }

    Write-Host '编译未完成，打包构建目录供下一阶段续跑'
    'false' | Out-File -FilePath (Join-Path $repoRoot 'build-finished.txt') -Encoding ascii

    $cache = Join-Path $repoRoot 'build-cache.zip'
    if (Test-Path $cache) { Remove-Item -Force $cache }
    & 7z.exe a -tzip -mx=1 $cache 'out\Release' | Out-Null
    if ($LASTEXITCODE -ge 2) { throw "7z 打包失败：$LASTEXITCODE" }
    # 把本段 ninja 的原始日志一并放进缓存，供离线排查真实输出
    Push-Location $repoRoot
    try {
        foreach ($lf in @('ninja-stage.log', 'ninja-stage.log.err', 'ninja-dry.log', 'ninja-explain.log')) {
            if (Test-Path $lf) { & 7z.exe a -tzip $cache $lf | Out-Null }
        }
    } finally {
        Pop-Location
    }
    $sizeGb = [math]::Round((Get-Item $cache).Length / 1GB, 2)
    Write-Host "构建缓存：$cache（$sizeGb GB）"
    exit 0
} finally {
    Pop-Location
}
