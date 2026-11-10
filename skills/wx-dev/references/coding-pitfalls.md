# 写码坑速查（coding-pitfalls）

> 只记 PowerShell 5.1 的编码、语法和输出坑，给开发侧排错用。

## 编码与语法

- **BOM + Parser 双校验**：用 `skills/wx-dev/scripts/devbom.ps1`，单文件传 `-Path`，需要修 BOM 时加 `-FixBom`。无 BOM 时，PS 5.1 可能按 GBK 误读 UTF-8，造成中文乱码、代码解析异常。
- **补 BOM**：用 `devbom.ps1 -Path <文件> -FixBom` 做字节级处理；不要用 `Get-Content -Raw` 读后回写，以免把误读后的乱码固化。
- `&&` / `||` 不能直接用于 PS 5.1 的命令链，改成 `A; if ($?) { B }`。
- `&*>` 不是可用的全量重定向写法。分开写 `>` 与 `2>&1`，或在 `-Command` 内层使用 `*>`。
- **布尔返回函数的日志必须用 `Write-Host`**：裸字符串也会成为函数返回值，可能让调用方收到一串对象，而不是预期的布尔值。
