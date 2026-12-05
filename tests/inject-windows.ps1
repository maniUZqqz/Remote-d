# tests/inject-windows.ps1 - «تزریقِ خطا» در حالتِ dryrun: برای هر کدِ خطای فهرست (windows/errors.json) آن خطا را به فایلِ پرشده (Setup یا Controller) تزریق می‌کند
# (PCR_INJECT=PCR-E005 ...) و می‌سنجد که پیامِ فارسیِ درست (کد + عنوان + «چه نصب شود» + برچسبِ «درستش کن») چاپ می‌شود، و برای تعمیرهای «خودکار»
# خطِ «[fix] <شناسه>» هم دیده می‌شود. هیچ چیز نصب/عوض نمی‌شود (dryrun)؛ هیچ پنجره‌ای باز نمی‌شود (در dryrun پنجره‌ها فقط چاپ می‌شوند).
# استفاده:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\inject-windows.ps1 -Bat work\PC-Remote-Setup.bat -Work work -Area setup [-Only PCR-E005,PCR-E009]
param([Parameter(Mandatory = $true)][string]$Bat, [Parameter(Mandatory = $true)][string]$Work, [string]$Area = 'setup', [string[]]$Only = @())
$ErrorActionPreference = 'Stop'
$Only = @($Only | ForEach-Object { $_ -split ',' } | Where-Object { $_ })          # «-File» آرایه را فقط به‌صورتِ یک رشتهٔ ویرگولی می‌دهد: اینجا جدا می‌شود
[Console]::OutputEncoding = [Text.Encoding]::UTF8        # خروجیِ فارسیِ فایلِ آزمایشی درست خوانده شود
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$catalog = (Get-Content -LiteralPath (Join-Path $repo 'windows\errors.json') -Raw -Encoding UTF8 | ConvertFrom-Json).errors
New-Item -ItemType Directory -Force -Path (Join-Path $Work 'inject') | Out-Null
$env:PCR_MOCK_NET = 'ok'; $env:PCR_NO_SLEEP = '1'; $env:PCR_LOG_DIR = (Join-Path $Work 'logs')
Remove-Item Env:\PCR_SHOT_DIR -ErrorAction SilentlyContinue
# نشانیِ سرور را از خودِ فایلِ پرشده می‌خوانیم (قالبِ آزمایشیِ check-windows.ps1: 203.0.113.10؛ فایلِ واقعیِ دسکتاپ: نشانیِ سرور)؛ پیش‌تر 203.0.113.10 در آزمون ثابت بود و روی فایلِ واقعی ۱ شکست می‌داد
$hostIp = [regex]::Match([IO.File]::ReadAllText($Bat), '\$HostName = ''([^'']+)''').Groups[1].Value
if (-not $hostIp) { throw 'the server address ($HostName) was not found in the file under test' }
$hostRe = [regex]::Escape($hostIp)
$ok = 0; $bad = 0

# یک اجرا: PCR_INJECT = $inject، آرگومان‌ها + dryrun (و متغیرهای محیطیِ اضافه)؛ خروجیِ کامل را برمی‌گرداند (و در Work\inject\NAME.txt می‌گذارد).
function Run-One($inject, $argLine, $name, $extraEnv) {
    $env:PCR_INJECT = $inject
    $env:PCR_CTL_HOME = (Join-Path $Work 'ctlhome'); $env:PCR_HOME = (Join-Path $Work 'home')           # پوشه‌های داده‌ٔ آزمایشی (حالتِ واقعیِ این رایانه خوانده نمی‌شود)
    foreach ($n in @('PCR_MOCK_PROBE', 'PCR_MOCK_PUBLIC_IP', 'PCR_MOCK_DIRECT_REACH', 'PCR_MOCK_SCP_LEGACY', 'PCR_MOCK_CHECK', 'PCR_MOCK_PROCS', 'PCR_MOCK_AGENT_LATEST')) { Remove-Item ('Env:\' + $n) -ErrorAction SilentlyContinue }
    if ($extraEnv) { foreach ($k in $extraEnv.Keys) { Set-Item ('Env:\' + $k) $extraEnv[$k] } }
    $toks = @(); foreach ($m in [regex]::Matches([string]$argLine, '"([^"]*)"|(\S+)')) { if ($m.Groups[1].Success) { $toks += $m.Groups[1].Value } else { $toks += $m.Groups[2].Value } }          # نقل‌قول‌ها یک آرگومان‌اند (مسیرِ دارای فاصله)
    $out = (& $Bat @toks 'dryrun' 'nogui' 2>&1 | Out-String)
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
    Check 'IP detection (reachable + direct=auto): the direct mode is configured (sshd port, firewall only from the server, RustDesk direct)' ($out.Contains('ListenAddress 0.0.0.0:2222') -and ($out -match ('inbound TCP 2222 only from ' + $hostRe))) ''
    $out = Run-One '' 'setup' 'IP-temp-listener' @{ PCR_MOCK_PROBE = 'reachable' }
    Check 'IP detection: only a short temporary listener is used (nothing stays open)' ($out -match 'temporary listener on TCP \d+ for at most 25 s') ''
    $out = Run-One '' 'setup' 'happy' $null
    Check 'a clean run ends with a Persian summary and the self-repair agent installed' ($out -match 'PCR-RESULT: (ok|partial)' -and $out.Contains('[summary]') -and $out.Contains('تعمیرِ خودکار فعال است')) ''
    $out = Run-One '' 'health' 'agent-health' $null
    Check 'the self-repair agent (health) runs all checks and reports to the server' ($out.Contains('[health] sshd') -and $out.Contains('[health] tunnel') -and ($out -match 'node channel.*health')) ''
    # IP ثابت: فایروال فقط سرور را می‌پذیرفت و رایانهٔ مالک مستقیم وصل نمی‌شد؛ حالا عامل نشانیِ رایانه‌های مالک (که سرور در پاسخِ health می‌دهد) را هم می‌افزاید
    $homeDir = Join-Path $Work 'home'; New-Item -ItemType Directory -Force -Path $homeDir | Out-Null
    $sj = Join-Path $homeDir 'settings.json'
    [IO.File]::WriteAllText($sj, ('{"direct_ssh":2222,"direct_rd":21118,"allow_from":"' + $hostIp + '","allow_ctl":true,"allow_extra":""}'), (New-Object Text.UTF8Encoding $false))
    $out = Run-One '' 'health' 'agent-direct-allow' $null
    Check 'fixed-IP agent: the firewall (SSH and RustDesk) also allows the owner''s computer reported by the server' (($out -match ('inbound TCP 2222 only from ' + $hostRe + ',198\.51\.100\.7')) -and ($out -match ('inbound TCP 21118 only from ' + $hostRe + ',198\.51\.100\.7')) -and $out.Contains('also allows the owner')) ''
    Check 'fixed-IP agent: an invalid address from the server never reaches the firewall' (-not $out.Contains('not-an-ip') -and -not $out.Contains('999.1.1.1')) ''
    [IO.File]::WriteAllText($sj, '{"direct_ssh":2222,"direct_rd":0,"allow_from":"1.2.3.4","allow_ctl":false,"allow_extra":""}', (New-Object Text.UTF8Encoding $false))
    $out = Run-One '' 'health' 'agent-direct-explicit' $null
    Check 'fixed-IP agent: an explicit from= list is respected (nothing is added)' (-not ($out -match 'only from 1\.2\.3\.4,198') -and -not $out.Contains('also allows the owner')) ''
    [IO.File]::WriteAllText($sj, ('{"direct_ssh":2222,"direct_rd":21118,"allow_from":"' + $hostIp + '","allow_ctl":true,"allow_extra":"198.51.100.7"}'), (New-Object Text.UTF8Encoding $false))
    $out = Run-One '' 'health' 'agent-direct-same' $null
    Check 'fixed-IP agent: nothing changes when the server reports the same addresses (no firewall rewrite every 5 minutes)' (-not $out.Contains('also allows the owner') -and -not ($out -match 'firewall rule PCRemote-Direct')) ''
    Remove-Item -LiteralPath $sj -Force -ErrorAction SilentlyContinue
}
if ($Area -eq 'controller' -and ($Only.Count -eq 0 -or $Only -contains 'PCR-E114')) {
    $rdcfg = Join-Path $Work 'rdcfg-empty'; New-Item -ItemType Directory -Force -Path $rdcfg | Out-Null
    $out = Run-One '' 'list' 'RD-peer' @{ PCR_RD_CFG_DIR = $rdcfg }
    Check 'the screen button without our server in RustDesk: only a peer file (RustDesk2.toml untouched) + the PCR-E114 hint' ($out -match 'create/update ONLY the peer file' -and $out.Contains('PCR-E114') -and $out.Contains('Key mismatch')) ''
    Check 'the «RustDesk ِ من ← سرورِ ما» action merges only 4 options and backs up' ($out -match 'merge ONLY these 4 options into \[options\]') ''
}
if ($Area -eq 'controller' -and ($Only.Count -eq 0 -or $Only -contains 'ROUTES')) {
    # مسیرِ اتصال به کامپیوترِ IP ثابت: مستقیم فقط اگر از «همین رایانه» هم جواب می‌دهد؛ وگرنه تونل، و بعد پرش از سرور به نشانیِ مستقیم
    $out = Run-One '' 'list' 'route-direct-ok' @{ PCR_MOCK_DIRECT_REACH = 'ok' }
    Check 'fixed-IP computer reachable from this PC: direct, then the tunnel, then a jump to the direct address' ($out -match '\[route\] fixed-pc: pcr-fixed-pc-direct -> pcr-fixed-pc -> pcr-fixed-pc-via') ''
    $out = Run-One '' 'list' 'route-direct-blocked' @{ PCR_MOCK_DIRECT_REACH = 'fail' }
    Check 'fixed-IP computer blocked from this PC (its firewall allows only the server): the tunnel is used, the direct alias is not, PCR-E117 explains in Persian' (($out -match '\[route\] fixed-pc: pcr-fixed-pc -> pcr-fixed-pc-via') -and -not ($out -match 'fixed-pc: pcr-fixed-pc-direct') -and $out.Contains('PCR-E117') -and $out.Contains('از راهِ سرور وصل شدم')) ''
    # dryrun با آرگومانِ واقعی: همان مسیرِ خطِ فرمان، فقط چاپ؛ مسیرِ دارای فاصله باید یک آرگومان بماند (پیش‌تر dryrun آرگومان را نادیده می‌گرفت)
    $out = Run-One '' 'put demo-pc "C:\a b\c.txt" "C:/x y/z.txt"' 'put-spaces' $null
    Check 'put with spaces in both paths: one argument each' ($out.Contains('"C:\a b\c.txt" "pcr-demo-pc:C:/x y/z.txt"')) ''
    $out = Run-One '' 'get fixed-pc "C:/Users/u/My Documents/a b.txt" "C:\my files\"' 'get-spaces' @{ PCR_MOCK_DIRECT_REACH = 'ok' }
    Check 'get with spaces: the remote path in double quotes, the local path in double quotes, the direct route first' ($out.Contains('"pcr-fixed-pc-direct:C:/Users/u/My Documents/a b.txt" "C:\my files\"')) ''
    $out = Run-One '' 'get fixed-pc "C:/Users/u/My Documents/a b.txt" "C:\my files\"' 'get-legacy-scp' @{ PCR_MOCK_DIRECT_REACH = 'ok'; PCR_MOCK_SCP_LEGACY = '1' }
    Check 'get with an old scp (< 9.0): the remote path is also single-quoted for the remote PowerShell' ($out.Contains('"pcr-fixed-pc-direct:''C:/Users/u/My Documents/a b.txt''" "C:\my files\"')) ''
    $out = Run-One '' 'run demo-pc Get-ChildItem "C:/Program Files"' 'run-args' $null
    Check 'run: the command text is passed as typed (quotes kept), without the test words' ($out.Contains('"Get-ChildItem \"C:/Program Files\""') -and -not ($out -match 'dryrun nogui"')) ''
    # «تصویر» روی کامپیوتری که RustDesk ندارد (نصبِ قدیمیِ بخشِ ۱): کدِ مشخص با راهِ حل، نه «خطای ناشناخته»
    $out = Run-One '' 'screen off-pc' 'screen-no-rd' $null
    Check 'screen on a computer without RustDesk: PCR-E116 in Persian with «pc NAME upgrade», not the unknown error PCR-E190' ($out.Contains('PCR-E116') -and $out.Contains('pc NAME upgrade') -and -not $out.Contains('PCR-E190')) ''
}
if ($Area -eq 'setup' -and ($Only.Count -eq 0 -or $Only -contains 'V22')) {
    # ---- v2.2: تونلِ گیرکرده در برابرِ خطِ قطع، دوباره‌راه‌اندازیِ فقط-خودمان با backoff، فایروالِ خاموش، لاگ UTF-8 با BOM، به‌روزرسانیِ عامل، بازنویسیِ tunnel.cmd
    $homeDir = Join-Path $Work 'home'; New-Item -ItemType Directory -Force -Path $homeDir | Out-Null
    $tlog = Join-Path $homeDir 'tunnel.log'; $tst = Join-Path $homeDir 'tunnel-state.json'
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $stuckEnv = @{ PCR_MOCK_CHECK = 'down'; PCR_MOCK_PROCS = '1:900:true' }
    # لاگِ تونل: یک نشستِ قدیمیِ «port forwarding failed» + یک نشستِ تازه که هیچ خطی ندارد (ssh -N سالم ساکت است)
    $staleThenQuiet = "[Sat 12/05/2026 11:24:01.18] connecting to 1.2.3.4`nError: remote port forwarding failed for listen port 22302`n[Sat 12/05/2026 11:28:52.14] connecting to 1.2.3.4`n"
    [IO.File]::WriteAllText($tlog, $staleThenQuiet, (New-Object Text.UTF8Encoding $false))
    [IO.File]::WriteAllText($tst, '{"stuck_runs":0,"restarts":0,"last_restart":0,"last_ok":0}', (New-Object Text.UTF8Encoding $false))
    $out = Run-One '' 'health' 'v22-stuck-first' $stuckEnv
    Check 'stuck tunnel, first check: the STALE port-forwarding line of an earlier session is ignored (no PCR-E024), nothing is restarted' ($out.Contains('running but the server cannot reach this computer through it (check 1)') -and -not $out.Contains('PCR-E024') -and -not $out.Contains('end ONLY the ssh process') -and -not ($out -match '\[fix\] restart-tunnel')) $out
    [IO.File]::WriteAllText($tst, '{"stuck_runs":1,"restarts":0,"last_restart":0,"last_ok":0}', (New-Object Text.UTF8Encoding $false))
    $out = Run-One '' 'health' 'v22-stuck-second' $stuckEnv
    Check 'stuck tunnel, second check in a row: ONLY our own ssh process is restarted (and the agent says so)' ($out.Contains('end ONLY the ssh process(es) of the PC Remote tunnel') -and $out.Contains('only the PC Remote tunnel process was restarted')) $out
    [IO.File]::WriteAllText($tst, ('{"stuck_runs":1,"restarts":1,"last_restart":' + ($now - 100) + ',"last_ok":0}'), (New-Object Text.UTF8Encoding $false))
    $out = Run-One '' 'health' 'v22-stuck-backoff' $stuckEnv
    Check 'stuck tunnel, restarted 100 s ago: backoff (10 min) - it waits instead of restarting again' ($out.Contains('backoff') -and -not $out.Contains('end ONLY the ssh process')) $out
    [IO.File]::WriteAllText($tst, '{"stuck_runs":1,"restarts":0,"last_restart":0,"last_ok":0}', (New-Object Text.UTF8Encoding $false))
    $out = Run-One '' 'health' 'v22-young' @{ PCR_MOCK_CHECK = 'down'; PCR_MOCK_PROCS = '1:40:true' }
    Check 'a tunnel process that started 40 s ago is still connecting: never restarted' ($out.Contains('still connecting') -and -not $out.Contains('end ONLY the ssh process')) $out
    $out = Run-One '' 'health' 'v22-noest' @{ PCR_MOCK_CHECK = 'down'; PCR_MOCK_PROCS = '1:900:false' }
    Check 'an old process without an established connection is just retrying (ConnectTimeout): never restarted' ($out.Contains('still connecting') -and -not $out.Contains('end ONLY the ssh process')) $out
    [IO.File]::WriteAllText($tlog, ($staleThenQuiet + "Timeout, server 1.2.3.4 not responding.`n"), (New-Object Text.UTF8Encoding $false))
    $out = Run-One '' 'health' 'v22-ended' $stuckEnv
    Check 'the session ended with «Timeout, server ... not responding»: the loop reconnects by itself, nothing is restarted' ($out.Contains('session ended') -and -not $out.Contains('end ONLY the ssh process')) $out
    [IO.File]::WriteAllText($tlog, ($staleThenQuiet + "Error: remote port forwarding failed for listen port 22302`n"), (New-Object Text.UTF8Encoding $false))
    $out = Run-One '' 'health' 'v22-portheld' $stuckEnv
    Check 'the CURRENT session says «remote port forwarding failed» (the server holds the old session): PCR-E024, but no restart (it would not help; the server clears it)' ($out.Contains('PCR-E024') -and $out.Contains('still holds') -and -not $out.Contains('end ONLY the ssh process')) $out
    $out = Run-One 'PCR-E009' 'health' 'v22-linedown' @{ PCR_MOCK_PROCS = '1:900:true' }
    Check 'the line to the server is down (no answer at all): reported as a line problem, NOTHING is restarted' ($out.Contains('the line to the server is down') -and -not $out.Contains('end ONLY the ssh process') -and -not ($out -match '\[fix\] restart-tunnel')) $out
    [IO.File]::WriteAllText($tst, '{"stuck_runs":1,"restarts":0,"last_restart":0,"last_ok":0}', (New-Object Text.UTF8Encoding $false))
    [IO.File]::WriteAllText($tlog, $staleThenQuiet, (New-Object Text.UTF8Encoding $false))
    $out = Run-One '' 'health' 'v22-ok' @{ PCR_MOCK_PROCS = '1:900:true' }
    Check 'a healthy tunnel (the server logs in through it) is never restarted, whatever the log or the old counters say' (-not $out.Contains('end ONLY the ssh process') -and $out.Contains('the server reaches this computer through the tunnel')) $out
    $out = Run-One '' 'health' 'v22-login-timeout' @{ PCR_MOCK_CHECK = 'login-timeout'; PCR_MOCK_PROCS = '1:900:true' }
    Check 'the server''s login through the tunnel timed out (line trouble): sshd is NOT rewritten/restarted' (-not ($out -match '\[fix\] reconfigure-sshd') -and $out.Contains('line trouble')) $out
    $out = Run-One '' 'health' 'v22-login-auth' @{ PCR_MOCK_CHECK = 'login-auth'; PCR_MOCK_PROCS = '1:900:true' }
    Check 'the server''s login through the tunnel was refused (a real key problem): the repair (reconfigure-sshd) runs' ($out -match '\[fix\] reconfigure-sshd') $out
    Remove-Item -LiteralPath $tlog, $tst -Force -ErrorAction SilentlyContinue

    # فایروالِ ویندوز خاموش: «There are no more endpoints available from the endpoint mapper» ⇒ کدِ مشخصِ PCR-E051 (نه PCR-E090) و ادامه
    $out = Run-One 'PCR-E051' 'setup' 'v22-firewall-off' $null
    Check 'the firewall service is off while testing the IP: the specific PCR-E051 (not PCR-E090), and the setup goes on to the next steps' ($out.Contains('PCR-E051') -and $out.Contains('continues without the temporary rule') -and $out.Contains('reachable from outside') -and $out.Contains('[9/9]') -and -not $out.Contains('PCR-E090')) $out
    $out = Run-One 'PCR-E051' 'setup direct=auto' 'v22-firewall-off-direct' @{ PCR_MOCK_PROBE = 'reachable' }
    Check 'fixed-IP mode is not switched on while the firewall is off (sshd_config is not touched first)' (-not $out.Contains('ListenAddress 0.0.0.0:2222') -and $out.Contains('PCR-E051')) $out

    # لاگ: UTF-8 با BOM و فارسیِ خوانا (پیش‌تر بی‌BOM بود و Get-Content آن را ANSI می‌خواند)
    $lf = Join-Path (Join-Path $Work 'logs') 'setup.log'
    if (Test-Path -LiteralPath $lf) {
        $b = [IO.File]::ReadAllBytes($lf)
        Check 'the setup log is UTF-8 WITH BOM' ($b.Length -gt 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) ('first bytes: ' + (($b | Select-Object -First 3) -join ','))
        $txt = (Get-Content -LiteralPath $lf -Encoding UTF8 -Raw)
        Check 'the Persian lines of the log read back correctly (no mojibake)' ($txt.Contains('چه شد') -and -not $txt.Contains('Ú†Ù‡')) ''
        $plain = Join-Path $Work 'old-nobom.log'
        [IO.File]::WriteAllBytes($plain, [Text.Encoding]::UTF8.GetBytes("[2026-12-05 11:36:25] [INFO] چه شد`r`n"))     # لاگِ قدیمیِ بی‌BOM
        Check 'an OLD log without BOM is read back correctly by Get-Content -Encoding UTF8 (the way Tail-File reads it)' ((Get-Content -LiteralPath $plain -Encoding UTF8 -Raw).Contains('چه شد')) ''
        Remove-Item -LiteralPath $plain -Force -ErrorAction SilentlyContinue
    } else { Check 'the setup log exists' $false $lf }

    # به‌روزرسانیِ خودکارِ عامل (از سرور)، بازنویسیِ tunnel.cmd، «remove»، خلاصه و راهنما
    $out = Run-One '' 'health' 'v22-agent-update' @{ PCR_MOCK_AGENT_LATEST = '99.0.0' }
    Check 'the agent sees a newer version on the server: fetches it (SHA-256 + selfcheck + backup), refreshes the desktop copy' ($out.Contains('fetch the newer agent 99.0.0') -and $out.Contains('agent.prev.ps1') -and $out.Contains('the agent was updated')) $out
    $out = Run-One '' 'health' 'v22-agent-same' $null
    Check 'the agent is current: nothing is fetched' (-not $out.Contains('fetch the newer agent')) $out
    $out = Run-One '' 'health' 'v22-agent-older-server' @{ PCR_MOCK_AGENT_LATEST = '0.9.0' }
    Check 'the server has an OLDER version: never a downgrade' (-not $out.Contains('fetch the newer agent')) $out
    [IO.File]::WriteAllText((Join-Path $homeDir 'tunnel.cmd'), "@echo off`r`nrem PC Remote tunnel - written by PC-Remote-Setup.bat; run by the task`r`nsetlocal`r`n:loop`r`n`"C:\Windows\System32\OpenSSH\ssh.exe`" -N -T -p 22 -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -i `"%D%tunnel_key`" -R 127.0.0.1:22302:127.0.0.1:22 pcremote@1.2.3.4 >>`"%D%tunnel.log`" 2>&1`r`ngoto loop`r`n", [Text.Encoding]::ASCII)
    $out = Run-One '' 'health' 'v22-tunnelcmd' $null
    Check 'an old (v2.1) tunnel.cmd is rewritten once: the task and only our ssh stop, the file is written with the keep-alives for a lossy line' ($out -match 'rewrite .*tunnel\.cmd \(script v2\.2') $out
    [IO.File]::WriteAllText((Join-Path $homeDir 'tunnel.cmd'), "@echo off`r`nrem PC Remote tunnel (script v2.2) - x`r`n", [Text.Encoding]::ASCII)
    $out = Run-One '' 'health' 'v22-tunnelcmd-new' $null
    Check 'a v2.2 tunnel.cmd is left alone' (-not ($out -match 'rewrite .*tunnel\.cmd')) $out
    Remove-Item -LiteralPath (Join-Path $homeDir 'tunnel.cmd') -Force -ErrorAction SilentlyContinue
    $out = Run-One '' 'remove' 'v22-remove' $null
    Check 'remove: ends only OUR ssh, takes our block out of sshd_config, puts the OpenSSH default shell back' ($out.Contains('end ONLY the tunnel ssh process of PC Remote') -and $out.Contains('take our block out of sshd_config') -and $out.Contains('DefaultShell')) $out
    $out = Run-One '' 'setup' 'v22-summary' $null
    Check 'the final summary tells about the OpenSSH default shell change (PowerShell, not cmd)' ($out.Contains('[summary]') -and $out.Contains('پوستهٔ پیش‌فرضِ') -and $out.Contains('PowerShell')) $out
    Check 'the setup flow prints no empty parentheses after the log upload' (-not $out.Contains('sent to the server ()')) $out
    $gp = Join-Path (Join-Path $Work 'logs') 'guide-preview.html'
    if (Test-Path -LiteralPath $gp) {
        $g = [IO.File]::ReadAllText($gp, [Text.Encoding]::UTF8)
        Check 'the guide page: the OpenSSH default-shell card with how to write remote commands' ($g.Contains('پوستهٔ پیش‌فرضِ SSH') -and $g.Contains('Get-ChildItem') -and $g.Contains('cmd /c')) ''
        Check 'the guide page: a link to the full code table + the whole table inside (offline)' ($g.Contains('ERRORS-fa.md') -and $g.Contains('PCR-E029') -and $g.Contains('PCR-E051') -and $g.Contains('<details>')) ''
    } else { Check 'the guide preview exists' $false $gp }
}
if ($Area -eq 'controller' -and ($Only.Count -eq 0 -or $Only -contains 'V22')) {
    $out = Run-One '' 'list' 'v22-typo' $null
    Check 'a mistyped computer name has its own code PCR-E118 with the list of names and a «did you mean» hint, not the unknown error PCR-E190' ($out.Contains('PCR-E118') -and $out.Contains('did you mean') -and $out.Contains('available:') -and -not $out.Contains('PCR-E190')) $out
}
Write-Host ('RESULT: ' + $ok + ' passed, ' + $bad + ' failed')
if ($bad) { exit 1 }
