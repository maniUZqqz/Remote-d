# tests/ctl-rdconfig.ps1 - آزمونِ «بی‌پنجره» ِ منطقِ تنظیمِ RustDesk ِ خودِ مالک در کنترلر (Apply-OurRdConfig / Rd-OwnPointsToUs / Ensure-RdPeerFile).
# فقط تابع‌های کنترلر را از فایلِ پرشده بیرون می‌کشد (بدونِ اجرای برنامه) و روی یک پوشهٔ موقتیِ -Work کار می‌کند (PCR_RD_CFG_DIR)؛ به RustDesk ِ واقعیِ این رایانه دست نمی‌زند و هیچ RustDesk ای اجرا نمی‌شود.
# استفاده:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\ctl-rdconfig.ps1 -Bat work\PC-Remote-Controller.bat -Work work\rdcfg
param([Parameter(Mandatory = $true)][string]$Bat, [Parameter(Mandatory = $true)][string]$Work)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$ps = [IO.File]::ReadAllText($Bat); $ps = $ps.Substring($ps.IndexOf('#<PS1>'))
$errs = $null; $tok = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput($ps, [ref]$tok, [ref]$errs)
$DryRun = $false; $NoGui = $true; $Utf8 = New-Object Text.UTF8Encoding $false
function Say($m) { Write-Host $m }
function Log($l, $m) { }
function Inject-Throw($c, $m) { }
function Rd-Server-Values { return @{ host = '203.0.113.10'; port = 21116; relay = 21117; key = 'DUMMYKEYDUMMYKEYDUMMYKEYDUMMYKEYDUMMYKEY123=' } }
foreach ($n in @('Scp-LegacyFromText', 'Rd-UserCfgDir', 'Rd-OwnPointsToUs', 'Apply-OurRdConfig', 'Rd-PeerId', 'Rd-PeerFileName', 'Ensure-RdPeerFile')) {
    $fn = $ast.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true)
    if (-not $fn) { Write-Host ('FAIL function ' + $n + ' not found'); exit 1 }
    Invoke-Expression $fn.Extent.Text
}
$startTag = '$script:RdPeerTemplate = @' + "'"
$i = $ps.IndexOf($startTag) + $startTag.Length; $j = $ps.IndexOf("`n'@", $i)
$script:RdPeerTemplate = $ps.Substring($i, $j - $i).TrimStart("`r", "`n") + "`n"
$ok = 0; $bad = 0
function T($name, $cond, $info) { if ($cond) { Write-Host ('PASS ' + $name); $script:ok++ } else { Write-Host ('FAIL ' + $name + '  ' + $info); $script:bad++ } }

$v = Rd-Server-Values
$env:PCR_RD_CFG_DIR = (Join-Path $Work 'cfgA'); Remove-Item -LiteralPath $env:PCR_RD_CFG_DIR -Recurse -Force -ErrorAction SilentlyContinue
T 'no RustDesk2.toml: the owner points at the public server => not ours' (-not (Rd-OwnPointsToUs $v)) ''
$peer = Rd-PeerId '123456789' $v
T 'peer id for the standard port: ID@host (no port)' ($peer -eq '123456789@203.0.113.10') $peer
$pf = Ensure-RdPeerFile $peer $v.key
$ptxt = [IO.File]::ReadAllText($pf)
T 'the peer file is complete (the client`s own template) and holds other-server-key under [options]' ($ptxt -match "(?s)password = \[\].*\[options\]\s*other-server-key = '$([regex]::Escape($v.key))'") $ptxt
T 'the peer file is the ONLY thing written: RustDesk2.toml is still absent' (-not (Test-Path -LiteralPath (Join-Path $env:PCR_RD_CFG_DIR 'RustDesk2.toml'))) ''
$peer2 = Rd-PeerId '123456789' @{ host = '203.0.113.10'; port = 39216; relay = 39217; key = 'k' }
T 'a non-standard port goes into the peer id and the file name is base64_...' ((Rd-PeerFileName $peer2) -like 'base64_*.toml') ((Rd-PeerFileName $peer2))

# the owner's own settings: other options and root keys must survive; ours are merged under [options]
$env:PCR_RD_CFG_DIR = (Join-Path $Work 'cfgB'); New-Item -ItemType Directory -Force -Path $env:PCR_RD_CFG_DIR | Out-Null
$own = Join-Path $env:PCR_RD_CFG_DIR 'RustDesk2.toml'
[IO.File]::WriteAllText($own, "rendezvous_server = 'rs-ny.rustdesk.com:21116'`nnat_type = 1`nserial = 0`n`n[options]`ntheme = 'dark'`nkey = 'OLDKEY'`ncustom-rendezvous-server = 'other.example:21116'`nlang = 'fa'`n", $Utf8)
$null = Apply-OurRdConfig
$t = [IO.File]::ReadAllText($own)
T 'merge: our 4 options are in [options] with our values' ($t -match "custom-rendezvous-server = '203.0.113.10:21116'" -and $t -match "relay-server = '203.0.113.10:21117'" -and $t -match "key = '$([regex]::Escape($v.key))'" -and $t -match "api-server = 'https://admin.rustdesk.com'") $t
T 'merge: the owner`s own options (theme, lang) and the root keys survive' ($t -match "theme = 'dark'" -and $t -match "lang = 'fa'" -and $t -match "rendezvous_server = 'rs-ny.rustdesk.com:21116'") $t
T 'merge: the old key / server values are gone (no duplicates)' (($t -split "`n" | Where-Object { $_ -match '^key\s*=' }).Count -eq 1 -and ($t -split "`n" | Where-Object { $_ -match '^custom-rendezvous-server\s*=' }).Count -eq 1 -and $t -notmatch 'OLDKEY') $t
T 'the first version is backed up once as RustDesk2.toml.before-pc-remote' ((Test-Path -LiteralPath ($own + '.before-pc-remote')) -and ([IO.File]::ReadAllText($own + '.before-pc-remote') -match 'OLDKEY')) ''
T 'now the owner`s RustDesk points at us => the plain connect is enough' (Rd-OwnPointsToUs $v) ''
$null = Apply-OurRdConfig
T 'running it again changes nothing more (idempotent) and keeps the FIRST backup' (([IO.File]::ReadAllText($own)) -eq $t -and ([IO.File]::ReadAllText($own + '.before-pc-remote') -match 'OLDKEY')) ''

# a file without [options]
$env:PCR_RD_CFG_DIR = (Join-Path $Work 'cfgC'); New-Item -ItemType Directory -Force -Path $env:PCR_RD_CFG_DIR | Out-Null
[IO.File]::WriteAllText((Join-Path $env:PCR_RD_CFG_DIR 'RustDesk2.toml'), "rendezvous_server = ''`nnat_type = 1`n", $Utf8)
$null = Apply-OurRdConfig
T 'a file without [options]: the section is created at the end, root keys kept' (([IO.File]::ReadAllText((Join-Path $env:PCR_RD_CFG_DIR 'RustDesk2.toml'))) -match "(?s)nat_type = 1.*\[options\].*custom-rendezvous-server = '203.0.113.10:21116'") ''

# the scp style: old OpenSSH (< 9.0) hands the remote path to the remote shell => single quotes; 9.x uses SFTP => plain
T 'OpenSSH_for_Windows_8.1p1 is the old scp (quote the remote path)' (Scp-LegacyFromText 'OpenSSH_for_Windows_8.1p1, LibreSSL 2.6.5') ''
T 'OpenSSH_for_Windows_9.5p1 is the new scp (SFTP, plain path)' (-not (Scp-LegacyFromText 'OpenSSH_for_Windows_9.5p1, LibreSSL 3.8.2')) ''
T 'OpenSSH_9.8p1 is new, OpenSSH_7.9p1 is old, unknown text is treated as new' ((-not (Scp-LegacyFromText 'OpenSSH_9.8p1')) -and (Scp-LegacyFromText 'OpenSSH_7.9p1') -and (-not (Scp-LegacyFromText 'garbage'))) ''
Write-Host ('RESULT: ' + $ok + ' passed, ' + $bad + ' failed')
if ($bad) { exit 1 }
