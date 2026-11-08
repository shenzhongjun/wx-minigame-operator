# calib-settle3col-v2-2026-10-28.ps1 - 普通图三栏结算按钮带密扫（B 模式只读）
# 行剖面：y200-460，x849-971 每 2px 采样暗红计数；热区 count>=8 合并（gap<=10），块高>=18 报告
. "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts\_wxcommon.ps1"

$hwnd = Find-GameWindow -Pid2 0
if ($hwnd -eq [IntPtr]::Zero) { "ERR: window not found"; exit 1 }
if (-not (Confirm-WxForeground $hwnd)) { "ERR: not foreground after pull"; exit 7 }
$geo = Get-ClientGeometry $hwnd
if (-not (Test-WxMinClientW $geo.W)) { "ERR: too small $($geo.W)x$($geo.H)"; exit 7 }
Write-Host "client=$($geo.W)x$($geo.H) scale=$([math]::Round($geo.S,4))"

$bmp = Get-DesignBitmap $geo
$y0 = 200; $scanH = 260
$cnt = New-Object int[] $scanH
for ($i = 0; $i -lt $scanH; $i++) {
    $n = 0
    for ($x = 849; $x -le 971; $x += 2) {
        $c = $bmp.GetPixel($x, $y0 + $i)
        if ($c.R -gt 100 -and ($c.R - $c.B) -gt 50 -and $c.G -gt 22 -and $c.G -lt 78) { $n++ }
    }
    $cnt[$i] = $n
}
$bmp.Dispose()
$i = 0; $band = 0
while ($i -lt $scanH) {
    if ($cnt[$i] -lt 8) { $i++; continue }
    $s = $i; $e = $i; $gap = 0; $max = 0
    $j = $i
    while ($j -lt $scanH) {
        if ($cnt[$j] -ge 8) { $e = $j; if ($cnt[$j] -gt $max) { $max = $cnt[$j] }; $gap = 0 }
        else { $gap++; if ($gap -gt 10) { break } }
        $j++
    }
    $h = $e - $s + 1
    if ($h -ge 18) {
        $band++
        $mid = $y0 + [int](($s + $e) / 2)
        Write-Host "band#$band y=$($y0+$s)-$($y0+$e) h=$h center=$mid maxcnt=$max"
    }
    $i = $e + 1
}
Write-Host "SCAN_DONE bands=$band"
