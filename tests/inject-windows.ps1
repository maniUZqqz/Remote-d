# tests/inject-windows.ps1 - «تزریقِ خطا» در حالتِ dryrun: برای هر کدِ خطای فهرست (windows/errors.json) آن خطا را به فایلِ پرشده (Setup یا Controller) تزریق می‌کند
# (PCR_INJECT=PCR-E005 ...) و می‌سنجد که پیامِ فارسیِ درست (کد + عنوان + «چه نصب شود» + برچسبِ «درستش کن») چاپ می‌شود، و برای تعمیرهای «خودکار»
# خطِ «[fix] <شناسه>» هم دیده می‌شود. هیچ چیز نصب/عوض نمی‌شود (dryrun)؛ هیچ پنجره‌ای باز نمی‌شود (در dryrun پنجره‌ها فقط چاپ می‌شوند).
# استفاده:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\inject-windows.ps1 -Bat work\PC-Remote-Setup.bat -Work work -Area setup [-Only PCR-E005,PCR-E009]
param([Parameter(Mandatory = $true)][string]$Bat, [Parameter(Mandatory = $true)][string]$Work, [string]$Area = 'setup', [string[]]$Only = @())
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8        # خروجیِ فارسیِ فایلِ آزمایشی درست خوانده شود
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$catalog = (Get-Content -LiteralPath (Join-Path $repo 'windows\errors.json') -Raw -Encoding UTF8 | ConvertFrom-Json).errors
New-Item -ItemType Directory -Force -Path (Join-Path $Work 'inject') | Out-Null
$env:PCR_MOCK_NET = 'ok'; $env:PCR_NO_SLEEP = '1'; $env:PCR_LOG_DIR = (Join-Path $Work 'logs')
Remove-Item Env:\PCR_SHOT_DIR -ErrorAction SilentlyContinue
$ok = 0; $bad = 0

# یک اجرا: PCR_INJECT = $inject، آرگومان‌ها + dryrun (و متغیرهای محیطیِ اضافه)؛ خروجیِ کامل را برمی‌گرداند (و در Work\inject\NAME.txt می‌گذارد).
function Run-One($inject, $argLine, $name, $extraEnv) {
    $env:PCR_INJECT = $inject
    $env:PCR_CTL_HOME = (Join-Path $Work 'ctlhome'); $env:PCR_HOME = (Join-Path $Work 'home')           # پوشه‌های داده‌ٔ آزمایشی (حالتِ واقعیِ این رایانه خوانده نمی‌شود)
    foreach ($n in @('PCR_MOCK_PROBE', 'PCR_MOCK_PUBLIC_IP')) { Remove-Item ('Env:\' + $n) -ErrorAction SilentlyContinue }
    if ($extraEnv) { foreach ($k in $extraEnv.Keys) { Set-Item ('Env:\' + $k) $extraEnv[$k] } }
    $out = (& $Bat ($argLine -split ' ') 'dryrun' 'nogui' 2>&1 | Out-String)
    [IO.File]::WriteAllText((Join-Path (Join-Path $Work 'inject') ($name + '.txt')), $out, (New-Object Text.UTF8Encoding $false))
    return $out
}

# یک بررسی: نتیجه را چاپ و می‌شمارد.
function Check($name, $cond, $info) {
    if ($cond) { Write-Host ('PASS ' + $name); $script:ok++ } else { Write-Host ('FAIL ' + $name + '  ' + $info); $script:bad++ }
}

$argsFor = if ($Area -eq 'controller') { 'list' } else { 'setup' }
# بعضی کدها فقط در مسیرِ خاصی دیده می‌شوند: آرگومان/محیطِ اختصاصی
$extra = @{ 'PCR-E040' = @{ args = 'setup direct=auto'; env = @{ PCR_MOCK_PROBE = 'reachable' } } }
foreach ($e in ($catalog | Where-Object { $_.area -eq $Area })) {
    $code = [string]$e.code
    if ($Only.Count -gt 0 -and $Only -notcontains $code) { continue }
    if ($code -in @('PCR-E041', 'PCR-E108', 'PCR-E114')) { continue }       # این‌ها بی‌تزریق و طبیعی دیده می‌شوند (جداگانه سنجیده می‌شوند)
    if ($code -in @('PCR-E090', 'PCR-E190')) { continue }       # ناشناخته: جداگانه با UNKNOWN
    $ea = $(if ($extra.ContainsKey($code)) { $extra[$code].args } else { $argsFor }); $ee = $(if ($extra.ContainsKey($code)) { $extra[$code].env } else { $null })
    $out = Run-One $code $ea $code $ee
    $has = $out.Contains($code) -and $out.Contains([string]$e.title)
    Check ($code + ' shows its code and Persian title') $has ('title: ' + $e.title)
    if ($e.install_text) { Check ($code + ' says what to install') ($out.Contains([string]$e.install_text)) '' }
    if ($e.fix_label) { Check ($code + ' offers the «fix it» action') ($out.Contains([string]$e.fix_label)) '' }
    if ($e.fix -and $e.fix -ne 'retry' -and $e.auto -and $e.severity -ne 'info') { Check ($code + ' runs its automatic fix [' + $e.fix + ']') ($out -match ('\[fix\] ' + [regex]::Escape([string]$e.fix))) '' }
    Check ($code + ' is not reported as an unknown error') (-not ($out -match 'PCR-E090' -and $code -ne 'PCR-E090')) 'PCR-E090 appeared'
}
if ($Only.Count -eq 0 -or $Only -contains 'UNKNOWN') {
    $unk = if ($Area -eq 'controller') { 'PCR-E190' } else { 'PCR-E090' }
    $out = Run-One 'UNKNOWN' $argsFor 'UNKNOWN' $null
    Check ('an unknown failure shows ' + $unk + ' + the step + the raw message + the log path') ($out.Contains($unk) -and $out.Contains('0x80004005') -and ($out -match 'step:') -and ($out -match 'لاگ|log')) ''
}
if ($Area -eq 'setup' -and ($Only.Count -eq 0 -or $Only -contains 'IP')) {
    $out = Run-One '' 'setup' 'IP-blocked' $null
    Check 'IP detection (behind NAT): the Persian PCR-E041 note and the tunnel/relay explanation' ($out.Contains('PCR-E041') -and $out.Contains('reachable from outside: no') -and $out.Contains('پشتِ مودم')) ''
    $out = Run-One '' 'setup' 'IP-reachable-ask' @{ PCR_MOCK_PROBE = 'reachable' }
    Check 'IP detection (reachable): says so, keeps the direct mode OFF unless the owner agrees' ($out.Contains('reachable from outside: yes') -and $out.Contains('the direct mode stays off')) ''
    $out = Run-One '' 'setup direct=auto' 'IP-reachable-auto' @{ PCR_MOCK_PROBE = 'reachable' }
    Check 'IP detection (reachable + direct=auto): the direct mode is configured (sshd port, firewall only from the server, RustDesk direct)' ($out.Contains('ListenAddress 0.0.0.0:2222') -and ($out -match 'inbound TCP 2222 only from 203\.0\.113\.10')) ''
    $out = Run-One '' 'setup' 'IP-temp-listener' @{ PCR_MOCK_PROBE = 'reachable' }
    Check 'IP detection: only a short temporary listener is used (nothing stays open)' ($out -match 'temporary listener on TCP \d+ for at most 25 s') ''
    $out = Run-One '' 'setup' 'happy' $null
    Check 'a clean run ends with a Persian summary and the self-repair agent installed' ($out -match 'PCR-RESULT: (ok|partial)' -and $out.Contains('[summary]') -and $out.Contains('تعمیرِ خودکار فعال است')) ''
    $out = Run-One '' 'health' 'agent-health' $null
    Check 'the self-repair agent (health) runs all checks and reports to the server' ($out.Contains('[health] sshd') -and $out.Contains('[health] tunnel') -and ($out -match 'node channel.*health')) ''
}
if ($Area -eq 'controller' -and ($Only.Count -eq 0 -or $Only -contains 'PCR-E114')) {
    $rdcfg = Join-Path $Work 'rdcfg-empty'; New-Item -ItemType Directory -Force -Path $rdcfg | Out-Null
    $out = Run-One '' 'list' 'RD-peer' @{ PCR_RD_CFG_DIR = $rdcfg }
    Check 'the screen button without our server in RustDesk: only a peer file (RustDesk2.toml untouched) + the PCR-E114 hint' ($out -match 'create/update ONLY the peer file' -and $out.Contains('PCR-E114') -and $out.Contains('Key mismatch')) ''
    Check 'the «RustDesk ِ من ← سرورِ ما» action merges only 4 options and backs up' ($out -match 'merge ONLY these 4 options into \[options\]') ''
}
Write-Host ('RESULT: ' + $ok + ' passed, ' + $bad + ' failed')
if ($bad) { exit 1 }
