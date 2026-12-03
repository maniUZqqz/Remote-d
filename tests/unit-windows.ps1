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
Write-Host ('RESULT: ' + $ok + ' passed, ' + $bad + ' failed')
if ($bad) { exit 1 }
