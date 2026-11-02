param($VerifyDir)
Add-Type -AssemblyName System.Drawing
$d = $VerifyDir
foreach($f in '战斗画面样本-20261101-2325.png','towncheck-2026-10-27-175x.png','d26_c2_final_charsel.png','d26_c2_final_stam.png','dump-scr1-bicubic.png','角色3-主城-20261101-1958.png','齿轮后画面-20261101-2358.png'){
  $b = New-Object System.Drawing.Bitmap (Join-Path $d $f)
  Write-Host ($f + '  ' + $b.Width + 'x' + $b.Height)
  $b.Dispose()
}
