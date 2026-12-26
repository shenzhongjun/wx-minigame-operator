param([int]$Pid2 = 0, [switch]$Debug, [string]$Img = "", [switch]$Quick)
# wxprobe.ps1 — 状态探针（薄壳，2026-10-31 模块化试点）
# 主体已迁入 _wxcore.ps1 的 Invoke-WxProbe（区域/阈值/判定顺序零改动），本文件只做三件事：
#   解析参数 → 调函数 → 按原格式打印文本与返回退出码。
# 契约：模块输出与退出码三档（薄壳原则）。识别与调试细节见 Invoke-WxProbe 头注。
# 输出（与迁移前完全一致）：client=...（仅实时模式）/ STATE=<枚举> / PAGE=<枚举> / -Debug 追加像素计数
#   2026-12-26 追加：全量模式 STATE=GOLD_DIALOG 时多打一行 GOLD_REVIEW=<FALSE_GOLD|POPUP|UNKNOWN>
#   POPUP=<cls> PAGE=<TOWN|CHARSEL|-> gold=<金像素> goldbtn=<金钮像素>（只读 OCR 复核，不点击；-Quick 不输出）
# 退出码：0=正常探测；1=窗口未找到；4=-Img 输入不合规；7=前台/最小窗守卫拒绝
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

$r = Invoke-WxProbe -Pid2 $Pid2 -Debug:$Debug -Img $Img -Quick:$Quick

if ($r.Err) { "ERR: $($r.Err)"; exit $r.ExitCode }
if ($r.Client) { $r.Client }
"STATE=$($r.State)"
if ($r.Note) { "debug: $($r.Note)" }
if ($r.State -eq "OCCLUDED") { exit 0 }

if ($Quick) {
    if ($Debug) { "debug: gold=$($r.Gold) stamina=$($r.Stam) settle=$($r.Settle)" }
    exit 0
}

"PAGE=$($r.Page)"
# 金色首判只读复核（2026-12-26）：像素 GOLD_DIALOG 可能是翅膀/金卡片/金框假阳性，
# 全量模式自动附 OCR 分类结论，省掉人工再跑 wxpopup 或截图；纯只读，退出码不变。
if ($r.State -eq "GOLD_DIALOG") {
    $rv = Invoke-WxGoldReview -Pid2 $Pid2 -Img $Img
    if ("$($rv.Err)" -ne "") {
        "GOLD_REVIEW=ERR err=[$($rv.Err)]"
    }
    else {
        $pg = if ("$($rv.Page)" -ne "") { $rv.Page } else { "-" }
        "GOLD_REVIEW=$($rv.Verdict) POPUP=$($rv.Cls) PAGE=$pg gold=$($r.Gold) goldbtn=$($rv.GoldBtn)"
    }
}
if ($Debug) {
    "debug: gold=$($r.Gold) stamina=$($r.Stam) settle=$($r.Settle) side=$($r.Side) dist_on=$($r.DistOn) dist_off=$($r.DistOff) town_top=$($r.TownTop) town_bot=$($r.TownBot)"
}
exit 0
