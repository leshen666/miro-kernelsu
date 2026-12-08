<#
.SYNOPSIS
    重启后一键把 KernelSU 装回来（Redmi K80 Pro / miro）。

.DESCRIPTION
    KSU 的 LKM 不跨重启。每次开机后跑一次本脚本即可恢复 root。
    流程：找设备 -> 推 ksud -> khleak 提权 -> late-load 两次 -> 验证 su。

.PARAMETER Wireless
    走 Wi-Fi。会提示输入手机上「无线调试」显示的 IP:端口。

.PARAMETER Pair
    首次无线配对。会提示输入 IP:端口 和六位配对码。

.PARAMETER Force
    即使 KSU 已在运行也强制重新加载（一般不需要）。

.EXAMPLE
    .\Reload-KernelSU.ps1
    .\Reload-KernelSU.ps1 -Wireless
    .\Reload-KernelSU.ps1 -Pair
#>

[CmdletBinding()]
param(
    [switch]$Wireless,
    [switch]$Pair,
    [switch]$Force
)

# native 程序（adb）会把正常信息写到 stderr，Stop 会把那些当成终止错误。
# 所以用 Continue，所有关键结果都靠显式检查（模块在不在 /proc/modules、su 通不通）。
$ErrorActionPreference = 'Continue'

# ---------------------------------------------------------------- 配置

$KMI            = 'android15-6.6'
$ExpectedKernel = '6.6.118-android15-8-gf72a02f47f4b-abogki551678766-4k'
$DeviceCodename = 'miro'
$RootLog        = '/data/local/tmp/khl-root.log'
$LoadScriptPath = '/data/local/tmp/khl-load.sh'
$RemoteKsud     = '/data/local/tmp/ksud-miro'
$RemoteKhleak   = '/data/local/tmp/khleak'

$Here = Split-Path -Parent $MyInvocation.MyCommand.Path

# ---------------------------------------------------------------- 输出

function Say  ($m) { Write-Host $m }
function Ok   ($m) { Write-Host "  [OK]   $m"   -ForegroundColor Green }
function Warn ($m) { Write-Host "  [警告] $m"   -ForegroundColor Yellow }
function Bad  ($m) { Write-Host "  [失败] $m"   -ForegroundColor Red }
function Step ($m) { Write-Host ""; Write-Host "== $m" -ForegroundColor Cyan }

function Die ($msg, $hint) {
    Write-Host ""
    Write-Host "  [中止] $msg" -ForegroundColor Red
    if ($hint) { Write-Host "         $hint" -ForegroundColor Yellow }
    Write-Host ""
    exit 1
}

# ---------------------------------------------------------------- 找依赖

function Find-Exe {
    param([string]$Name, [string[]]$Candidates)
    foreach ($c in $Candidates) {
        if ($c -and (Test-Path $c)) { return (Resolve-Path $c).Path }
    }
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

$adb = Find-Exe 'adb' @(
    "$Here\adb.exe",
    "$Here\platform-tools\adb.exe",
    'C:\platform-tools\adb.exe'
)
if (-not $adb) {
    Die '找不到 adb' '装 platform-tools 并解压到 C:\platform-tools，或把 adb.exe 放到本脚本同目录'
}

$ksud = Find-Exe 'ksud-miro' @(
    "$Here\ksud-miro",
    "$Here\..\dist\miro-kernelsu\ksud-miro",
    "$Here\dist\miro-kernelsu\ksud-miro"
)
if (-not $ksud) {
    Die '找不到 ksud-miro' '从 GitHub Actions 的 artifacts 下载，把 ksud-miro 放到本脚本同目录'
}

$khleak = Find-Exe 'khleak' @(
    "$Here\khleak",
    "$Here\..\k80\bin\khleak",
    'F:\mj\k80\bin\khleak'
)
if (-not $khleak) {
    Die '找不到 khleak' '把 khleak 放到本脚本同目录'
}

Say "adb    : $adb"
Say "ksud   : $ksud"
Say "khleak : $khleak"

# ---------------------------------------------------------------- 找设备

function Get-AdbSerials {
    $out = & $adb devices 2>&1
    $list = @()
    foreach ($line in $out) {
        # adb devices 的行尾可能还带 product:/model:/transport_id:
        if ($line -match '^(\S+)\s+device(\s|$)') { $list += $Matches[1] }
    }
    return $list
}

function Connect-Wireless {
    param([switch]$Pairing)
    $target = Read-Host '输入手机上「无线调试」显示的 IP:端口（例如 192.168.1.23:37105）'
    if ([string]::IsNullOrWhiteSpace($target)) { Die '没有输入地址' }
    if ($Pairing) {
        $code = Read-Host '输入六位配对码'
        if ([string]::IsNullOrWhiteSpace($code)) { Die '没有输入配对码' }
        Say ''
        Say '配对中...'
        & $adb pair $target $code 2>&1 | ForEach-Object { Say "  $_" }
    } else {
        Say ''
        Say '连接中...'
        & $adb connect $target 2>&1 | ForEach-Object { Say "  $_" }
    }
    Start-Sleep -Seconds 2
}

Step '查找设备'

if ($Pair) { Connect-Wireless -Pairing }
elseif ($Wireless) {
    $existing = Get-AdbSerials
    if (-not $existing) { Connect-Wireless }
}

$serials = Get-AdbSerials
if (-not $serials -or @($serials).Count -eq 0) {
    Say ''
    Say '  没有检测到已授权的设备。任选一种：'
    Say ''
    Say '   1) 数据线：插上手机，弹出「允许 USB 调试」时勾选「一律允许」并确定'
    Say ''
    Say '   2) 无线（Android 11+，只需配对一次）：'
    Say '        手机上：开发者选项 > 无线调试 > 使用配对码配对设备'
    Say '        电脑上：.\Reload-KernelSU.ps1 -Pair'
    Say '      配对之后，每次重启只需：'
    Say '        手机上看「无线调试」页显示的 IP 地址和端口'
    Say '        电脑上：.\Reload-KernelSU.ps1 -Wireless'
    Say ''
    exit 2
}

# 多台设备时挑 miro
$serial = $null
foreach ($s in $serials) {
    $dev = (& $adb -s $s shell getprop ro.product.device 2>&1) -join ''
    if ($dev.Trim() -eq $DeviceCodename) { $serial = $s; break }
}
if (-not $serial) {
    if (@($serials).Count -eq 1) {
        $serial = $serials[0]
        Warn "唯一设备 $serial 的 codename 不是 $DeviceCodename，继续但内核校验可能不通过"
    } else {
        Die "检测到多台设备，没有一台是 $DeviceCodename" 'adb devices 看看，或先 adb disconnect 掉其它设备'
    }
}
Ok "设备 $serial"

# ---------------------------------------------------------------- 内核校验

Step '校验内核'

$kernel = ((& $adb -s $serial shell uname -r 2>&1) -join '').Trim()
Say "  当前内核: $kernel"
Say "  模块针对: $ExpectedKernel"
if ($kernel -ne $ExpectedKernel) {
    Die '内核与模块不匹配，加载会因 vermagic 不符失败' '系统 OTA 后需要重新跑 GitHub Actions（改 kernel_release 输入）构建新 ksud，不能复用旧的'
}
Ok '内核逐字匹配'

# ---------------------------------------------------------------- 推送

Step '推送文件'

$remoteSize = ((& $adb -s $serial shell "stat -c %s $RemoteKsud 2>/dev/null" 2>&1) -join '').Trim()
$localSize  = (Get-Item $ksud).Length
if ($remoteSize -eq "$localSize") {
    Ok "ksud 已是最新（$localSize 字节）"
} else {
    & $adb -s $serial push $ksud $RemoteKsud 2>&1 | Out-Null
    & $adb -s $serial shell "chmod 755 $RemoteKsud" 2>&1 | Out-Null
    Ok "ksud 已推送（$localSize 字节）"
}

$khRemote = ((& $adb -s $serial shell "stat -c %s $RemoteKhleak 2>/dev/null" 2>&1) -join '').Trim()
if ($khRemote -ne "$(Get-Item $khleak).Length") {
    & $adb -s $serial push $khleak $RemoteKhleak 2>&1 | Out-Null
    & $adb -s $serial shell "chmod 755 $RemoteKhleak" 2>&1 | Out-Null
    Ok 'khleak 已推送'
} else {
    Ok 'khleak 已在设备上'
}

# ---------------------------------------------------------------- 是否已就绪

function Test-KsuSu {
    $r = (& $adb -s $serial shell 'su -c id' 2>&1) -join ' '
    return ($r -match 'uid=0' -and $r -match 'u:r:ksu:s0')
}

$moduleLoaded = (((& $adb -s $serial shell 'grep kernelsu /proc/modules 2>/dev/null' 2>&1) -join '') -match 'kernelsu\s+\d+')
$suWorks      = Test-KsuSu

$AlreadyLoaded = ($moduleLoaded -and $suWorks -and (-not $Force))

# ---------------------------------------------------------------- 提权

if (-not $AlreadyLoaded) {
    Step 'khleak 提权'

    & $adb -s $serial shell "rm -f $RootLog; ( $RemoteKhleak root --daemon > $RootLog 2>&1 & ); sleep 1" 2>&1 | Out-Null

    $rootOk = $false
    $parked = $false
    for ($i = 0; $i -lt 18; $i++) {
        Start-Sleep -Seconds 10
        $tail = ((& $adb -s $serial shell "tail -3 $RootLog 2>/dev/null" 2>&1) -join ' ') -replace '\s+', ' '
        Write-Host ("    等待中 {0,2}/18  {1}" -f ($i + 1), $tail)

        if ($tail -match 'rootd 是唯一|提权成功') { $rootOk = $true; break }
        if ($tail -match 'khleak-park|不要 kill 它|窗口已打开') { $parked = $true; break }
    }

    if ($parked) {
        Write-Host ''
        Bad 'khleak 进入 parked 状态（漏洞窗口开了但没抢到页）'
        Write-Host ''
        Write-Host '  必须硬重启手机，然后重新运行本脚本。' -ForegroundColor Yellow
        Write-Host '  不要 Ctrl-C，也不要 kill 那个进程 —— 那会直接内核 panic。' -ForegroundColor Yellow
        Write-Host ''
        exit 3
    }
    if (-not $rootOk) {
        Write-Host ''
        Bad 'khleak 未能提权（约 1/3 概率会这样）'
        Write-Host ''
        Write-Host '  直接重跑本脚本即可。' -ForegroundColor Yellow
        Write-Host '  连续 3 次失败的话：重启手机再试（命中率对系统负载敏感）。' -ForegroundColor Yellow
        Write-Host ''
        exit 4
    }
    Ok 'root 已取得'
}

# ---------------------------------------------------------------- 加载

Step '加载 KernelSU'

if ($AlreadyLoaded) {
    Ok '模块已在运行且 su 可用，跳过加载'
} else {
    $loadScript = @'
#!/system/bin/sh
KMI="$1"
KS="$2"
echo "enforce_before=$(getenforce)"
echo "uid=$(id -u)"
echo "=== load 1 ==="
"$KS" late-load --kmi "$KMI" --allow-shell
echo "load1_rc=$?"
echo "=== load 2 ==="
"$KS" late-load --kmi "$KMI" --allow-shell
echo "load2_rc=$?"
echo "=== done ==="
'@
    $loadScript = $loadScript -replace "`r`n", "`n"
    $tmp = Join-Path $env:TEMP 'khl-load.sh'
    [System.IO.File]::WriteAllText($tmp, $loadScript, (New-Object System.Text.UTF8Encoding($false)))

    & $adb -s $serial push $tmp $LoadScriptPath 2>&1 | Out-Null
    & $adb -s $serial shell "chmod 755 $LoadScriptPath" 2>&1 | Out-Null

    $out = (& $adb -s $serial shell "$RemoteKhleak su -c `"$LoadScriptPath $KMI $RemoteKsud`"" 2>&1) -join "`n"
    foreach ($l in ($out -split "`n")) {
        if ($l.Trim() -and $l -notmatch 'khleak BUILD=') { Say "  $l" }
    }
}

# 加载是异步的：第二次 late-load 返回后模块可能还要几秒才出现在 /proc/modules
Say ''
Say '  等待模块就绪...'
$mods = ''
for ($i = 0; $i -lt 12; $i++) {
    Start-Sleep -Seconds 2
    $mods = ((& $adb -s $serial shell 'grep kernelsu /proc/modules 2>/dev/null' 2>&1) -join '').Trim()
    if ($mods -match 'kernelsu\s+\d+') { break }
}
if ($mods -match 'kernelsu\s+\d+') {
    Ok "模块已加载: $mods"
} else {
    Bad '模块没有出现在 /proc/modules'
    Write-Host ''
    Write-Host '  处理：' -ForegroundColor Yellow
    Write-Host '   - late-load 第一次是无害 no-op，第二次才生效：重跑本脚本' -ForegroundColor Yellow
    Write-Host '   - 若刚提权成功就失联，说明 rootd 提前退出：重跑本脚本' -ForegroundColor Yellow
    Write-Host ''
    exit 5
}

# 内核把 /system/bin/su 重定向到 /data/adb/ksud。那份用户态必须和内核同版本，
# 否则 App 请求 root 会在 ksud<->内核 握手阶段被静默拒绝（无弹窗、直接 ENOENT）。
#
# 但是 ksud install 会重建 /data/adb/ksu，把已授权的 App 白名单清空 ——
# 所以只在版本确实不一致时才跑，不能每次无条件同步。
Step '检查用户态版本'
$adminSize = ((& $adb -s $serial shell "stat -c %s /data/adb/ksud 2>/dev/null" 2>&1) -join '').Trim()
if ($adminSize -eq "$localSize") {
    Ok "用户态已与内核同版本（$localSize 字节），跳过 install"
} else {
    Warn "用户态版本不符（$adminSize vs $localSize），需要 install 同步"
    $instOut = ((& $adb -s $serial shell "su -c '$RemoteKsud install'" 2>&1) -join ' ')
    Ok '用户态已同步；注意：已授权的 App 会被重置，需要在管理器里重新打勾'
}
# ---------------------------------------------------------------- 验证

Step '验证 root'

$suOut = ''
$suOk  = $false
for ($i = 0; $i -lt 8; $i++) {
    $suOut = ((& $adb -s $serial shell 'su -c id' 2>&1) -join ' ').Trim()
    if ($suOut -match 'uid=0') { $suOk = $true; break }
    Start-Sleep -Seconds 2
}

if (-not $suOk) {
    Bad 'su 不可用'
    Write-Host ''
    Write-Host '  处理：' -ForegroundColor Yellow
    Write-Host '   - 重跑本脚本一次' -ForegroundColor Yellow
    Write-Host '   - 仍不行说明 /system/bin/su 没建出来，需要装 KernelSU Manager APK' -ForegroundColor Yellow
    Write-Host ''
    exit 6
}

Say "  $suOut"
if ($suOut -match 'u:r:ksu:s0') {
    Ok 'context 是 u:r:ksu:s0 —— KSU 自己的域，正确'
} else {
    Warn "context 不是 u:r:ksu:s0，实际: $suOut"
}

# ---------------------------------------------------------------- 收尾

Step '收尾'

# khleak 会把 /data/local/tmp 改成 0777 —— 那是持久修改，等于给任何 App
# 留了一个能替换 khleak 的提权入口。clean 会回滚权限并杀掉 rootd。
# 此时 KSU 的 su 已经能用，rootd 不再需要。
$cleanOut = ((& $adb -s $serial shell 'su -c "/data/local/tmp/khleak clean"' 2>&1) -join "`n")
if ($cleanOut -match '环境干净|已完成|完成') {
    Ok 'khleak 残留已清理，/data/local/tmp 权限已回滚'
} else {
    Warn 'khleak clean 没有明确成功，可手动执行： adb shell su -c "/data/local/tmp/khleak clean"'
}
& $adb -s $serial shell "rm -f $LoadScriptPath $RootLog" 2>&1 | Out-Null

Write-Host ''
Write-Host '========================================' -ForegroundColor Green
Write-Host '  KernelSU 已就绪' -ForegroundColor Green
Write-Host '========================================' -ForegroundColor Green
Write-Host ''
Write-Host '  用法示例：'
Write-Host '    adb shell su -c "id"'
Write-Host '    adb shell su'
Write-Host ''
Write-Host '  提醒：LKM 不跨重启，下次开机再跑一次本脚本。'
Write-Host ''
exit 0
