# ocr-engine-cache-test.ps1 — 验证 OCR 引擎复用后的三次耗时（2026-10-31，冒烟件，不进包）
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File 本文件
$s = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $s '_wxcommon.ps1')
. (Join-Path $s '_wxcore.ps1')

$cases = @(
    @{ name = 'charsel'; img = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\c4_check.png' },
    @{ name = 'town';    img = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\标定-主城-人群.png' }
)

foreach ($c in $cases) {
    if (-not (Test-Path $c.img)) { "SKIP $($c.name): 图不存在"; continue }
    for ($i = 1; $i -le 3; $i++) {
        $t0 = Get-Date
        $r = Invoke-WxOcr -Img $c.img -Task $c.name
        $ms = [int]((Get-Date) - $t0).TotalMilliseconds
        "task=$($c.name) run$i : ${ms}ms hit=$($r.Hit) raw=[$($r.Raw)]"
    }
}
