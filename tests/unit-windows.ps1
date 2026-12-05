# tests/unit-windows.ps1 - آزمونِ «واحدِ» تابع‌های خالصِ دو فایلِ ویندوزی (بی‌شبکه، بی‌نصب، بی‌پنجره): تابع‌ها را با تجزیه‌گرِ خودِ PowerShell از فایلِ «پرشده» برمی‌دارد
# (نه کلِ برنامه را اجرا می‌کند) و با ورودی‌های مرزی می‌آزماید: سنجشِ نشانیِ IP، فهرستِ مجازِ فایروالِ IP ثابت (سرور + رایانه‌های مالک)، ترتیبِ مسیرهای کنترلر
# (مستقیم ← تونل ← پرش به نشانیِ مستقیم)، تشخیصِ «وصل نشد»، scp ِ قدیمی، شکستنِ آرگومان‌های دارای فاصله.
# استفاده:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\unit-windows.ps1 -Setup work\PC-Remote-Setup.bat -Controller work\PC-Remote-Controller.bat
param([Parameter(Mandatory = $true)][string]$Setup, [Parameter(Mandatory = $true)][string]$Controller)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$ok = 0; $bad = 0
# یک بررسی: نتیجه را چاپ و می‌شمارد.
function T($name, $cond, $info) { if ($cond) { Write-Host ('PASS ' + $name); $script:ok++ } else { Write-Host ('FAIL ' + $name + '  ' + $info); $script:bad++ } }

# تابع‌های نام‌برده را از بخشِ PowerShell ِ فایلِ پرشده بیرون می‌کشد (متنِ تعریفشان) تا بعد در همین دامنه تعریف شوند.
function Get-FunctionTexts($path, $names) {
    $text = [IO.File]::ReadAllText($path)
    $ps = $text.Substring($text.IndexOf('#<PS1' + '>'))
    $errs = $null; $tok = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($ps, [ref]$tok, [ref]$errs)
    if ($errs.Count) { throw ('syntax errors in ' + $path) }
    $out = @()
    foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { if ($names -contains $fn.Name) { $out += $fn.Extent.Text } }
    if ($out.Count -ne @($names).Count) { throw ('not all functions found in ' + $path + ': wanted ' + ($names -join ', ')) }
    return $out
}

# ---------------------------------------------------------------- فایلِ راه‌اندازی (Setup) ------------------------------------------------
$HostName = '203.0.113.10'; $Opt = @{}
foreach ($t in (Get-FunctionTexts $Setup @('Test-IpText', 'Direct-From', 'Direct-Allow-Ctl'))) { Invoke-Expression $t }
foreach ($g in @('1.2.3.4', '255.255.255.255', '198.51.100.7', '::1', '2001:db8::1')) { T ('Test-IpText accepts ' + $g) (Test-IpText $g) '' }
foreach ($b in @('256.1.1.1', '1', 'abc', '1.2.3', '1.2.3.4;rm', '1.2.3.4 5', '', '999.1.1.1', 'a:b', '1.2.3.4/24', '*')) { T ('Test-IpText rejects «' + $b + '»') (-not (Test-IpText $b)) '' }
$s1 = @{ allow_from = '203.0.113.10'; allow_ctl = $true; allow_extra = '198.51.100.7, 198.51.100.8' }
T 'Direct-From: the server + the owner''s computers' ((Direct-From $s1) -eq '203.0.113.10,198.51.100.7,198.51.100.8') (Direct-From $s1)
T 'Direct-From: no duplicates' ((Direct-From @{ allow_from = '203.0.113.10'; allow_ctl = $true; allow_extra = '203.0.113.10,198.51.100.7' }) -eq '203.0.113.10,198.51.100.7') ''
T 'Direct-From: an explicit list stays as typed (allow_ctl off)' ((Direct-From @{ allow_from = '1.2.3.4, 5.6.7.8'; allow_ctl = $false; allow_extra = '198.51.100.7' }) -eq '1.2.3.4,5.6.7.8') ''
T 'Direct-From: empty = from anywhere (nothing is added)' ((Direct-From @{ allow_from = ''; allow_ctl = $true; allow_extra = '198.51.100.7' }) -eq '') ''
T 'Direct-Allow-Ctl: the default list (only the server) grows automatically' (Direct-Allow-Ctl '203.0.113.10') ''
T 'Direct-Allow-Ctl: an explicit list does not' (-not (Direct-Allow-Ctl '1.2.3.4,5.6.7.8')) ''
T 'Direct-Allow-Ctl: from anywhere has nothing to add' (-not (Direct-Allow-Ctl '')) ''
$Opt['ctl'] = 'off'
T 'Direct-Allow-Ctl: ctl=off switches it off' (-not (Direct-Allow-Ctl '203.0.113.10')) ''

# ---------------------------------------------------------------- v2.2: تونل، sshd، نسخه، فایروال (فایلِ راه‌اندازی) -----------------------
$Area = 'setup'; $DryRun = $false; $Silent = $true; $NoGui = $true; $BlockBegin = '# >>> PC Remote: only through the tunnel to the server'; $BlockEnd = '# <<< PC Remote'; $AgentVersion = '2.2.0'; $Root = 'C:\ProgramData\PCRemote'
$script:ErrCatalog = @{}; foreach ($e in @((Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'windows\errors.json') -Raw -Encoding UTF8 | ConvertFrom-Json).errors)) { $script:ErrCatalog[[string]$e.code] = $e }
foreach ($t in (Get-FunctionTexts $Setup @('Test-TunnelCmdline', 'Tunnel-LogSegment', 'Tunnel-LogState', 'Tunnel-Plan', 'Tunnel-Backoff-Sec', 'Err-Match', 'Configured-Text', 'Unconfigured-Text', 'Parse-Version', 'Agent-Update-Needed', 'Login-Failure-Kind', 'Test-FirewallOffError'))) { Invoke-Expression $t }
$key = 'C:\ProgramData\PCRemote\tunnel_key'
$ours = '"C:\Windows\System32\OpenSSH\ssh.exe" -N -T -p 22 -o ExitOnForwardFailure=yes -o ServerAliveInterval=20 -i "C:\ProgramData\PCRemote\tunnel_key" -R 127.0.0.1:22302:127.0.0.1:22 pcremote@87.107.160.17'
T 'Test-TunnelCmdline: our own tunnel ssh is recognised' (Test-TunnelCmdline $ours $key) ''
T 'Test-TunnelCmdline: a case-different path is still ours' (Test-TunnelCmdline $ours.ToUpper().Replace('SSH.EXE', 'ssh.exe') $key) ''
foreach ($other in @(
    '"C:\Windows\System32\OpenSSH\ssh.exe" -N -R 127.0.0.1:22222:127.0.0.1:22 -i "C:\Users\Owner\.ssh\fallback" fallback@87.107.160.17',          # the owner's own fallback tunnel (an -R, but another key)
    '"C:\Windows\System32\OpenSSH\ssh.exe" -i "C:\ProgramData\PCRemote\tunnel_key_old" -R 1:2:3:4 x@y',
    '"C:\Windows\System32\OpenSSH\ssh.exe" -i "C:\ProgramData\PCRemote2\tunnel_key" -R 127.0.0.1:1:127.0.0.1:22 x@y',
    '"C:\Windows\System32\OpenSSH\ssh.exe" -i "C:\ProgramData\PCRemote\tunnel_key" admin@server',                                                  # our key but no -R (an interactive session, not the tunnel)
    '"C:\Windows\System32\OpenSSH\ssh.exe" -L 3389:127.0.0.1:3389 user@host # PCRemote',                                                            # only the word PCRemote
    '"C:\Windows\System32\OpenSSH\ssh.exe" user@host "echo C:\ProgramData\PCRemote\tunnel_key -R x"', '')) {
    T ('Test-TunnelCmdline: NOT ours -> never killed: ' + $other.Substring(0, [Math]::Min(70, $other.Length))) (-not (Test-TunnelCmdline $other $key)) ''
}
$log1 = @('[Sat 12/05/2026 11:24:01.18] connecting to 87.107.160.17', 'Error: remote port forwarding failed for listen port 22302', '[Sat 12/05/2026 11:28:52.14] connecting to 87.107.160.17', 'Timeout, server 87.107.160.17 not responding.', '[Sat 12/05/2026 11:32:22.16] connecting to 87.107.160.17')
T 'Tunnel-LogSegment: only the lines after the LAST connecting marker' (@(Tunnel-LogSegment $log1).Count -eq 0) (@(Tunnel-LogSegment $log1) -join '|')
T 'Tunnel-LogSegment: a stale E024 before the last marker is not seen' ((Tunnel-LogState (Tunnel-LogSegment $log1)).state -eq 'quiet') ''
T 'Tunnel-LogSegment: without any marker all the lines are taken' (@(Tunnel-LogSegment @('a', 'b')).Count -eq 2) ''
$seg2 = Tunnel-LogSegment ($log1[0..3])
T 'Tunnel-LogState: Timeout, server ... not responding = the session ended' ((Tunnel-LogState $seg2).state -eq 'ended') (Tunnel-LogState $seg2).state
T 'Tunnel-LogState: remote port forwarding failed (current session) = port-held (E024)' (((Tunnel-LogState @('Error: remote port forwarding failed for listen port 22302')).state -eq 'port-held') -and ((Tunnel-LogState @('Error: remote port forwarding failed for listen port 22302')).code -eq 'PCR-E024')) ''
T 'Tunnel-LogState: Permission denied (publickey) = error E023' ((Tunnel-LogState @('pcremote@x: Permission denied (publickey).')).code -eq 'PCR-E023') ''
T 'Tunnel-LogState: host key changed = error E025' ((Tunnel-LogState @('WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!')).code -eq 'PCR-E025') ''
T 'Tunnel-LogState: ssh: connect ... Connection timed out = ended (line trouble)' ((Tunnel-LogState @('ssh: connect to host 1.2.3.4 port 22: Connection timed out')).state -eq 'ended') ''
T 'Tunnel-LogState: empty = quiet' ((Tunnel-LogState @()).state -eq 'quiet') ''
T 'Tunnel-Backoff-Sec: 0, 600, 1200, 2400, 3600, 3600' (((0..5 | ForEach-Object { Tunnel-Backoff-Sec $_ }) -join ',') -eq '0,600,1200,2400,3600,3600') ((0..5 | ForEach-Object { Tunnel-Backoff-Sec $_ }) -join ',')
$st0 = @{ stuck_runs = 0; restarts = 0; last_restart = 0; last_ok = 0 }
$nowE = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
function Plan($over, $st) { $in = @{ server_ok = $true; check_ok = $false; check_msg = 'the tunnel is not up yet'; procs = 1; proc_age = 900; established = $true; log_state = 'quiet'; log_code = ''; now = $nowE }; foreach ($k in $over.Keys) { $in[$k] = $over[$k] }; return (Tunnel-Plan $in $st) }
$p = Plan @{ check_ok = $true } @{ stuck_runs = 5; restarts = 3; last_restart = 1; last_ok = 0 }
T 'Tunnel-Plan: healthy resets the counters and never restarts' ($p.kind -eq 'healthy' -and $p.action -eq 'none' -and $p.state.stuck_runs -eq 0 -and $p.state.restarts -eq 0) ''
$p = Plan @{ server_ok = $false } $st0
T 'Tunnel-Plan: server unreachable = line-down (PCR-E009), no restart' ($p.kind -eq 'line-down' -and $p.action -eq 'none' -and $p.code -eq 'PCR-E009') ($p | ConvertTo-Json -Compress)
$p = Plan @{ server_ok = $false; procs = 0 } $st0
T 'Tunnel-Plan: line down and no process of ours = only start the task' ($p.action -eq 'start-task') ''
$p = Plan @{ server_ok = $false } @{ stuck_runs = 9; restarts = 0; last_restart = 0; last_ok = 0 }
T 'Tunnel-Plan: line down never restarts even with a stuck counter' ($p.action -eq 'none' -and $p.state.stuck_runs -eq 0) ''
$p = Plan @{ check_msg = 'login through the tunnel failed: x' } $st0
T 'Tunnel-Plan: tunnel up but the administrator login failed = login (PCR-E026)' ($p.kind -eq 'login' -and $p.code -eq 'PCR-E026' -and $p.action -eq 'none') ''
$p = Plan @{ procs = 0 } $st0
T 'Tunnel-Plan: no process = start-task' ($p.kind -eq 'no-process' -and $p.action -eq 'start-task') ''
$p = Plan @{ log_state = 'error'; log_code = 'PCR-E028' } $st0
T 'Tunnel-Plan: a key-permission error in the log = fix-code E028' ($p.kind -eq 'error' -and $p.action -eq 'fix-code' -and $p.code -eq 'PCR-E028') ''
$p = Plan @{ log_state = 'port-held' } @{ stuck_runs = 3; restarts = 0; last_restart = 0; last_ok = 0 }
T 'Tunnel-Plan: port held by the old server session = E024, never a restart' ($p.kind -eq 'port-held' -and $p.action -eq 'none' -and $p.code -eq 'PCR-E024') ''
$p = Plan @{ log_state = 'ended' } @{ stuck_runs = 3; restarts = 0; last_restart = 0; last_ok = 0 }
T 'Tunnel-Plan: the session ended = the loop reconnects, never a restart' ($p.kind -eq 'session-ended' -and $p.action -eq 'none') ''
$p = Plan @{ proc_age = 60 } @{ stuck_runs = 3; restarts = 0; last_restart = 0; last_ok = 0 }
T 'Tunnel-Plan: a process younger than 3 minutes is still connecting' ($p.kind -eq 'connecting' -and $p.action -eq 'none') ''
$p = Plan @{ established = $false } @{ stuck_runs = 3; restarts = 0; last_restart = 0; last_ok = 0 }
T 'Tunnel-Plan: an old process with no established TCP connection is retrying, not stuck' ($p.kind -eq 'connecting' -and $p.action -eq 'none') ''
$p = Plan @{} $st0
T 'Tunnel-Plan: first stuck sighting = wait (counter 1), no restart' ($p.kind -eq 'stuck' -and $p.action -eq 'none' -and $p.state.stuck_runs -eq 1) ''
$p = Plan @{} @{ stuck_runs = 1; restarts = 0; last_restart = 0; last_ok = 0 }
T 'Tunnel-Plan: second stuck sighting = restart OUR process (restart #1, counter reset)' ($p.action -eq 'restart-own' -and $p.state.restarts -eq 1 -and $p.state.stuck_runs -eq 0 -and $p.state.last_restart -eq $nowE) ($p | ConvertTo-Json -Compress -Depth 3)
$p = Plan @{} @{ stuck_runs = 1; restarts = 1; last_restart = ($nowE - 300); last_ok = 0 }
T 'Tunnel-Plan: restarted 5 minutes ago = backoff 10 minutes, waits' ($p.action -eq 'none' -and $p.note -match 'backoff') $p.note
$p = Plan @{} @{ stuck_runs = 1; restarts = 1; last_restart = ($nowE - 700); last_ok = 0 }
T 'Tunnel-Plan: restarted 700 s ago (> 600) = allowed again (restart #2)' ($p.action -eq 'restart-own' -and $p.state.restarts -eq 2) ''
$p = Plan @{} @{ stuck_runs = 1; restarts = 4; last_restart = ($nowE - 3000); last_ok = 0 }
T 'Tunnel-Plan: the 5th restart needs 60 minutes' ($p.action -eq 'none') ''
$u = Unconfigured-Text ((Configured-Text @('Port 22', 'ListenAddress 0.0.0.0', 'ListenAddress ::', 'PasswordAuthentication yes', 'Subsystem sftp sftp-server.exe', '# my own comment') 2222).Split("`n"))
T 'Unconfigured-Text: our block is gone' (-not $u.Contains('PC Remote') -and -not $u.Contains('127.0.0.1')) $u
T 'Unconfigured-Text: the original ListenAddress lines are back, the owner''s own lines kept' ($u.Contains("ListenAddress 0.0.0.0`n") -and $u.Contains("ListenAddress ::`n") -and $u.Contains('# my own comment') -and $u.Contains('Subsystem sftp') -and -not $u.Contains('#PCR#')) $u
T 'Parse-Version: 2.10.0 is newer than 2.9.0 (numbers, not text)' ((Parse-Version '2.10.0') -gt (Parse-Version '2.9.0')) ''
T 'Agent-Update-Needed: 2.2.0 -> 2.3.0 yes' (Agent-Update-Needed '2.3.0') ''
foreach ($v in @('2.2.0', '2.1.9', '', '1.0', 'junk')) { T ('Agent-Update-Needed: «' + $v + '» is not newer than 2.2.0 (never a downgrade)') (-not (Agent-Update-Needed $v)) '' }
T 'Login-Failure-Kind: Permission denied = auth (repair sshd)' ((Login-Failure-Kind 'login through the tunnel failed: admin@127.0.0.1: Permission denied (publickey).') -eq 'auth') ''
foreach ($m in @('login through the tunnel failed: ssh: connect to host 127.0.0.1 port 22302: Connection timed out', 'login through the tunnel failed: Connection reset by peer', 'login through the tunnel failed: banner exchange: Connection timed out')) { T ('Login-Failure-Kind: «' + $m.Substring(40) + '» = transport (nothing is restarted)') ((Login-Failure-Kind $m) -eq 'transport') '' }
T 'Test-FirewallOffError: the endpoint-mapper message (PCR-E090 seen on the real PC)' (Test-FirewallOffError 'IP type detection: There are no more endpoints available from the endpoint mapper.') ''
T 'Test-FirewallOffError: 0x800706D9' (Test-FirewallOffError 'HRESULT 0x800706D9') ''
T 'Test-FirewallOffError: an unrelated error is not it' (-not (Test-FirewallOffError 'Access is denied')) ''
T 'Err-Match: the endpoint-mapper text -> PCR-E051 (longer than the PCR-E040 pattern), not PCR-E090' ((Err-Match 'New-NetFirewallRule : There are no more endpoints available from the endpoint mapper.' 'PCR-E090') -eq 'PCR-E051') (Err-Match 'New-NetFirewallRule : There are no more endpoints available from the endpoint mapper.' 'PCR-E090')

# ---------------------------------------------------------------- کنترلر -------------------------------------------------------------------
$DryRun = $false; $Silent = $true; $NoGui = $true; $Area = 'controller'
foreach ($t in (Get-FunctionTexts $Controller @('Scp-LegacyFromText', 'Is-ConnectFailure', 'Split-Args', 'Alias-Chain', 'Direct-Reachable', 'Host-Alias', 'Test-Inject', 'Mock-Value'))) { Invoke-Expression $t }
T 'scp 8.1 (Windows 10 built-in) is "legacy"' (Scp-LegacyFromText 'OpenSSH_for_Windows_8.1p1, LibreSSL 3.0.2') ''
T 'scp 9.5 is not legacy' (-not (Scp-LegacyFromText 'OpenSSH_for_Windows_9.5p1, LibreSSL 3.8.2')) ''
T 'scp: unknown text is not legacy' (-not (Scp-LegacyFromText '')) ''
foreach ($m in @('ssh: connect to host 203.0.113.50 port 2222: Connection timed out', 'ssh: connect to host x port 22: Connection refused', 'channel 0: open failed: administratively prohibited: open failed', 'Could not resolve hostname x', 'kex_exchange_identification: Connection closed by remote host', 'stdio forwarding failed')) { T ('Is-ConnectFailure: «' + $m.Substring(0, [Math]::Min(48, $m.Length)) + '»') (Is-ConnectFailure $m) '' }
foreach ($m in @('user@x: Permission denied (publickey).', 'scp: C:/x: No such file or directory', 'Connection closed by 1.2.3.4 port 22', '')) { T ('Is-ConnectFailure: not «' + $m + '» (the next route would not help, and the command must not run twice)') (-not (Is-ConnectFailure $m)) '' }
$sp = @(Split-Args 'put NAME "C:\a b\c.txt" "C:/x y/z.txt"')
T 'Split-Args keeps a quoted path with spaces as one argument' ($sp.Count -eq 4 -and $sp[2] -eq 'C:\a b\c.txt' -and $sp[3] -eq 'C:/x y/z.txt') ($sp -join '|')
# ترتیبِ مسیرها (سنجشِ مسیرِ مستقیم از رایانهٔ مالک را پیشاپیش در حافظه می‌گذاریم؛ شبکه‌ای در کار نیست)
$script:Offline = $false; $script:DirectProbe = @{}
function Chain($c, $reach) {
    $script:DirectProbe = @{}; if ($null -ne $reach) { $script:DirectProbe[[string]$c.name] = @{ ok = $reach; at = [DateTime]::UtcNow } }
    return (@(Alias-Chain $c) -join ' -> ')
}
$fx = [pscustomobject]@{ name = 'n'; tunnel = $true; direct = [pscustomobject]@{ host = '203.0.113.50'; port = 2222; up = $true } }
T 'routes: fixed IP, reachable from this PC, tunnel up: direct -> tunnel -> via' ((Chain $fx $true) -eq 'pcr-n-direct -> pcr-n -> pcr-n-via') (Chain $fx $true)
T 'routes: fixed IP BLOCKED from this PC (the firewall allows only the server): tunnel -> via; the direct alias is never first' ((Chain $fx $false) -eq 'pcr-n -> pcr-n-via') (Chain $fx $false)
$fx2 = [pscustomobject]@{ name = 'n'; tunnel = $false; direct = [pscustomobject]@{ host = '203.0.113.50'; port = 2222; up = $true } }
T 'routes: tunnel down, direct answers to the server but not to this PC: jump to the direct address' ((Chain $fx2 $false) -eq 'pcr-n-via') (Chain $fx2 $false)
T 'routes: tunnel down, direct reachable from this PC: direct only' ((Chain $fx2 $true) -eq 'pcr-n-direct -> pcr-n-via') (Chain $fx2 $true)
$pl = [pscustomobject]@{ name = 'n'; tunnel = $true; direct = $null }
T 'routes: no fixed IP: the tunnel only' ((Chain $pl $null) -eq 'pcr-n') (Chain $pl $null)
$pl2 = [pscustomobject]@{ name = 'n'; tunnel = $false; direct = $null }
T 'routes: offline and no fixed IP: still one name (the caller shows the offline message)' ((Chain $pl2 $null) -eq 'pcr-n') (Chain $pl2 $null)
$fx3 = [pscustomobject]@{ name = 'n'; tunnel = $null; direct = [pscustomobject]@{ host = '203.0.113.50'; port = 2222; up = $null } }
$script:Offline = $true
T 'routes: server unreachable (cached list): the direct address is still tried (it needs no server)' ((Chain $fx3 $true) -eq 'pcr-n-direct') (Chain $fx3 $true)
$script:Offline = $false
$script:DirectProbe = @{ n = @{ ok = $true; at = [DateTime]::UtcNow } }
T 'Host-Alias is the first route (direct, when this PC reaches it)' ((Host-Alias $fx) -eq 'pcr-n-direct') ''
$script:DirectProbe = @{ n = @{ ok = $false; at = [DateTime]::UtcNow } }
T 'Host-Alias is the first route (the tunnel, when the direct address is blocked from this PC)' ((Host-Alias $fx) -eq 'pcr-n') ''
foreach ($t in (Get-FunctionTexts $Controller @('Computer-Not-Found-Text', 'Edit-Distance', 'Err-Match'))) { Invoke-Expression $t }
$script:ErrCatalog = @{}; foreach ($e in @((Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'windows\errors.json') -Raw -Encoding UTF8 | ConvertFrom-Json).errors)) { $script:ErrCatalog[[string]$e.code] = $e }
$script:Computers = @([pscustomobject]@{ name = 'gpu-pc' }, [pscustomobject]@{ name = 'office-pc' })
T 'Edit-Distance: kitten/sitting = 3' ((Edit-Distance 'kitten' 'sitting') -eq 3) ''
$m1 = Computer-Not-Found-Text 'gpu-p'
T 'a mistyped name: the message carries «computer not found in the list», a hint and the available names' ($m1.Contains('computer not found in the list: gpu-p') -and $m1.Contains('did you mean: gpu-pc') -and $m1.Contains('available: gpu-pc, office-pc')) $m1
T 'a mistyped name is classified as PCR-E118 (its own code), not PCR-E190' ((Err-Match $m1 'PCR-E190') -eq 'PCR-E118') (Err-Match $m1 'PCR-E190')
$m2 = Computer-Not-Found-Text 'zzz'
T 'a name nothing like the real ones: no hint, but the list is shown' (-not $m2.Contains('did you mean') -and $m2.Contains('available: gpu-pc, office-pc')) $m2
$script:Computers = @()
T 'an empty list is said too' ((Computer-Not-Found-Text 'x').Contains('the list is empty')) ''
Write-Host ('RESULT: ' + $ok + ' passed, ' + $bad + ' failed')
if ($bad) { exit 1 }
