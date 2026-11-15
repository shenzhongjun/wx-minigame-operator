# wxsmoke-ticketpop-20261115.ps1 — 冥渊邀请函弹窗判据实机冒烟（2026-11-15）
# 目的：验证 OCR 任务 `ticketpop` 在真实画面上「出现即命中、点空白即消失」，
#       两种触发路径各跑 10 轮：结算页「再来一次」、关卡详情「开始战斗」。
# 每轮：点触发点 → 轮询 ticketpop 直到 HIT（记延迟）→ 点弹窗外空白 → 轮询直到 MISS（记延迟）。
# 任一环失败即记 FAIL 并停机（不重试、不补点），退出码 1。
# 前置：游戏窗口在前台；-Mode retry 需停在结算页（三栏/两栏均可），-Mode start 需停在关卡详情弹窗页。
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File wxsmoke-ticketpop-20261115.ps1 -Mode retry
#   powershell -NoProfile -ExecutionPolicy Bypass -File wxsmoke-ticketpop-20261115.ps1 -Mode start
param(
  [ValidateSet('retry', 'start')][string]$Mode = 'retry',
  [int]$Count = 10,
  [int]$TriggerX = -1, [int]$TriggerY = -1,
  [int]$DismissX = 1060, [int]$DismissY = 680,
  [int]$WaitSec = 6
)
$ErrorActionPreference = 'Continue'
$scripts = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
. (Join-Path $scripts '_wxcommon.ps1')
. (Join-Path $scripts '_wxcore.ps1')

if ($TriggerX -lt 0 -or $TriggerY -lt 0) {
  if ($Mode -eq 'retry') { $TriggerX = 909; $TriggerY = 270 }   # 结算页「再来一次」
  else { $TriggerX = 928; $TriggerY = 595 }                      # 关卡详情「开始战斗」
}

"mode=$Mode count=$Count trigger=($TriggerX,$TriggerY) dismiss=($DismissX,$DismissY)"
$fail = 0
for ($i = 1; $i -le $Count; $i++) {
  $c = Invoke-WxClick -Steps ("{0}:{1}:300" -f $TriggerX, $TriggerY)
  if ($null -eq $c -or $c.ExitCode -ne 0) { "round $i FAIL: trigger click exit=$(if ($c) { $c.ExitCode } else { 'null' })"; $fail++; break }

  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $hit = $false; $raw = ''
  while ($sw.Elapsed.TotalSeconds -lt $WaitSec) {
    $o = Invoke-WxOcr -Task ticketpop
    if ($o.Err) { "round $i FAIL: ocr err $($o.Err)"; $fail++; break }
    if ($o.Hit) { $hit = $true; $raw = "$($o.Raw)"; break }
    Start-Sleep -Milliseconds 200
  }
  $popMs = [int]$sw.Elapsed.TotalMilliseconds
  if ($fail -gt 0) { break }
  if (-not $hit) { "round $i FAIL: no popup within ${WaitSec}s"; $fail++; break }

  $null = Invoke-WxClick -Steps ("{0}:{1}:200" -f $DismissX, $DismissY)
  $sw2 = [System.Diagnostics.Stopwatch]::StartNew()
  $gone = $false
  while ($sw2.Elapsed.TotalSeconds -lt 4) {
    $o2 = Invoke-WxOcr -Task ticketpop
    if (-not $o2.Err -and -not $o2.Hit) { $gone = $true; break }
    Start-Sleep -Milliseconds 200
  }
  $goneMs = [int]$sw2.Elapsed.TotalMilliseconds
  if (-not $gone) { "round $i FAIL: popup still up after dismiss raw=[$raw]"; $fail++; break }
  "round $i OK popup_ms=$popMs closed_ms=$goneMs raw=[$raw]"
}

if ($fail -eq 0) { "RESULT=PASS $Count/$Count"; exit 0 }
"RESULT=FAIL"; exit 1
