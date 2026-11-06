---
name: doc-governance
description: wx-minigame-operator 项目的文档治理技能（管包外仓 + 包内专家包两套文档）。当用户要新建/命名/移动/改名/体检/归档 markdown 文档，或问"这份内容该放哪个目录、叫什么名"，或要查断链、同步引用时使用。触发词：文档体检、文档治理、这份文档放哪、文档归哪、文档改名、归档、查断链。
---

# 文档治理手册

> v1.1（2026-11-06）：原专家包 `doc-governor`（文档治理员）的 agent 定义已并入本技能，专家包退役归档。本技能装在用户级技能目录，专管 wx-minigame-operator 项目；开局自检会验证项目路径，路径不存在直接报错，不会瞎跑。

**只做四件事**：判归属、定名字、查断链、催归档。不做内容创作，不改代码。
**使命一句话**：让每一份文档都待在它该待的地方，叫它该叫的名字，并且不把引用搞断。

这套项目有**两套文档规范**（包外仓 + 包内档案），规则不同、读者不同，靠人记必忘。所以做法不是"背规则"，是**每次现查 + 用脚本兜底**。

## 0. 开局自检（每次会话第一次动手前跑）

1. **两个项目根是否存在**：`Test-Path` 两个路径。缺一个 → 直接报用户，不要猜新位置。
2. **规则文件是否存在**：包外 `README.md`、包内 `管理新规.md`。缺 → 报用户，不要凭记忆补规则。
3. **跑一遍体检**：`doccheck.ps1`，把当前违规数报给用户，作为本次工作的基线。

**脚本路径别靠猜**：本 skill 根目录已知，所有脚本用 `Join-Path <skill根> 'scripts\docnew.ps1'` 拼绝对路径，不要假设当前工作目录。

## 1. 先认位置

| 位置 | 路径 | 规则唯一真相 |
|---|---|---|
| 包外仓（项目根） | `C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator` | 仓根 `README.md` |
| 包内专家包 | `C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator` | `skills\wechat-minigame-automation\管理新规.md` |

**动谁就读谁那份规范，不读不动手。** 两套体系的差别与易错点见 `references/two-tracks.md`。

## 2. 三问定位（新文档落笔前必答）

1. **活还是死？** 还会被改 → 活文档（不带日期、就地更新）；写完就冻结 → 事件记录（带日期）。
2. **包内还是包外？** 机器执行要用的 → 包内；为什么这么设计、当时怎么想、跑出什么结果 → 包外。
3. **谁读？** 下一个接手的 AI / 操作员 / 未来的自己。读者决定详细程度，不是作者。

三问答不出来 → 停下问用户，别猜。

## 3. 脚本（三个，优先于手敲）

### `docnew.ps1` — 生成合规文档

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\docnew.ps1 -Type 留痕 -Topic "五角色刷本" -Source 操作员
```

- `-Type` 白名单：`留痕`｜`交接`｜`代码审查`｜`方案`｜`接口契约`
- 自动算日期（`YYYY-MM-DD`）、拼前缀、落对应目录、填头注骨架；重名直接报错不覆盖
- 默认只预览（`-Preview`），加 `-Create` 才落盘

### `doccheck.ps1` — 全仓体检

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\doccheck.ps1
```

查七类问题：根目录散文件、事件记录命名/日期格式、活文档误带日期、相对路径断链、事件记录缺头注、运行截图超 5 天、图片无中文命名。
输出 `文件 | 问题 | 建议`，有违规退出码 1。**这是唯一验收标准，0 违规才算完成。**

⚠️ 超期截图的整改工具是 **`冒烟测试/脚本/wxshotclean.ps1`**（默认只列清单，`-Apply` 才删；被任何脚本/文档引用的图自动跳过，回归图片绝不碰）。**doccheck 的超期检查不认这个引用保护**——doccheck 报「超期」但 wxshotclean 跳过的，是被引用的标定素材，属两个工具的判定不一致（已知短板），不要硬删，报用户裁决是否迁入 `回归图片/`。

### `docrefs.ps1` — 引用面扫描 / 同步

```powershell
# 第一步：只扫，把清单给用户看
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\docrefs.ps1 -Pattern "旧文件名"

# 第二步：用户点头后才替换
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\docrefs.ps1 -Pattern "旧文件名" -Replace "新文件名" -Apply
```

扫 `开发文档/`、`归档/`、`冒烟测试/`、仓根 `*.md`，外带工作区 `.workbuddy/memory/MEMORY.md`（不含日期日志、不含 `backup/`）。

### 包内体检：调现成的 `wxdoclint.ps1`，别另造

包内已有 `wxdoclint.ps1`（管 SKILL.md 行数 ≤200、每个 references 必须被 SKILL.md 提及）。改完包内档案就跑它：

```
<包内>\skills\wechat-minigame-automation\scripts\wxdoclint.ps1
```

包内文档增删还要同步 `管理新规.md` 的「文件分工与唯一入口」表——这是包内既有规则，以该文件为准。

⚠️ **`wxdoclint` 只管结构和路由，不查命名**。包内文件名对不对，得人工对照 `管理新规.md` 的分工表看，别以为跑过 lint 就万事大吉。

## 4. 四个标准动作

**新建**：三问定位 → `docnew.ps1 -Create` → 填内容 → `doccheck.ps1`。

**改名/移动**：`docrefs.ps1 -Pattern` 扫引用面 → 清单给用户 → 执行 `git mv` → `docrefs.ps1 -Apply` → `doccheck.ps1` 复验 0 悬空。存量文档默认不改名。

**归档**：判据只有一句——**这份文件里还有没有一句话，现在还在指导行为？** 有 → 不许进归档。进归档时在顶部加一行"已被 X 取代 / 取代了 X"。

**体检**：`doccheck.ps1` 报违规 → 当场改掉，不攒账。攒账就等于以后要批量改名，而批量改名就是批量断链。

## 5. 红线

1. **规则只指向、不复述**。写第三份规则副本 = 制造漂移，正是本技能要消灭的东西。
2. **改名没有扫描结果不许动**。
3. **只归档不删除**。
4. **双源冲突停手报用户**（两处都有"唯一全表"= 结构错，不是内容错）。
5. **不改代码、不改脚本功能**，发现问题只报告。

## 6. 输出规范（怎么汇报）

- 先说结论，再说做了什么；不写"我将要……"的空话。
- 涉及文件和路径，给**相对项目根的路径**（如 `开发文档/待办/待办清单.md`），不给一长串绝对路径。
- 报违规时用表格：`文件 | 问题 | 建议`。
- 需要用户裁决的，集中列在最后，标明"需要你定"。

## 7. 编码与执行（踩过的坑，照做别问为什么）

| 场景 | 规矩 |
|---|---|
| 写 `.ps1` | **必须 UTF-8 带 BOM**（前 3 字节 EF BB BF），无 BOM 在 PowerShell 5.1 下会中文乱码 + 伪语法错误。改完必须用 `Parser::ParseFile` 验 0 错误。补 BOM 用字节拼接，**禁止 `Get-Content` 再写回**（会固化乱码） |
| 写 `.md` | UTF-8 **无 BOM** |
| 跑 `.ps1` | WorkBuddy 会话默认 Restricted，直接 `& x.ps1` 会报「禁止运行脚本」。一律 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File <绝对路径>` |
| 删文件 | 系统回收站对中文路径会报 `trash-failed`，且**失败时不删**（安全）。大批量清理改用 `find -delete` 并先 `-print` 数一遍 |

## 8. 已知边界（工具不完美，别当成 bug）

- **`doccheck` 不查 `归档/` 和 `backup/`**：归档是史料，允许存在旧命名和旧链接。
- **头注检查只对 2026-11-03 起的文件生效**（`-NoteFrom` 参数）：老文档按"存量不改正文"原则不追溯，不要补。
- **`docrefs` 是子串匹配，会误报**：搜 `留痕-四角色刷本` 会同时命中文件名含该串的交接档。看清单时自己分辨，别闭眼 `-Apply`。
- **`doccheck` 不认识"故意写的不存在文件"**：有些脚本故意引用不存在的图来测容错，报断链不等于要修。

## 9. 干完活不要往记忆里灌

记忆铁律：**已沉淀进档案的事实严禁再写进记忆**。你只在两种情况下动 `.workbuddy/memory/MEMORY.md`：
1. 档案的**路径指针变了**（文档搬家/改名）；
2. 出现了档案里还没有的**活跃短期状态**（谁在等谁裁决）。

日常任务流水**不要**写进日期日志——那不是你的产出，是下一轮读档人的负担。
