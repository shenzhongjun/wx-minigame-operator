param([int]$Pid2 = 0, [string]$Img = "", [int]$RetryMax = 2, [int]$RetryWaitMs = 700)
# wxstamnum.ps1 — 主城顶栏体力「当前/上限」数字 OCR 薄壳（2026-12-21 凌晨新增；标定样本为 2026-12-20 实机截图。省 token 诊断工具）
# 干什么用：替代「截图后人工肉眼复核顶栏体力」。直接吐一行 STAMINA=当前/上限，调用方不用再读图、不用翻截图。
# 读哪块：固定走 _wxcore.ps1 的 $script:WxOcrTasks.topbarstam（区域与放大倍数只准写在那张任务表里，本文件不写坐标）。
# 标定（2026-12-20，当日凌晨 169 张 1138×708 实机截图 Temp\wrx\d20-*）：
#   27 张主城帧离线 26 张可抽数，0/100、10/100、160/100（溢出）均验证；唯一失败 d20-049（黄面板+浮窗遮挡，漏分子）。
#   离线同一张图 OCR 结果恒定，所以 -Img 模式只跑 1 轮、不做假重试；实时模式每轮都是新抓的屏，失败才重读。
# 适用范围：仅主城、顶栏无弹窗遮挡。体力弹窗、选角页、战斗、结算页此区没有数字，会回 STAMINA=UNKNOWN，属正常。
# 成功输出（单行）：STAMINA=160/100 CUR=160 MAX=100 TRIES=1 raw=[气160/100]
#   噪声前缀由正则吸收（如「气00/100」按 0 算，[int]"00"=0）；不做 CUR≤MAX 校验——溢出体力合法（实测 160/100）。
# 失败输出：STAMINA=UNKNOWN TRIES=3 raw=[...]（重读耗尽仍抽不出「数字/数字」，多为画面不符或被遮挡）。
# 退出码：
#   0 = 读到数字；或 OCR 引擎不可用（输出 STAMINA=UNAVAILABLE，是环境问题，重试无用，与 wxocr.ps1 一致）
#   2 = 重读耗尽仍读不出（本诊断脚本自己的码，语义同 wxgrind 的 2：没办成但画面干净、可原地再来一次；
#       注意两个脚本里 2 的具体语境不同，别混）
#   1 = 游戏窗口没找到；4 = -Img 图不存在/太小/区域非法；7 = 前台被抢或窗口太小（1/4/7 都是 core 既有码，原样透传）
# 离线用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File wxstamnum.ps1 -Img "<完整客户区截图.png>"
# 实时用法（游戏开窗、在前台、停在主城）：
#   powershell -NoProfile -ExecutionPolicy Bypass -File wxstamnum.ps1
. (Join-Path $PSScriptRoot '_wxcommon.ps1')
. (Join-Path $PSScriptRoot '_wxcore.ps1')

# -Img 是同一张静态图，重读结果恒定，只跑 1 轮；实时模式每轮重新抓屏，才值得重试。
$rounds = if ($Img -ne "") { 1 } else { [Math]::Max(1, $RetryMax + 1) }
$lastRaw = ""
for ($i = 1; $i -le $rounds; $i++) {
    $o = Invoke-WxOcr -Pid2 $Pid2 -Img $Img -Task 'topbarstam'
    if ($o.Err) { "ERR: $($o.Err)"; exit $o.ExitCode }
    if ($o.Kind -eq 'unavailable') { "STAMINA=UNAVAILABLE"; exit 0 }
    $lastRaw = "$($o.Raw)"
    # core 已去掉空白，这里再去一次是防御（直接读 Raw 时的旧行为/未来改动）。
    $compact = $lastRaw -replace '\s', ''
    # 只认「1~3 位数字 / 2~3 位数字」这一种形态；前缀噪声（气/头/、）留在匹配外，不影响抽数。
    $m = [regex]::Match($compact, '(\d{1,3})/(\d{2,3})')
    if ($m.Success) {
        $cur = [int]$m.Groups[1].Value
        $max = [int]$m.Groups[2].Value
        "STAMINA=$cur/$max CUR=$cur MAX=$max TRIES=$i raw=[$lastRaw]"
        exit 0
    }
    if ($i -lt $rounds) { Start-Sleep -Milliseconds $RetryWaitMs }
}
"STAMINA=UNKNOWN TRIES=$rounds raw=[$lastRaw]"
exit 2
