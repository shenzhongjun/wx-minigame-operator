# 区域放大查看（2026-11-01，标定诊断用，常驻）
# 状态：进行中（标定诊断工具）
# 复用：反复使用
# 用途：从一张截图里裁出指定设计坐标区域并放大 N 倍，用于目视核对"区域到底框到了什么"。
#       与 probe-dump-fields 配合：前者看数值，后者看像素。
# 用法：powershell -ExecutionPolicy Bypass -File crop-zoom-20261101.ps1 -Img <png> -X 196 -Y 143 -W 57 -H 45 -Scale 8
param(
    [Parameter(Mandatory = $true)][string]$Img,
    [Parameter(Mandatory = $true)][int]$X,
    [Parameter(Mandatory = $true)][int]$Y,
    [Parameter(Mandatory = $true)][int]$W,
    [Parameter(Mandatory = $true)][int]$H,
    [int]$Scale = 8,
    [string]$Out = ""
)
if (-not ('System.Drawing.Bitmap' -as [type])) { Add-Type -AssemblyName System.Drawing }
if ($Out -eq "") { $Out = Join-Path $env:TEMP "crop-zoom-$X-$Y.png" }
$src = [System.Drawing.Bitmap]::FromFile($Img)
"原图 = $($src.Width)x$($src.Height)  裁区 = ($X,$Y)-($($X+$W-1),$($Y+$H-1))  ${W}x${H}  放大 ${Scale}x"
if (($X + $W) -gt $src.Width -or ($Y + $H) -gt $src.Height) {
    "ERR: 裁区超出图片范围"; $src.Dispose(); exit 4
}
$rect = New-Object System.Drawing.Rectangle $X, $Y, $W, $H
$crop = $src.Clone($rect, $src.PixelFormat)
$big = New-Object System.Drawing.Bitmap ($W * $Scale), ($H * $Scale)
$g = [System.Drawing.Graphics]::FromImage($big)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
$g.DrawImage($crop, 0, 0, ($W * $Scale), ($H * $Scale))
$g.Dispose(); $big.Save($Out); $big.Dispose(); $crop.Dispose(); $src.Dispose()
"saved=$Out"
