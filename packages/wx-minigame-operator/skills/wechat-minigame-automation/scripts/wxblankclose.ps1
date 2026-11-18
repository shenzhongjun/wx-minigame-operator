param([int]$Pid2 = 0, [string]$Img = "", [switch]$NoClick, [switch]$Debug)
# wxblankclose.ps1 — 「点击空白处关闭」弹窗一键关闭（2026-11-18 新增）
# 用途：可点空白关闭的弹窗（升星成功 / 恭喜获得 等）底部都会显示「点击空白处关闭」。
#   本脚本读这条提示文字，读到就点它（OCR 区域中心即关闭点），读不到就什么都不点，绝不空点。
#
# 做法：OCR 任务 blankclose（区域 (490,606)-(660,660)，7 字池命中 ≥3 算命中，参数在 _wxcore.ps1）
#   → 命中则点区域中心 (575,633) → 复读一次验证提示已消失（自证，不重复点）。
#
# 为什么点区域中心：提示文字本身就在弹窗的可点区域内，点字上等价于点空白，且不依赖页面布局。
#   该区域在宠物升星页（无弹窗时）不会被点：没读到提示就不点。
#
# 用法：
#   实机关闭：wxblankclose.ps1 [-Pid2 n]
#   只看判据不点：wxblankclose.ps1 -Img <归一化截图.png>   或   -NoClick
# 退出码：0=命中且已关闭并复验消失；2=没读到提示（无此弹窗），未点击；1=窗口未找到；
#         7=前台/最小窗守卫拒绝或 OCR 引擎不可用；9=点了但提示仍在（未关闭，需人工核对）
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

$t = $script:WxOcrTasks['blankclose']
$bx = [int](($t.x0 + $t.x1) / 2)
$by = [int](($t.y0 + $t.y1) / 2)

$o = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task 'blankclose' -Debug:$Debug
if ($Debug -and $o.DebugLine) { $o.DebugLine }
if ($o.Err) { "ERR: $($o.Err)"; exit $o.ExitCode }
if ($o.Kind -eq 'unavailable') { "BLANKCLOSE=UNAVAILABLE（OCR 引擎不可用，属环境问题，停手）"; exit 7 }

if (-not $o.Hit) {
    "BLANKCLOSE=MISS raw=[$($o.Raw)]（没有该提示，未点击）"
    exit 2
}

"BLANKCLOSE=HIT raw=[$($o.Raw)] click=$bx,$by"
if ($NoClick -or $Img -ne "") { "BLANKCLOSE=DRYRUN（只判不点）"; exit 0 }

$c = Invoke-WxClick -Pid2 $Pid2 -Steps "$($bx):$($by):700"
foreach ($l in $c.Log) { $l }
if ($c.Err) { "ERR: $($c.Err)"; exit $c.ExitCode }
if ($c.ExitCode -ne 0) { exit $c.ExitCode }

Start-Sleep -Milliseconds 600
$v = Invoke-WxOcr -Pid2 $Pid2 -Task 'blankclose'
if ($v.Hit) { "BLANKCLOSE=STILL_VISIBLE（点了但提示仍在，未关闭，人工核对）"; exit 9 }
"BLANKCLOSE=CLOSED"
exit 0
