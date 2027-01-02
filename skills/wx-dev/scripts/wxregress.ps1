param(
    [string[]]$Group = @(),
    [string]$ImgDir = '',
    [string]$PkgScripts = ''
)
# wxregress.ps1 — 离线分组回归脚本（探针 + OCR 期望值自动断言；只读图片，不抓屏、不点鼠标）
# 干什么用：覆盖测试图片集/回归图片/ 25 张图，按业务域分 6 组；每张图断言其登记的探针期望（Screen 画面判定 /
#   Popup 弹窗分类 / Retry 结算再点坐标）和 OCR 任务期望（Tasks：kw=HIT/MISS，auto=ON/OFF/UNKNOWN，raw 抽数字/上限）。
# 分组（每张图只属一组，并集=全量）：
#   stamina = 4 张副本页体力（纯 dungeonpagestam OCR，秒级）
#   town    = 主城/非标尺寸主城/公会页负样本（Screen+Popup）
#   battle  = 4 张战斗图（Screen+Popup + autobtn OCR，暗之魔域帧加 settlebtn=MISS）
#   settle  = 4 张结算图（Screen+Popup+Retry 再点Y/Auto + settlebtn OCR）
#   charsel = 2 张选角页 + 登录页（Screen+Popup + charsel/server OCR）
#   popup   = 复活/设置/金色提示框/礼包/世界地图（Screen+Popup 弹窗与防误判负样本）
# 选跑：不带 -Group 默认跑全量（all）；-Group stamina 或 -Group stamina,battle（逗号分隔多组）只跑对应组。
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File skills\wx-dev\scripts\wxregress.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File skills\wx-dev\scripts\wxregress.ps1 -Group stamina
#   powershell -NoProfile -ExecutionPolicy Bypass -File skills\wx-dev\scripts\wxregress.ps1 -Group settle,charsel
# 退出码：0=选中样本全部断言通过；2=有样本断言失败（脚本自己判过，无需人工对表）；
#   4=参数错误（未知组名）或 ImgDir 目录不存在，未跑图片；7=OCR 引擎不可用（环境问题）。

$root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
if ($ImgDir -eq '') { $ImgDir = Join-Path $root '测试图片集\回归图片' }
if ($PkgScripts -eq '') { $PkgScripts = Join-Path $root 'packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts' }

$ErrorActionPreference = 'Stop'
. (Join-Path $PkgScripts '_wxcommon.ps1')
. (Join-Path $PkgScripts '_wxcore.ps1')

# 期望值表：Screen=Kind:Value；Popup=POPUP_*；Retry="Y Auto"；Tasks=任务名→期望（比对项为空则不查该项）。
# 注意：Invoke-WxPopup 在 POPUP_UNKNOWN 时对象自带 ExitCode=3，属正常业务返回，判定只看 .Err 与 .Popup。
$cases = @(
    @{ Group = 'stamina'; File = '副本选择页-体力0-20270102.png';  Tasks = @{ dungeonpagestam = '0/100' } }
    @{ Group = 'stamina'; File = '副本选择页-体力10-20270102.png'; Tasks = @{ dungeonpagestam = '10/100' } }
    @{ Group = 'stamina'; File = '副本选择页-体力30-20270102.png'; Tasks = @{ dungeonpagestam = '30/100' } }
    @{ Group = 'stamina'; File = '副本选择页-体力37-20270102.png'; Tasks = @{ dungeonpagestam = '37/100' } }

    @{ Group = 'town'; File = '主城-雪地-20261110.png';             Screen = 'PAGE:TOWN';        Popup = 'POPUP_NONE' }
    @{ Group = 'town'; File = '主城-酒馆-20261102.png';             Screen = 'PAGE:TOWN';        Popup = 'POPUP_NONE' }
    @{ Group = 'town'; File = '主城-雪地非标尺寸-20261031.jpg';     Screen = 'PAGE:TOWN';        Popup = 'POPUP_NONE' }
    @{ Group = 'town'; File = '公会页-主页-20261110.png';           Screen = 'UNKNOWN:UNKNOWN';  Popup = 'POPUP_NONE' }
    @{ Group = 'town'; File = '公会页-签到面板已签到-20261110.png'; Screen = 'UNKNOWN:UNKNOWN';  Popup = 'POPUP_NONE' }

    @{ Group = 'battle'; File = '战斗-旧UI-20261101.png';   Screen = 'PAGE:BATTLE_OFF'; Popup = 'POPUP_NONE'; Tasks = @{ autobtn = 'OFF' } }
    @{ Group = 'battle'; File = '战斗-自动关-20261108.png'; Screen = 'PAGE:BATTLE_OFF'; Popup = 'POPUP_NONE'; Tasks = @{ autobtn = 'OFF' } }
    @{ Group = 'battle'; File = '战斗-自动开-20261108.png'; Screen = 'PAGE:BATTLE_ON';  Popup = 'POPUP_NONE'; Tasks = @{ autobtn = 'ON' } }
    @{ Group = 'battle'; File = '暗之魔域-战斗-20261219.png'; Screen = 'PAGE:BATTLE_ON'; Popup = 'POPUP_NONE'; Tasks = @{ autobtn = 'ON'; settlebtn = 'MISS' } }

    @{ Group = 'settle'; File = '结算-三栏-20261028.png';     Screen = 'PAGE:SETTLE'; Popup = 'POPUP_NONE'; Retry = '258 True'; Tasks = @{ settlebtn = 'HIT' } }
    @{ Group = 'settle'; File = '结算-练习模式-20261108.png'; Screen = 'PAGE:SETTLE'; Popup = 'POPUP_NONE'; Retry = '258 True'; Tasks = @{ settlebtn = 'HIT' } }
    @{ Group = 'settle'; File = '结算-三栏叠金框-20261028.png'; Screen = 'PAGE:SETTLE'; Popup = 'POPUP_NONE'; Retry = '265 True'; Tasks = @{ settlebtn = 'HIT' } }
    @{ Group = 'settle'; File = '暗之魔域-结算-20261219.png'; Screen = 'PAGE:SETTLE'; Popup = 'POPUP_NONE'; Retry = '258 True'; Tasks = @{ settlebtn = 'HIT' } }

    @{ Group = 'charsel'; File = '选角页-第一屏-20261113.png';     Screen = 'PAGE:CHARSEL';     Popup = 'POPUP_NONE'; Tasks = @{ charsel = 'HIT' } }
    @{ Group = 'charsel'; File = '选角页-第二屏-20261113.png';     Screen = 'PAGE:CHARSEL';     Popup = 'POPUP_NONE'; Tasks = @{ charsel = 'HIT' } }
    @{ Group = 'charsel'; File = '登录页-服务器选择-20261111.png'; Screen = 'UNKNOWN:UNKNOWN'; Popup = 'POPUP_NONE'; Tasks = @{ server = 'HIT' } }

    @{ Group = 'popup'; File = '复活弹窗-20261026.png';         Screen = 'POPUP:REVIVE';     Popup = 'POPUP_REVIVE' }
    @{ Group = 'popup'; File = '设置页-20261101.png';           Screen = 'POPUP:UNKNOWN';   Popup = 'POPUP_UNKNOWN' }
    @{ Group = 'popup'; File = '主城-金色提示框-20261029.png';   Screen = 'POPUP:UNKNOWN';   Popup = 'POPUP_UNKNOWN' }
    @{ Group = 'popup'; File = '礼包弹窗-新手礼包-20261031.jpg'; Screen = 'UNKNOWN:UNKNOWN'; Popup = 'POPUP_NONE' }
    @{ Group = 'popup'; File = '世界地图-20261102.png';         Screen = 'UNKNOWN:UNKNOWN'; Popup = 'POPUP_NONE' }
)

# -Group 解析：兼容 powershell -File 模式下逗号连写被当成单个字符串（如 -Group stamina,battle）
$validGroups = @('stamina', 'town', 'battle', 'settle', 'charsel', 'popup')
$groupList = @($Group | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
if ($groupList.Count -eq 0) { $groupList = @('all') }
$badGroups = @($groupList | Where-Object { ($_ -ne 'all') -and ($validGroups -notcontains $_) })
if ($badGroups.Count -gt 0) {
    Write-Host "未知分组：$($badGroups -join ', ')。可选组：$($validGroups -join ', ')（或 all 跑全量）；多个组用逗号分隔，如 -Group stamina,battle"
    exit 4
}
if (-not (Test-Path -LiteralPath $ImgDir -PathType Container)) {
    Write-Host "ImgDir 目录不存在：$ImgDir"
    exit 4
}

$selCases = @($cases | Where-Object { ($groupList -contains 'all') -or ($groupList -contains $_.Group) })
if ($selCases.Count -eq 0) {
    Write-Host "选中 0 条用例，参数有误。可选组：$($validGroups -join ', ')"
    exit 4
}

Write-Host "开始离线回归：组=$($groupList -join ',')，样本数=$($selCases.Count)"
$passCount = 0
$failCount = 0

foreach ($c in $selCases) {
    $path = Join-Path $ImgDir $c.File
    if (-not (Test-Path -LiteralPath $path)) {
        Write-Host "[FAIL] group=$($c.Group) $($c.File) 失败项=[file 文件不存在 want=[$path]]"
        $failCount++
        continue
    }

    $failDetails = @()
    $okItems = @()

    if ($c.ContainsKey('Screen') -and $c.Screen) {
        $judgeRes = Invoke-WxScreenJudge -Img $path
        $gotScreen = if ($judgeRes.Err) { 'ERR' } else { "$($judgeRes.Kind):$($judgeRes.Value)" }
        if (-not $judgeRes.Err -and $gotScreen -eq $c.Screen) {
            $okItems += 'screen'
        } else {
            $failDetails += "screen want=[$($c.Screen)] got=[$gotScreen] raw=[$($judgeRes.Raw)] err=[$($judgeRes.Err)]"
        }
    }

    if ($c.ContainsKey('Popup') -and $c.Popup) {
        $popRes = Invoke-WxPopup -Img $path
        $gotPopup = if ($popRes.Err) { 'ERR' } else { "$($popRes.Popup)" }
        if (-not $popRes.Err -and $gotPopup -eq $c.Popup) {
            $okItems += 'popup'
        } else {
            $failDetails += "popup want=[$($c.Popup)] got=[$gotPopup] raw=[$($popRes.OcrRaw)] err=[$($popRes.Err)]"
        }
    }

    if ($c.ContainsKey('Retry') -and $c.Retry) {
        $retryRes = Resolve-WxRetryCoords -Img $path
        $gotRetry = if ($retryRes.Err) { 'ERR' } else { "$($retryRes.Y) $($retryRes.Auto)" }
        if (-not $retryRes.Err -and $gotRetry -eq $c.Retry) {
            $okItems += 'retry'
        } else {
            $failDetails += "retry want=[$($c.Retry)] got=[$gotRetry] err=[$($retryRes.Err)]"
        }
    }

    if ($c.ContainsKey('Tasks') -and $c.Tasks) {
        foreach ($taskName in @($c.Tasks.Keys | Sort-Object)) {
            $ocrOut = Invoke-WxOcr -Img $path -Task $taskName
            if ($ocrOut.Kind -eq 'unavailable') {
                Write-Host "OCR 引擎 UNAVAILABLE（中文识别组件不可用，属环境问题）"
                exit 7
            }
            $wantVal = "$($c.Tasks[$taskName])"
            $gotVal = 'ERR'
            if (-not $ocrOut.Err) {
                $taskKind = $script:WxOcrTasks[$taskName].kind
                if ($taskKind -eq 'kw') {
                    $gotVal = if ($ocrOut.Hit) { 'HIT' } else { 'MISS' }
                } elseif ($taskKind -eq 'auto') {
                    $gotVal = "$($ocrOut.Class)"
                } else {
                    $compactRaw = "$($ocrOut.Raw)" -replace '\s', ''
                    $m = [regex]::Match($compactRaw, '(\d{1,3})[/／](\d{2,3})')
                    $gotVal = if ($m.Success) { "$([int]$m.Groups[1].Value)/$([int]$m.Groups[2].Value)" } else { 'UNKNOWN' }
                }
            }
            if (-not $ocrOut.Err -and $gotVal -eq $wantVal) {
                $okItems += "task:$taskName"
            } else {
                $failDetails += "task:$taskName want=[$wantVal] got=[$gotVal] raw=[$($ocrOut.Raw)] err=[$($ocrOut.Err)]"
            }
        }
    }

    if ($failDetails.Count -eq 0) {
        Write-Host "[PASS] group=$($c.Group) $($c.File)（通过项：$($okItems -join ',')）"
        $passCount++
    } else {
        Write-Host "[FAIL] group=$($c.Group) $($c.File) 失败项=[$($failDetails -join ' ; ')]"
        $failCount++
    }
}

Write-Host "离线回归完成（组=$($groupList -join ',')）：通过 $passCount 条，失败 $failCount 条"
if ($failCount -gt 0) { exit 2 }
exit 0
