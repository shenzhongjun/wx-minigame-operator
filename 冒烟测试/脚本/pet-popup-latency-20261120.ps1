# 一次性诊断：量「点升星 → 升星成功弹窗可读」的真实延迟（2026-11-20 提速标定用）
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File 冒烟测试\脚本\pet-popup-latency-20261120.ps1 -Runs 3
# 说明：每轮消耗 2 只宠物；跑完自动关闭弹窗+重置，恢复现场。结果里的 LATENCY 含一次 OCR 时长（约 400ms）。
param([int]$Pid2 = 0, [int]$Runs = 3)
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$scripts = Join-Path $root 'packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
. (Join-Path $scripts '_wxcommon.ps1')
. (Join-Path $scripts '_wxcore.ps1')

$hwnd = Find-GameWindow -Pid2 $Pid2
if ($hwnd -eq [IntPtr]::Zero) { 'ERR: window not found'; exit 1 }

for ($i = 1; $i -le $Runs; $i++) {
    $c = Invoke-WxClick -Pid2 $Pid2 -Steps '614:636:300;448:636:0'
    if ($c.Err) { "ERR: click $($c.Err)"; exit 9 }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $t = -1
    $raw = ''
    while ($sw.Elapsed.TotalSeconds -lt 8) {
        $o = Invoke-WxOcr -Pid2 $Pid2 -Task 'petstar'
        if ($o.Hit) { $t = [int]$sw.ElapsedMilliseconds; $raw = $o.Raw; break }
        Start-Sleep -Milliseconds 100
    }
    "RUN=$i LATENCY=${t}ms raw=[$raw]"
    # 恢复现场：关弹窗 → 重置 → 确认 → 两次空白
    Invoke-WxClick -Pid2 $Pid2 -Steps '200:580:200;702:172:600;570:586:900;200:580:200;200:580:200' | Out-Null
}
'DONE'
