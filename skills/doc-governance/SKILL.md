---
name: doc-governance
description: wx-minigame-operator 项目的文档治理技能。新建、命名、移动、改名、体检、归档 Markdown 文档，或判断内容归属、查断链、同步引用时使用。触发词：文档体检、文档治理、这份文档放哪、文档归哪、文档改名、归档、查断链。
---

# 文档治理速查

> v1.2（2026-11-07）：轻量版。只保留每次必做步骤；例外、坑和详细边界见 `references/operations.md`。

## 0. 只读启动卡

1. 项目根：`C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator`。
2. 规则入口：包外看项目根 `README.md`；包内治理规则看主档 §12。
3. 第一次动手前跑 `scripts/doccheck.ps1`，把基线违规数告诉用户。
4. 两套体系区别先查 `references/two-tracks.md`；不要凭记忆补规则。

## 1. 三问定位

1. 活文档还是事件记录？活文档固定名、就地更新；事件记录带日期、写完冻结。
2. 包内还是包外？机器执行规则进包内；设计、验证、历史进包外。
3. 谁读？读者决定详细程度。

三问答不出 → 停下问用户。

## 2. 优先用脚本

脚本路径一律用 `Join-Path $PSScriptRoot 'scripts\<脚本名>'` 拼，不猜当前目录。

```powershell
# 新建；默认预览，加 -Create 才落盘
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\docnew.ps1 -Type 留痕 -Topic "主题" -Source 操作员

# 改名/移动：先只扫引用，用户确认后才 -Apply
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\docrefs.ps1 -Pattern "旧文件名"
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\docrefs.ps1 -Pattern "旧文件名" -Replace "新文件名" -Apply

# 体检；0 违规是唯一验收标准
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\doccheck.ps1
```

## 3. 标准动作

- **新建**：三问定位 → `docnew` 预览 → 用户确认 → `-Create` → `doccheck`。
- **改名/移动**：`docrefs` 扫引用 → 清单给用户 → `git mv` → `docrefs -Apply` → `doccheck`。
- **归档**：仍有内容在指导行为就不归档；归档只迁位置，不改正文。
- **体检**：违规当场改，不攒账。

## 4. 红线

1. 规则只指向、不复述；发现两处“唯一真相”就停手报用户。
2. 没有引用扫描结果，不改名、不移动。
3. 只归档不删除。
4. 本技能不改代码、不改脚本功能；发现脚本问题只报告。
5. 已沉淀进档案的事实不写记忆；记忆只留路径变化和活跃短期状态。

## 5. 汇报格式

先给结论，再给文件级结果；路径相对项目根；违规按 `文件 | 问题 | 建议`；需要用户裁决的事项集中列在最后。
