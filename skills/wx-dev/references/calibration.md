# 标定流程（坐标 / 按钮 / OCR 区域）

> 新建 2026-11-19。适用：新界面首次量坐标、坐标失效重标、OCR 区域标定。
> 一句话：先截归一化图（图上像素＝设计坐标）；大多数标定用 `wxwhitebox` 扫包围盒取中心，少数无颜色特征的目标换其他脚本测量，最后实点一次确认。

## 0. 两条铁律

1. **唯一出口**：按钮坐标只写 `coords.md`；判定结论只写 `judges.md`；OCR 区域参数只写 `_wxcore.ps1` 的 `WxOcrTasks`。
2. **会消耗的不点**：涉钱、消耗材料、不可逆的按钮只扫不点，档案里标「未实点」并写清原因。

## 1. 准备：窗口与截图

```powershell
# 1) 找窗口
Get-Process WeChatAppEx | Select-Object Id,MainWindowTitle
# 2) 客户区复位到设计尺寸 1138x708（-Pid2 可省，省略时按窗口标题自动找游戏窗口）
powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File skills\wx-dev\scripts\wxresize.ps1
# 3) 截归一化图（不要加 -Raw）
powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts\wxshot.ps1 -Out <输出png> -OX -1 -Pid2 <pid>
#   输出位置固定放 测试图片集/标定图片/，命名 场景-内容-日期.png
```

- 必须不带 `-Raw`：带它输出的是画布原尺寸，图内坐标不是设计坐标。
- 报 `WARN: 截图为纯色画面` → 先跑 `wxrestore.ps1` 拉回前台再重截。
- 标定中途窗口被改大小，坐标换算会变、截图会纯色：复位后重截。

## 2. 扫包围盒

```powershell
# 白/浅色图标或文字
skills\wx-dev\scripts\wxwhitebox.ps1 -Img <png> -Mode white -Thresh 190 -X0 .. -Y0 .. -X1 .. -Y1 ..
# 金色按钮 / 金框
skills\wx-dev\scripts\wxwhitebox.ps1 -Img <png> -Mode gold -X0 .. -Y0 .. -X1 .. -Y1 ..
```

- `white`：R/G/B 三个通道都大于 `Thresh`（默认 170；浅色图标建议 190）。
- `gold`：R>200 且 G>140 且 B<110 且 R-B>90。
- 区域先给一块比目标大 40~60px 的方框；扫出的 bbox 若贴着区域某条边，说明没框全，扩大重扫。
- `count` 只有几十＝判据或区域不对，别直接拿它算中心。
- 中心点＝((minX+maxX)/2, (minY+maxY)/2)。
- `wxwhitebox` 是大多数标定任务的首选工具，白色/浅色图标、文字、金框、金色按钮等都可用它扫包围盒取中心。
- **少数没有可扫颜色特征的目标**：换其他脚本输出坐标；现有工具量不了就停问用户，不用 Read 图或 Grid 刻度兜底。

## 3. 实点验证

```powershell
packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts\wxclick.ps1 -Pid2 <pid> -Steps "x:y:1500"
```

- 点完立刻 `wxshot` 截图，确认画面按预期变化。
- 点了没反应：先核对窗口原点、目标画面和 bbox；确认是热区偏移时，用脚本重新测量后再实点一次。原因不明或仍不中即停手，禁止凭感觉下移补点。
- 有消耗/涉钱的按钮跳过此步，档案标「未实点」。
- 特别小的按钮（只有几十像素宽）：中心可能落在图标与文字之间，档案里保留 bbox，便于以后按范围微调。

## 4. 入库

1. 坐标写 `coords.md` 对应表：坐标 + bbox（可选）+ 实测日期与结果。
2. 判定结论写 `judges.md`；OCR 区域参数写 `_wxcore.ps1` 的 `WxOcrTasks`，文档只写用法不抄参数。
3. 跑 `skills/wx-dev/scripts/wxdoclint.ps1`，PASS 才算完成。
4. 标定图留在 `测试图片集/标定图片/`；是否升级回归基准问用户，批准后才移入 `回归图片/` 并登记清单。

## 5. OCR 区域标定

- 区域＝目标文字的外接矩形，四边各留 2~4px 余量。
- 写进 `WxOcrTasks` 后，用 `wxocr.ps1 -Img <图> -Task <name>` 离线验证：能读出目标文字才算成。
- 读不到先放宽区域或调 `f`（放大倍数），**不要改判据语义**。
- 关键词命中规则（含字、最少命中数）写在任务表里，文档只写「怎么看、怎么用」。

## 6. 一次性脚本

- 不往包内塞；放 `开发与冒烟测试/脚本/`，命名 `<用途>-<日期>.ps1`。
- 落盘先过 `devbom.ps1 -Path <文件>`，PASS 才准执行。
- 能用现成工具（`wxwhitebox` / `wxocr` / `wxbtnsig` / `wxrgbcol`）解决的不新写——同一判据只许一个出处。

## 7. 反例

- 拿 `Read` 显示的缩放图量坐标（事件 19）。
- 一次连点多个按钮，出问题分不清是谁的锅。
- 点击不中直接连点，不看画面。
- bbox 贴着扫描区域边界还照用。
- 把标定读数、样本量写进包内文档（这些属开发档案）。
