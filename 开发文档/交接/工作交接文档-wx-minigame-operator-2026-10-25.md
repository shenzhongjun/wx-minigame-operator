# 工作交接文档 — wx-minigame-operator 体系重打磨（2026-10-25 深夜）

> 交接人会话已长上下文压缩，本文件是新会话的入口地图。**细节一律以档案为准，本文件只指路不重复**。
> 开局动作：跑 preflight → 按开局协议读 references → 回到本文件看"接手后第一件事"。

## 一、当前体系状态（一句话版）

尺寸链条全闭环（断言 ±2px → wxresize 复位 → wxrecrop 重标）；回归测试 22/22 常态化；弹窗/体力/页面身份三件套已离线落地待实机冒烟；6 角色塔测试全覆盖；定版客户区 **1138×708**。

## 二、今日新增能力（全部实战或离线验证过）

| 能力 | 工具 | 验证状态 |
|---|---|---|
| 公共库单源化（配置/窗口查找/断言/模板） | `_wxcommon.ps1` | 九脚本 dot-source，实跑多轮 |
| 离线回归 | `wxregress-personal.ps1` + `_regress-manifest.csv` | 22/22 |
| 尺寸复位（WeChatAppEx 记忆不可信→开局必跑） | `wxresize-personal.ps1` | 实战 3 次 |
| 模板重裁一条龙 | `wxrecrop-personal.ps1` | 实测通过+自动回滚 |
| 结算按钮自动定位 | `wxgrind -AutoRetry` | 实战命中 915,258 |
| 登录链全自动（CHAR1-6 金框探针） | `wxlogin-personal.ps1` | 实战全链通过 |
| 塔导航三断言 | `wxnav-tower-personal.ps1` | 实战 5 次 NAV_OK |
| 弹窗分类器（挂机/顶号/扩展券/未知） | `wxpopup-personal.ps1` | 离线 8/8，**live 未测** |
| 体力读数器（≥10 二元决策，零模板） | `wxstam-personal.ps1` | 离线 3 图全中，**live 未测** |
| 页面身份 PAGE=（BATTLE/SETTLE/TOWER/TOWN/CHARSEL/DUNGEON/WORLD_MAP） | wxprobe 附加输出 | 离线回归锁定 |
| 网格标尺截图 / 窗口枚举诊断 | `wxshot -Grid` / `wxenumwin` | 实测可用 |

## 三、接手后第一件事（按序）

1. **实机冒烟**（用户放手电脑时，~3 分钟）：wxpopup live / wxstam live / wxprobe PAGE 输出各跑一次——三个工具 live 模式都没实机跑过
2. **前台守卫**（纯代码，最高开发优先）：wxprobe/wxshot 加 FOREGROUND_LOST（GetForegroundWindow≠游戏窗时报错）——用户切窗后读假数据已两次实锤（网盘页遮挡）
3. 之后按 `todo-scripts.md` 优先级走（wxfarm 悬案、P6 单源化、P7 文档瘦身…）

## 四、等你（用户）带教的

wxclaim 链路（禁盲跑，事件16）｜公会签到（1000 钻）｜冥渊节点过渡｜远古副本逐个刷｜新弹窗图鉴遇到一个收一个。

## 五、关键机制备忘（细节在 coords/game-mechanics，防新会话踩坑）

- **WeChatAppEx 尺寸记忆不可信**：转场重申内部几何（1138→1139）、重开给随机尺寸——开局一律先 wxresize
- **用户在用电脑时禁止自动化**：键鼠打架+窗口遮挡；开跑前宣告"请放手"，遮挡即红线停手
- **涉钱红线**：扩展券弹窗只点取消 (471,502)；顶号弹窗绝不自动点；wxclaim 禁盲跑
- **选角页滚动**：点第二排卡自动上滚；5-8→1-4 切换先 wxscroll 滚轮向上 3 格复位，否则踩锁定槽
- **档案可能含错**（历史教训）：不轻信，冲突时实测+问用户
- **铁律**：任务先写 tasks.md；.ps1 必须 UTF-8 BOM + Parser 0 错误；改完跑 wxregress + wxdoclint

## 六、档案索引

| 内容 | 位置 |
|---|---|
| 待办清单（优先级序+勿重做清单） | `references/todo-scripts.md` |
| 任务档案（角色对照表/历史任务） | `references/tasks.md` |
| 事件根因 | `references/incidents.md` |
| 坐标/签名/标定 | `references/coords-personal.md` |
| 踩坑流水 | `references/update-log.md` |
| 今日工作日志 | `游戏\.workbuddy\memory\2026-10-25.md` |
| 体系总结+优化路线 P1-P8 | `游戏\wx-minigame-operator\归档\体系打磨总结与优化清单-2026-10-25.md` |
| 回滚基线 | `游戏\wx-minigame-operator\backup\wx-minigame-operator-20261025-1739\`（42 文件） |
| 测试截图（标定素材） | `游戏\wx-minigame-operator\测试图片集/运行截图/`（s1_/s2_/s3_/t1_/t2_/v_/c4_/c5_/c6_/pop_/stam_ 前缀） |
