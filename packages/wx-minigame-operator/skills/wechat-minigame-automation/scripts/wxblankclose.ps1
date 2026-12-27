param([int]$Pid2 = 0, [string]$Img = "", [switch]$NoClick, [switch]$Debug)
# wxblankclose.ps1 — 「点击空白处关闭」弹窗一键关闭（2026-11-18 新增；2026-12-26 关窗状态机收敛到 _wxflow.Invoke-WxBlankClose）
# 用途：可点空白关闭的弹窗（升星成功 / 恭喜获得 / 领奖奖励窗 等）底部都会显示「点击空白处关闭」。
#   本脚本读这条提示文字，读到就点它（OCR 区域中心即关闭点），读不到就什么都不点，绝不空点。
#
# 做法：本文件只是薄壳——识别/轮询/点击/复验全部走 _wxflow.ps1 的 Invoke-WxBlankClose
#   （blankclose 任务区域 (490,606)-(660,660)，7 字池命中 ≥3 算命中，参数在 _wxcore.ps1），
#   关闭点运行时从 WxOcrTasks.blankclose 中心取值（当前 (575,633)，禁止另写固定坐标）。
#
# 用法：
#   实机关闭：wxblankclose.ps1 [-Pid2 n]
#   只看判据不点：wxblankclose.ps1 -Img <归一化截图.png>   或   -NoClick
# 退出码：0=命中且已关闭并复验消失（或 -Img/-NoClick 干跑命中）；2=没读到提示（无此弹窗），未点击；
#         1=窗口未找到；7=前台/最小窗守卫拒绝、OCR 引擎不可用或点后复验 OCR 失败（VERIFY_ERR，无法确认关闭）；
#         9=点了但提示仍在（未关闭，需人工核对）
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')
. (Join-Path $PSScriptRoot '_wxflow.ps1')

$r = Invoke-WxBlankClose -Pid2 $Pid2 -Img $Img -NoClick:$NoClick -Debug:$Debug
if ($Debug -and $r.DebugLine) { $r.DebugLine }

# 命中类状态先打 HIT 行（与旧版输出顺序一致：HIT → 点击库日志 → 结论行）；
# 点击阶段 ERR 带点击日志，同样先打 HIT；OCR 阶段 ERR/MISS/UNAVAILABLE 不打 HIT。
$hitStatuses = @('CLOSED', 'STILL', 'DRYRUN')
if ($hitStatuses -contains $r.Status -or ($r.Status -eq 'ERR' -and $r.Log.Count -gt 0)) {
    "BLANKCLOSE=HIT raw=[$($r.Raw)] click=$($r.ClickX),$($r.ClickY)"
}
foreach ($line in $r.Log) { $line }

switch ($r.Status) {
    'CLOSED' { "BLANKCLOSE=CLOSED"; exit 0 }
    'DRYRUN' { "BLANKCLOSE=DRYRUN（只判不点）"; exit 0 }
    'STILL' { "BLANKCLOSE=STILL_VISIBLE（点了但提示仍在，未关闭，人工核对）"; exit 9 }
    'VERIFY_ERR' { "BLANKCLOSE=VERIFY_ERR（点后复验 OCR 失败，无法确认是否关闭，人工看一眼）：$($r.Err)"; exit 7 }
    'MISS' { "BLANKCLOSE=MISS raw=[$($r.Raw)]（没有该提示，未点击）"; exit 2 }
    'UNAVAILABLE' { "BLANKCLOSE=UNAVAILABLE（OCR 引擎不可用，属环境问题，停手）"; exit 7 }
    'ERR' { "ERR: $($r.Err)"; exit $r.ExitCode }
    default { "ERR: unknown blankclose status=$($r.Status)"; exit 9 }
}
