param([int]$Pid2 = 0, [string]$Img = "", [switch]$Debug)
# wxprobe.ps1 — 画面统一判定（薄壳；主体 _wxcore.Invoke-WxScreenJudge）
# 只读：只回答「这一帧是什么」，不点击、不改任何状态。
# 输出：SCREEN=<Kind>:<Value>
#   SCREEN=PAGE:TOWN / PAGE:CHARSEL / PAGE:SETTLE / PAGE:BATTLE_ON / PAGE:BATTLE_OFF
#   SCREEN=POPUP:IDLE / POPUP:REVIVE / POPUP:RELOGIN / POPUP:UNKNOWN
#   SCREEN=RESOURCE:STAMINA_POP
#   SCREEN=UNKNOWN / UNKNOWN:OCCLUDED
#   ERR: 文本（窗口未找到 / -Img 不合规 / 前台守卫拒绝）
# -Debug 追加像素/OCR 证据行：gold=<金框> goldbtn=<金钮带> stam=<绿字区> raw=[...]
# 退出码：0=正常判定；1=窗口未找到；4=-Img 输入不合规；7=前台/最小窗守卫拒绝
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

$r = Invoke-WxScreenJudge -Pid2 $Pid2 -Img $Img

if ($r.Err) { "ERR: $($r.Err)"; exit $r.ExitCode }
"SCREEN=$($r.Kind):$($r.Value)"
if ($Debug) {
    "debug: gold=$($r.Gold) goldbtn=$($r.GoldBtn) stam=$($r.Stam) raw=[$($r.Raw)]"
}
exit 0
