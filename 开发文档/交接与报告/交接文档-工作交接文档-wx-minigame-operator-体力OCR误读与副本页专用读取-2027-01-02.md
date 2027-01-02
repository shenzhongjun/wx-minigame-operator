# 工作交接文档 · 体力 OCR 误读排查与副本页专用读取 · 2027-01-02

> 状态：**未提交、未发版、副本页新入口未做实机验证**。  
> 本轮只完成离线排查、副本选择页单样本实现与旧回归防漂移。

## 一、一句话结论

1. 操作员反馈“体力脚本经常读错”属实：12 月 31 日的失败截图已离线复现，典型问题是 `12/100` 被读成 `2/100`，多张 `0/100` 只剩 `/100`。
2. 旧回归“通过”不等于实战好用：回归图片集里只有 4 张精选主城体力图，操作员 12 月 31 日的 9 张失败帧此前没有进入回归集。
3. 已先按用户指定的**副本选择页单图（体力4.png，真值 10/100）**做了专用入口：`wxstamnum.ps1 -Scene Dungeon`，离线输出 `STAMINA=10/100`。
4. **主城识别逻辑本轮没有根治**，仍走原来的 `topbarstam` 固定框和 F8。

## 二、当前未提交改动

只涉及下面 3 个包内文件：

1. `packages/wx-minigame-operator/skills/wechat-minigame-automation/scripts/_wxcore.ps1`
   - 新增 OCR 任务 `dungeonpagestam`。
   - 区域：`(628,85)-(691,106)`，`kind='raw'`，`f=8`。
   - 仅适用于副本选择页右上资源条；不能和主城 `topbarstam=(322,94)-(398,124)` 混用。

2. `packages/wx-minigame-operator/skills/wechat-minigame-automation/scripts/wxstamnum.ps1`
   - 新增参数 `-Scene Town|Dungeon`，默认 `Town`，保证旧命令行为不变。
   - `Town` 走 `topbarstam`；`Dungeon` 走 `dungeonpagestam`。
   - 抽数正则兼容 OCR 偶发的全角斜杠 `／`。
   - 输出格式和退出码不变：成功 exit 0；读不出 `STAMINA=UNKNOWN` exit 2；窗口/图片/环境错误透传 core 码。

3. `packages/wx-minigame-operator/skills/wechat-minigame-automation/SKILL.md`
   - 脚本清单中的体力入口改为说明默认主城、副本选择页加 `-Scene Dungeon`。

注意：`git status` 里还有一批 `pet-reroll/...` 修改和删除，**不是本轮体力 OCR 改动，提交时不要顺手带上**。

## 三、样本位置

标定图片目录：`测试图片集/标定图片/`（该目录被 `.gitignore` 忽略，不会随提交进入仓库）。

- `体力1.png`～`体力3.png`：主城相关版式样本。
- `体力4.png`：副本选择页，真值 `10/100`，本轮专用入口的标定样本。
- `体力5.png`～`体力13.png`：从 `%TEMP%\wx-op-logs` 移入的 2026-12-31 操作员实机失败/可疑帧。

| 文件 | 目视真值 | 本轮前的主要问题 |
|---|---:|---|
| `体力5.png` | 44/100 | 旧固定框读不完整/UNKNOWN |
| `体力6.png` | 2/100 | 旧固定框读不完整/UNKNOWN |
| `体力7.png` | 12/100 | 旧结果误成 `2/100`，漏首位 1 |
| `体力8.png` | 0/100 | 酒馆/深色背景下读空 |
| `体力9.png` | 0/100 | 读空或不稳定 |
| `体力10.png` | 0/100 | 读空或不稳定 |
| `体力11.png` | 0/100 | 读空或不稳定 |
| `体力12.png` | 0/100 | 读空或不稳定 |
| `体力13.png` | 0/100 | 读空或不稳定 |

另有两个衍生/新增文件需要留意：

- `体力7-精准数字块.png`：本轮保存的 8 倍精准裁剪示意图，不是原始实机帧。
- `副本选择页-体力实机-20270102.png`：目录里已有一张新的副本选择页实机图，**本轮尚未用新入口验证**。

## 四、常用命令

### 副本选择页：离线识别体力4

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "c:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts\wxstamnum.ps1" -Scene Dungeon -Img "c:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\标定图片\体力4.png"
```

期望：

```text
STAMINA=10/100 CUR=10 MAX=100 TRIES=1 raw=[10/100]
```

### 副本选择页：实机读取

游戏开窗、在前台、停在副本选择页：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "c:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts\wxstamnum.ps1" -Scene Dungeon
```

### 主城：旧入口不变

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "c:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts\wxstamnum.ps1" -Img "<主城截图.png>"
```

## 五、本轮验证记录

已通过：

- `体力4.png` + `-Scene Dungeon`：`STAMINA=10/100`，exit 0。
- 主城旧回归图：
  - `主城-顶栏体力0-20261220.png` → `0/100`。
  - `主城-顶栏体力10-20261220.png` → `10/100`。
  - `主城-顶栏体力160溢出-20261220.png` → `160/100`。
  - `主城-顶栏体力漏读帧-20261220.png` → `STAMINA=UNKNOWN`，exit 2，符合登记期望。
- `devbom.ps1 -FixBom`：两个改动脚本均 PASS。
- `wxdoclint.ps1`：PASS。
- `wxregress.ps1`：exit 0，25 张基线图已跑。
- 编辑器诊断：0 个问题。

注意：基线审计 exit 0 只说明已登记样本没有漂移，**不代表体力5～13这批新失败帧通过**。

## 六、通用 OCR 为什么会错

1. 原数字很小，数字主体高度约 14～16 像素，属于游戏像素字体，笔画只有几个像素块。
2. 当前主城框 `(322,94)-(398,124)` 明显大于数字主体，会带入肉腿图标边缘、底部分隔线、背景纹理和右侧杂色。
3. Windows OCR 会先切行、切字，再结合语言模型猜文本；它不知道这里必须是 `当前体力/100`，可能把首位 `1` 当噪声丢掉，然后自信输出 `2/100`。
4. 灰度反相后再双三次放大，会让硬像素笔画变虚或粘连。
5. 雪地、酒馆、黄色任务面板、节日装饰、弹窗压暗等背景会改变对比度和干扰物。
6. 同一张静态离线图反复 OCR 的结果基本恒定，离线多重试没有意义；实时模式只有重新抓帧才可能得到不同像素。

本轮在体力7上试到：把区域收紧到数字亮核附近 `(329,97)-(381,116)` 后，F6/F8/F10/F12 都能读成 `12/100`；外扩太多又会引入干扰。这个思路在少量 `0/100`、`12/100`、`160/100` 样本上有效，但**尚未跑完体力5～13，不能直接宣布主城已修好**。

## 七、下一步建议

1. 先验证目录里的 `副本选择页-体力实机-20270102.png`，再找操作员补 2～3 张不同体力值、不同背景的副本选择页实机图。
2. 副本页入口实机确认后，再按标定流程把代表样本复制到 `测试图片集/回归图片/`，并在 `测试图片集/回归清单.md` 登记 `-Scene Dungeon` 命令和期望输出。
3. 主城问题单独做批量验证：体力1～13 + 旧 4 张回归图，逐张列人工真值、OCR 原始结果、最终结果、是否“自信读错”。
4. 若继续走紧凑框方案，建议先在系统临时目录做离线探针：自动找高亮低色差数字像素 → 计算紧凑边界 → 留 1～2px → 固定倍数 OCR；稳定后再进包。
5. 更稳的方向是固定字体数字模板识别，或把体力数字仅作为诊断信息；自动化收工/换图优先依据游戏自己的体力不足弹窗、按钮状态和停机前最后一帧，避免把可能读错的数字当唯一裁判。
6. 提交前重新看 `git status`，只暂存本轮 3 个文件；`pet-reroll/...` 的无关变动不要混入。
