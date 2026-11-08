# verify-closure-scope-20261101.ps1
# Purpose: confirm whether "scriptblock.GetNewClosure()" loses functions that were
#          dot-sourced into the SCRIPT scope (the suspected wxgrind P5 regression cause).
# Must be RUN AS A FILE (script scope). Running via -Command puts dot-sourced
# functions into global scope and therefore CANNOT reproduce the bug.
# Exit: 0 = hypothesis confirmed (closure cannot see script-scope functions)

$sk = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"

. (Join-Path $sk '_wxcommon.ps1') 2>$null
. (Join-Path $sk '_wxcore.ps1')   2>$null

function Test-WithClosure {
    $sb = { if (Get-Command Invoke-WxProbeHeal -ErrorAction SilentlyContinue) { 'FOUND' } else { 'MISSING' } }.GetNewClosure()
    return (& $sb)
}

function Test-NoClosure {
    $sb = { if (Get-Command Invoke-WxProbeHeal -ErrorAction SilentlyContinue) { 'FOUND' } else { 'MISSING' } }
    return (& $sb)
}

$probeFn = (Get-Command Invoke-WxProbe -ErrorAction SilentlyContinue) -ne $null
$healFn  = (Get-Command Invoke-WxProbeHeal -ErrorAction SilentlyContinue) -ne $null
$with    = Test-WithClosure
$without = Test-NoClosure

"RESULT probeDefined=$probeFn healDefined=$healFn withClosure=$with withoutClosure=$without"
if ($with -eq 'MISSING' -and $without -eq 'FOUND') {
    "VERDICT=CONFIRMED (GetNewClosure loses script-scope functions)"
    exit 0
}
if ($with -eq 'FOUND') {
    "VERDICT=REFUTED (closure sees the function; look elsewhere)"
    exit 1
}
"VERDICT=INCONCLUSIVE"
exit 2
