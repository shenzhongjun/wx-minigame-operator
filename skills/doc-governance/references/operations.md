# 文档治理操作细则

> 本文件只放例外、坑和工具边界；规则与主档定义一律看 `../SKILL.md`，本文件不复述。

## 1. 两套体系

| 位置 | 路径 | 规则唯一真相 |
|---|---|---|
| 包外仓（项目根） | `C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator` | `skills/doc-governance/SKILL.md`（仓根 `README.md` 只做导航） |
| 包内专家包 | `C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator` | 包内治理规则在主档 §5；包内自身规则内聚于 SKILL.md 与 agent 文件 |

动谁读谁那份规范。更细的差别与易错点见 `two-tracks.md`。

## 2. 脚本细节

### `docnew.ps1`

- `-Type` 白名单：`交接`、`代码审查`、`方案`、`接口契约`（留痕已移交操作员，开发侧不再新建）。
- 自动算日期、拼前缀、落目录、填头注；重名报错，不覆盖。
- 默认只预览，加 `-Create` 才落盘。
- 新建方案自动带 `未落地`。

### `doccheck.ps1`

检查根目录散文件、事件记录命名/日期/方案状态、活文档误带日期、相对路径断链、事件记录缺头注、运行截图超 5 天、图片无中文命名。输出 `文件 | 问题 | 建议`，退出码 1 表示有违规。

- 超期截图的整改工具是 `冒烟测试/脚本/wxshotclean.ps1`；默认只列清单，`-Apply` 才删。
- 已知不一致：doccheck 可能报某些被引用标定素材“超期”，而 wxshotclean 会因引用保护跳过。不要硬删，报用户裁决是否迁入 `回归图片/`。

### `docrefs.ps1`

扫描 `开发文档/`、`归档/`、`冒烟测试/`、仓根 `*.md`，以及工作区 `.workbuddy/memory/MEMORY.md`（不含日期日志、不含 `backup/`）。默认只扫描，用户确认后才 `-Apply`。

它是子串匹配，可能误报；执行替换前必须人工分辨清单。

### 包内体检

包内文档校验用 `skills/wx-dev/scripts/wxdoclint.ps1`（2026-11-19 自包内迁入），检查 SKILL.md 行数、references 路由完整性和坐标泄漏。包内文档增删还要同步主档 §5 的文件分工表。

`wxdoclint` 只管结构和路由，不检查包内文件命名。

## 3. 编码与执行

| 场景 | 规则 |
|---|---|
| `.ps1` | BOM+Parser 双校验归 `wx-dev` 技能；用 `devbom.ps1` 出结论 |
| `.md` | UTF-8 无 BOM |
| 跑 `.ps1` | 一律 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File <绝对路径>` |
| 删除 | 优先系统回收站；回收站对中文路径可能失败且不删除。批量清理必须先列清单确认范围 |

## 4. 已知边界

- `doccheck` 不查 `归档/` 和 `backup/`；归档允许旧命名和旧链接。
- 头注检查只对 2026-11-03 起的新文件生效，存量文档不追溯。
- 有些脚本故意引用不存在的文件测容错，报断链不等于必须修。
- 包外 `doccheck` 跳过 `packages/`；包内问题用 `wxdoclint` 和主档 §5。
- `doccheck` 跳过 `.trae/`（代理计划/工作目录，里面允许引用尚未创建的文件）。

## 5. 记忆边界

已沉淀进档案的事实严禁再写记忆。只有两类例外：档案路径指针变化；出现档案里还没有的活跃短期状态。日常任务流水不写日期日志。
