# One-off probe v2 (2026-10-27): measure ACTUAL y-position of card-1 name row on charsel page.
Add-Type -AssemblyName System.Drawing
$pkg = "$env:USERPROFILE\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $pkg '_wxcommon.ps1')

$h = Find-GameWindow -Pid2 0
if ($h -eq [IntPtr]::Zero) { "ERR: window not found"; exit 1 }
[WXCommon]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 500
$g = Get-ClientGeometry $h
$W = [int]$g.W; $H = [int]$g.H; $S = $g.S; $ox = [int]$g.OX; $oy = [int]$g.OY
"client=${W}x${H} origin=${ox},${oy} scale=$([math]::Round($S,4))"

$bmp = New-Object System.Drawing.Bitmap $W, $H
$gr = [System.Drawing.Graphics]::FromImage($bmp)
$gr.CopyFromScreen($ox, $oy, 0, 0, (New-Object System.Drawing.Size($W, $H)))
$gr.Dispose()

# design->client px (client-relative): x = offX + dx*S ; y = 55 + lbTop + (dy-55)*S
$offX = ($W - 1138.0 * $S) / 2.0
$lbTop = ($H - 55.0 - 653.0 * $S) / 2.0
"offX=$([math]::Round($offX,1)) lbTop=$([math]::Round($lbTop,1))"
function D2C([double]$dx, [double]$dy) {
    return ,@([int][math]::Round($offX + $dx * $S), [int][math]::Round(55.0 + $lbTop + ($dy - 55.0) * $S))
}
$p0 = D2C 45 110; $p1 = D2C 205 230
"scan client box=($($p0[0]),$($p0[1]))-($($p1[0]),$($p1[1]))"
$rows = @{}
for ($y = $p0[1]; $y -le $p1[1]; $y++) {
    $cnt = 0
    for ($x = $p0[0]; $x -le $p1[0]; $x++) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -gt 190 -and $c.G -gt 190 -and $c.B -gt 185) { $cnt++ }
    }
    if ($cnt -gt 8) { $rows[$y] = $cnt }
}
$bmp.Dispose()
if ($rows.Count -eq 0) { "NO white text rows found in strip"; exit 0 }
$ys = @($rows.Keys | Sort-Object)
$bands = @(); $start = $ys[0]; $prev = $ys[0]
for ($i = 1; $i -le $ys.Count; $i++) {
    if ($i -eq $ys.Count -or ($ys[$i] - $prev) -gt 3) {
        $bands += ,@($start, $prev); if ($i -lt $ys.Count) { $start = $ys[$i] }
    }
    if ($i -lt $ys.Count) { $prev = $ys[$i] }
}
foreach ($b in $bands) {
    $dA = 55.0 + ($b[0] - 55.0 - $lbTop) / $S
    $dB = 55.0 + ($b[1] - 55.0 - $lbTop) / $S
    "text band client y=$($b[0])-$($b[1]) -> design y=$([math]::Round($dA,1))-$([math]::Round($dB,1))"
}
"DONE"
