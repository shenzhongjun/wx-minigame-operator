# 写码坑速查（coding-pitfalls）

> 自包内 `run-environment-pitfalls.md` §2 与包内 `SKILL.md` 脚本清单迁入（2026-11-07，方案-文档单一归属整改）。这些是「怎么写 .ps1」的坑，只给开发侧看；操作员侧只留铁律提醒，不带做法。

## 编码与语法（PS 5.1）

- **BOM+Parser 双校验**：工具 `scripts/devbom.ps1`（单件 `-Path` / 全仓 / `-FixBom`）。原理：无 BOM → PS5.1 按 GBK 误读，中文注释后代码行被吞 + 中文路径乱码，**静默不报错**（事件22）。
- **补 BOM**：`devbom.ps1 -Path <文件> -FixBom` 字节级前插；**严禁 `Get-Content -Raw` 回写**（ANSI 读固化乱码）。
- `&&` / `||` 链式不可用（解析错误）→ `A; if ($?) { B }`。
- `&*>` 全量重定向不可用（v1.1.10 冒烟实证）→ 分开 `>` 与 `2>&1`，或 `*>` 用于 -Command 内层。
- **布尔返回函数的日志必须 Write-Host**：裸字符串输出会成为函数返回值的一部分，被 `if (-not fn)` 这类调用按返回值吞掉，失败分支被废（charswitch 冒烟教训）。

## 性能基线（自包内 SKILL.md 脚本清单迁入）

- `wxclick` 薄壳化后单次 1.5s→0.9s（主体并入 `_wxcore.Invoke-WxClick`）。
- **OCR 引擎进程内缓存：单次 3s→0.25s**（原实现每次子进程重建 OcrEngine 加载中文模型约 2s）。改回每次重建 = 重大性能退化，审查按 B-09 报。
