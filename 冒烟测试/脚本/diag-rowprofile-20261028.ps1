# diag-rowprofile-20261028.ps1 - 对比两张主城截图左上按钮区的逐行白像素分布（只读诊断）
Add-Type -AssemblyName System.Drawing
$imgs = @(
  @{ n = "today-design-1138x708"; p = "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\主城核对-2-20261028.png" },
  @{ n = "1027-client-1178x744"; p = "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\诊断-主城行剖面-20261027-2255.png" }
)
foreach ($im in $imgs) {
  $b = New-Object System.Drawing.Bitmap $im.p
  "=== $($im.n) size=$($b.Width)x$($b.Height) ; rows y120-240, x150-260, white>170 ==="
  for ($y = 120; $y -le 240; $y++) {
    $n = 0
    for ($x = 150; $x -le 260; $x++) {
      $c = $b.GetPixel($x, $y)
      if ($c.R -gt 170 -and $c.G -gt 170 -and $c.B -gt 170) { $n++ }
    }
    if ($n -gt 0) { "y={0} cnt={1}" -f $y, $n }
  }
  $b.Dispose()
}
