# 自动战斗按钮·白色像素包围盒扫描（2026-11-01，标定诊断用，常驻）
# 状态：进行中（标定诊断工具）
# 复用：反复使用
# 用途：在指定窗口内找"白色像素（R,G,B 均 >170）"的包围盒与逐行分布，
#       用来给 WX_BTN_X0/Y0/X1/Y1 重新标定——不靠目测，靠数像素。
# 用法：powershell -ExecutionPolicy Bypass -File btn-bbox-20261101.ps1 -Img <png> [-ScanX0 170 -ScanY0 118 -ScanX1 300 -ScanY1 210]
param(
    [Parameter(Mandatory = $true)][string]$Img,
    [int]$ScanX0 = 170, [int]$ScanY0 = 118,
    [int]$ScanX1 = 300, [int]$ScanY1 = 210,
    [int]$Thresh = 170
)
if (-not ('System.Drawing.Bitmap' -as [type])) { Add-Type -AssemblyName System.Drawing }
$bmp = [System.Drawing.Bitmap]::FromFile($Img)
"图 = $($bmp.Width)x$($bmp.Height)"
"扫描范围 = ($ScanX0,$ScanY0)-($ScanX1,$ScanY1)"

$xmin = 99999; $ymin = 99999; $xmax = -1; $ymax = -1; $total = 0
$rows = @{}
for ($y = $ScanY0; $y -le $ScanY1; $y++) {
    $cnt = 0
    for ($x = $ScanX0; $x -le $ScanX1; $x++) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -gt $Thresh -and $c.G -gt $Thresh -and $c.B -gt $Thresh) {
            $cnt++; $total++
            if ($x -lt $xmin) { $xmin = $x }
            if ($x -gt $xmax) { $xmax = $x }
            if ($y -lt $ymin) { $ymin = $y }
            if ($y -gt $ymax) { $ymax = $y }
        }
    }
    if ($cnt -gt 0) { $rows[$y] = $cnt }
}
$bmp.Dispose()
"白像素总数 = $total"
if ($total -eq 0) { "ERR: 该范围无白像素"; exit 4 }
"包围盒 = ($xmin,$ymin)-($xmax,$ymax)  宽 $($xmax-$xmin+1) 高 $($ymax-$ymin+1)"
"--- 逐行分布（有白像素的行）---"
$prev = -2
foreach ($y in ($rows.Keys | Sort-Object)) {
    if ($prev -ge 0 -and $y - $prev -gt 1) { "   ... (空 $($y - $prev - 1) 行) ..." }
    "   y=$y  n=$($rows[$y])"
    $prev = $y
}
