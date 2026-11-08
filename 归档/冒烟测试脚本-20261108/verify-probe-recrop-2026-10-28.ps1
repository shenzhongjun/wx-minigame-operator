# verify-probe-recrop-2026-10-28.ps1
# wxprobe -Img 全量回归：9 张归一化 PNG -> 期望状态比对
$ErrorActionPreference = 'Stop'
$wxprobe = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts\wxprobe.ps1"
$dir = "C:\Users\zhouyijie\WorkBuddy\游戏\冒烟测试\probe-recrop-2026-10-28\norm"
$expect = @{
  town="UNKNOWN"; charsel="CHARSEL"; tower="TOWER_PAGE"; battleOFF="AUTO_OFF"; battleON="AUTO_ON";
  settle2col="SETTLE_PAGE"; settle3col="SETTLE_PAGE"; popupTop="GOLD_DIALOG"; login="UNKNOWN"
}
$pass = 0; $fail = 0
foreach ($st in $expect.Keys) {
  $out = & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $wxprobe -Img (Join-Path $dir ($st + ".png"))
  $state = ($out | Where-Object { $_ -like "STATE=*" }) -replace "STATE=", ""
  $page  = ($out | Where-Object { $_ -like "PAGE=*" }) -replace "PAGE=", ""
  $ok = ($state -eq $expect[$st])
  if ($ok) { $pass++ } else { $fail++ }
  Write-Host ("{0,-11} got={1,-12} page={2,-8} expect={3,-12} {4}" -f $st, $state, $page, $expect[$st], $(if ($ok) {"PASS"} else {"FAIL"}))
}
Write-Host "RESULT: pass=$pass fail=$fail"
