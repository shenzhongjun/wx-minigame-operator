param($VerifyDir)
Add-Type -AssemblyName System.Drawing
$mp = Join-Path $env:USERPROFILE '.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation'
$assets = Join-Path $mp 'assets'
$gear = New-Object System.Drawing.Bitmap (Join-Path $assets 'btn_gear.png')
Write-Host ("gear template size = " + $gear.Width + "x" + $gear.Height)
$gx0 = 202; $gy0 = 69; $gw = 31; $gh = 31
function mask($b,$ox,$oy,$w,$h){ $m = New-Object bool[] ($w*$h); for($y=0;$y -lt $h;$y++){ for($x=0;$x -lt $w;$x++){ $c=$b.GetPixel($ox+$x,$oy+$y); if($c.R -gt 170 -and $c.G -gt 170 -and $c.B -gt 170){ $m[$y*$w+$x]=$true } } } return $m }
function jac($a,$b){ $inter=0; $uni=0; for($i=0;$i -lt $a.Count;$i++){ if($a[$i] -or $b[$i]){ $uni++ }; if($a[$i] -and $b[$i]){ $inter++ } }; if($uni -eq 0){ return 1.0 }; return 1.0 - ($inter/$uni) }
$tmpl = mask $gear 0 0 $gw $gh
$d = $VerifyDir
$all = @(); $n = 0
Get-ChildItem $d -Filter *.png | ForEach-Object{
  try { $b = New-Object System.Drawing.Bitmap $_.FullName } catch { return }
  if ($b.Width -lt 233 -or $b.Height -lt 100) { $b.Dispose(); return }
  try { $lm = mask $b $gx0 $gy0 $gw $gh; $d2 = jac $tmpl $lm } catch { $b.Dispose(); return }
  $b.Dispose(); $n++
  $all += [PSCustomObject]@{ f = $_.Name; dGear = [math]::Round($d2,3) }
}
Write-Host ("frames scanned (>=233x100): " + $n)
$low = $all | Where-Object { $_.dGear -le 0.65 } | Sort-Object dGear
Write-Host ("frames with dGear<=0.65 (gear-like): " + $low.Count)
$low | Format-Table -AutoSize
