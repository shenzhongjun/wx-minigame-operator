$ErrorActionPreference = 'Stop'
. 'C:/Users/zhouyijie/.workbuddy/plugins/marketplaces/my-experts/plugins/wx-minigame-operator/skills/wechat-minigame-automation/scripts/_wxcommon.ps1'
'== N 自动定值 =='
foreach ($k in @('选角','其他设备','未操作','重新登录','扩展券','羽毛','取消自动','自动战斗','选择角色','巨龙山脉','早睡早起身体好')) {
    '{0} ({1}字) -> N={2}' -f $k, $k.Length, (Get-WxAutoMinHit $k)
}
'== Test-WxKwHit 判定 =='
'巨龙山豚17 -> 巨龙山脉(N=3)应True:  ' + (Test-WxKwHit '巨龙山豚17' '巨龙山脉')
'长时间未操作，谲新登录 -> 重新登录(N=3)应True:  ' + (Test-WxKwHit '长时间未操作，谲新登录' '重新登录')
'账号在其他设备上登录 -> 其他设备(N=3)应True:  ' + (Test-WxKwHit '账号在其他设备上登录' '其他设备')
'账号在其他设备上登录 -> 重新登录(N=3)应False:  ' + (Test-WxKwHit '账号在其他设备上登录' '重新登录')
'自动战净 -> 自动战斗(N=3)应True:  ' + (Test-WxKwHit '自动战净' '自动战斗')
'取消自动 -> 自动战斗(N=3)应False:  ' + (Test-WxKwHit '取消自动' '自动战斗')
'自动战斗 -> 取消自动(N=3)应False:  ' + (Test-WxKwHit '自动战斗' '取消自动')
'选角 -> 选角(N=2)应True:  ' + (Test-WxKwHit '选角' '选角')
'◀选角 -> 选角(N=2)应True:  ' + (Test-WxKwHit '◀选角' '选角')
'战斗中 -> 选角(N=2)应False:  ' + (Test-WxKwHit '战斗中' '选角')
'请使用不死鸟羽毛复活 -> 羽毛(N=2)应True:  ' + (Test-WxKwHit '请使用不死鸟羽毛复活' '羽毛')
