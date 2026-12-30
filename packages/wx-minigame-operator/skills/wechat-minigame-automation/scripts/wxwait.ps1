param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('SETTLE', 'BATTLE', 'TOWN', 'CHARSEL')]
    [string]$Target,
    [int]$Pid2 = 0,
    [ValidateRange(1, 3600)]
    [int]$TimeoutSec = 90
)
# wxwait.ps1 — 等目标画面（薄壳；主体 _wxflow.Wait-WxState，2026-12-30 新增）
# 用途：替代操作员手写循环反复冷启 wxprobe 等画面。单进程内复用 OCR 引擎，内置去抖：
#       体力/门票说明弹窗须连续 3 次确认才返回，过滤绿色技能特效/光环造成的瞬时 STAMINA_POP 误报。
# IN : 当前画面不限；客户区须为 1138x708 且窗口在工作区内（本脚本先调 Assert-WxDesignSize 自动对齐）。
# OUT: 成功时已到达 -Target 指定页面（PAGE:<Target>）；BATTLE 含 BATTLE_ON/BATTLE_OFF。
# 动作边界：不发起战斗、不点返回、不处置复活弹窗（未授权不点）；仅挂机弹窗 POPUP:IDLE 经 3 连确认后
#           按纪律自动点「确定」并继续等。体力/门票弹窗不关闭，确认后交回调用方处置。
# 用法：wxwait.ps1 -Target TOWN|SETTLE|BATTLE|CHARSEL [-TimeoutSec 90] [-Pid2 n]
#   免费远古图等结算示例：wxtemple.ps1 ... 之后调用 wxwait.ps1 -Target SETTLE -TimeoutSec 90 -Pid2 <pid>
# 输出与退出码（同原因与 wxgrind 对齐）：
#   WAIT=OK ...         0=已到目标画面（含起始就在目标页）
#   WAIT=TIMEOUT ...    2=超时未达目标，最后画面状态见 state=
#   （-TimeoutSec 是停止轮询的真实墙钟秒数预算；到点后停止轮询并补读一帧最新画面填 state，该帧 OCR 耗时另计）
#   WAIT=STAMINA ...    5=体力/门票说明弹窗连续 3 次确认（非瞬时误报）
#   WAIT=POPUP_STOP ... 6=弹窗连续 3 次确认且守卫无法处置（红线/未授权复活等）
#   WAIT=LOGIN ...      7=确认已回登录页；或窗口尺寸/位置无法对齐（detail 指明尺寸）
#   WAIT=ERR ...        1=窗口未找到；9=画面判定故障（detail 附原因）或其它非预期状态
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')
. (Join-Path $PSScriptRoot '_wxflow.ps1')

$hwnd = Find-GameWindow -Pid2 $Pid2
if ($hwnd -eq [IntPtr]::Zero) { "WAIT=ERR target=$Target state=NO_WINDOW"; exit 1 }
if (-not (Assert-WxDesignSize -Pid2 $Pid2)) {
    "WAIT=LOGIN target=$Target state=SIZE_FAIL detail=[design_size_align_failed]"
    exit 7
}

$w = Wait-WxState -Pid2 $Pid2 -TargetPage $Target -TimeoutSec $TimeoutSec -VerifyLogin
switch ($w.Result) {
    'OK'         { "WAIT=OK target=$Target state=$($w.State)"; exit 0 }
    'TIMEOUT'    { "WAIT=TIMEOUT target=$Target state=$($w.State) timeout=${TimeoutSec}s"; exit 2 }
    'STAMINA'    { "WAIT=STAMINA target=$Target state=$($w.State) detail=[$($w.Detail)]"; exit 5 }
    'POPUP_STOP' { "WAIT=POPUP_STOP target=$Target state=$($w.State) detail=[$($w.Detail)]"; exit 6 }
    'LOGIN'      { "WAIT=LOGIN target=$Target state=$($w.State) detail=[$($w.Detail)]"; exit 7 }
    'ERR'        { "WAIT=ERR target=$Target detail=[$($w.Detail)]"; exit 9 }
    default      { "WAIT=ERR target=$Target result=$($w.Result) state=$($w.State)"; exit 9 }
}
