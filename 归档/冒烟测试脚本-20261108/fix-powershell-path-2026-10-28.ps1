# fix-powershell-path-2026-10-28.ps1 - 包内脚本裸 powershell 子进程批改绝对路径（字节级，BOM/中文不动）
# 规则：& powershell -NoProfile -> & "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile
#       & powershell @ocrArgs -> 同理
$dir = 'C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
$psExe = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
$old1 = [System.Text.Encoding]::ASCII.GetBytes('& powershell -NoProfile')
$new1 = [System.Text.Encoding]::ASCII.GetBytes(('& "' + $psExe + '" -NoProfile'))
$old2 = [System.Text.Encoding]::ASCII.GetBytes('& powershell @ocrArgs')
$new2 = [System.Text.Encoding]::ASCII.GetBytes(('& "' + $psExe + '" @ocrArgs'))

function Replace-Bytes([byte[]]$b, [byte[]]$o, [byte[]]$n, [ref]$hits) {
    $out = New-Object System.Collections.Generic.List[byte]
    $L = $o.Length; $i = 0
    while ($i -lt $b.Length) {
        if ($i + $L -le $b.Length) {
            $m = $true
            for ($k = 0; $k -lt $L; $k++) { if ($b[$i + $k] -ne $o[$k]) { $m = $false; break } }
            if ($m) { $out.AddRange($n); $hits.Value++; $i += $L; continue }
        }
        $out.Add($b[$i]); $i++
    }
    return $out.ToArray()
}

$changed = @()
Get-ChildItem -Path $dir -Filter *.ps1 | ForEach-Object {
    $f = $_.FullName
    $b = [System.IO.File]::ReadAllBytes($f)
    $h1 = 0; $h2 = 0
    $c = Replace-Bytes $b $old1 $new1 ([ref]$h1)
    $c = Replace-Bytes $c $old2 $new2 ([ref]$h2)
    if ($h1 + $h2 -gt 0) {
        [System.IO.File]::WriteAllBytes($f, $c)
        $changed += $f
        Write-Host ("FIXED {0}  noprofile={1} ocrargs={2}" -f $_.Name, $h1, $h2)
    }
}
Write-Host ("CHANGED_FILES=" + $changed.Count)
foreach ($f in $changed) {
    $errs = $null
    [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$errs) | Out-Null
    $bb = [System.IO.File]::ReadAllBytes($f)
    $bom = ($bb[0] -eq 0xEF -and $bb[1] -eq 0xBB -and $bb[2] -eq 0xBF)
    Write-Host ("CHECK {0}  BOM={1}  ParserErrors={2}" -f (Split-Path $f -Leaf), $bom, $errs.Count)
}
