# tests/win-protocol.ps1 - تستِ «پروتکل»: درخواست‌های شبکهٔ فایلِ راه‌اندازی را با ssh.exe ِ واقعیِ ویندوز علیه یک سرورِ آزمایشی (یا زنده) می‌آزماید.
# Test harness (temporary): loads the FUNCTIONS of the filled setup file (not its main flow) with $Root pointed at a scratch folder
# and exercises the network protocol with the real Windows ssh.exe against the sandbox server (through the ssh -L forward).
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\win-protocol.ps1 -Setup work\PC-Remote-Setup.bat -Work work\proto [-Name wintest-1] [-KeepTunnel]
#
# REQUIRED environment variable (v2.2 documents it):
#   PCR_FWD_PORT  the LOCAL port that answers like the stand-in computer's sshd: the test's reverse tunnel forwards the server's port to
#                 127.0.0.1:PCR_FWD_PORT (e.g. the port of an `ssh -L 2290:127.0.0.1:2290 root@server` forward of the sandbox sshd).
#                 Without it the last check fails with «Bad remote forwarding specification».
# Notes:
#   * The computer name is -Name (default wintest-<random>): a name that is already enrolled with ANOTHER host key is refused by the server, so every run
#     uses a fresh one. The enrolled name stays on the server: remove it with   pc remove <Name>   (the harness prints the exact command at the end).
#   * The tunnel ssh.exe the harness starts is STOPPED at the end (it used to be left running and kept the caller's output pipe open, so the command hung);
#     pass -KeepTunnel to leave it up for a manual follow-up test (its pid is printed as TUNPID and written to tunnel.pid).
#   * Re-enrolment (v2.2): the same name + the same host key enrols again and the old tunnel key line is REPLACED (reply.replaced = true); this is checked too.
param([string]$Setup, [string]$Work, [string]$Name = '', [switch]$KeepTunnel)
$ErrorActionPreference = 'Stop'
if (-not $env:PCR_FWD_PORT) { throw 'PCR_FWD_PORT is not set: it must be the local port that answers like the stand-in computer sshd (see the header of this file)' }
if (-not $Name) { $Name = 'wintest-' + (-join ((1..4) | ForEach-Object { '0123456789abcdef'[(Get-Random -Maximum 16)] })) }
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$env:PCR_SELF = $Setup
$env:PCR_ARGS = ''
$s = [IO.File]::ReadAllText($Setup)
$i = $s.IndexOf('#<PS1' + '>')
$body = $s.Substring($i)
$j = $body.IndexOf('if (($DryRun -and (Test-Inject ''PCR-E004''))')          # the main flow (administrator check) starts here: only the functions above are loaded
if ($j -lt 0) { throw 'the entry point marker of the setup file was not found' }
Invoke-Expression $body.Substring(0, $j)
$Root = $Work                                    # scratch instead of ProgramData
$script:TmpDir = $Work                           # Run-Native's temporary files too (it was C:\ProgramData\PCRemote on the machine running the harness)
$ok = 0; $bad = 0
function T($name, $cond, $info) { if ($cond) { Write-Host ('PASS ' + $name); $script:ok++ } else { Write-Host ('FAIL ' + $name + ' ' + $info); $script:bad++ } }

# Lock-Down needs Administrator rights (it hands the file to Administrators + SYSTEM only): in this test the current user keeps it
function Lock-Down($path) { $null = & icacls.exe $path /inheritance:r /grant:r ($env:USERNAME + ':F') }
# the invitation key is NOT written here: Ask-Server must create it by itself for the request and remove it afterwards
[IO.File]::WriteAllText((Join-Path $Root 'known_hosts'), ($KnownHosts + "`n"), $Utf8)

# keys like the real flow: tunnel key by ssh-keygen; a stand-in "sshd host key" (any ed25519 public key)
$ssh = Find-Tool 'ssh.exe'; $kg = Find-Tool 'ssh-keygen.exe'
$tk = Join-Path $Root 'tunnel_key'
$r = Run-Native $kg ('-q -t ed25519 -N "" -C pc-remote@WINTEST -f "{0}"' -f $tk) $null
$hk = Join-Path $Root 'fake_host_key'
$r = Run-Native $kg ('-q -t ed25519 -N "" -C host -f "{0}"' -f $hk) $null
$tunnelPub = (Get-Content -LiteralPath ($tk + '.pub') -Raw).Trim()
$hostKey = (Get-Content -LiteralPath ($hk + '.pub') -Raw).Trim()
$hostLine = ($hostKey -split ' ')[0..1] -join ' '

$info = Ask-Server 'enroll' @{ computer = $Name.ToUpper(); user = 'wintest-user'; windows = [Environment]::OSVersion.VersionString; tunnel_pubkey = $tunnelPub; host_key = $hostKey }
T 'enroll through the real ssh.exe' ($info.ok -eq $true) ($info | ConvertTo-Json -Compress)
T 'the invitation key is not left on disk after a request' (-not (Test-Path -LiteralPath (Join-Path $Root 'enroll_key'))) ''
T 'enroll reply: name, port, admin key, RustDesk key' ($info.name -eq $Name.ToLower() -and [int]$info.port -ge 1024 -and [int]$info.port -le 65535 -and $info.admin_pubkey -like 'ssh-ed25519 *' -and $info.rd.rd_key.Length -gt 20) ($info | ConvertTo-Json -Compress)
Write-Host ('   port ' + $info.port + ', tunnel user ' + $info.tunnel_user + ', RustDesk server ' + $info.rd.rd_host + ':' + $info.rd.rd_port)
T 'the first enrolment is a new registration (replaced = false)' (-not [bool]$info.replaced) ($info | ConvertTo-Json -Compress -Depth 3)
# v2.2: the same name + the same host key enrols AGAIN (a reinstall / a manual registration): the old tunnel key line is replaced and the reply says so
$info2 = Ask-Server 'enroll' @{ computer = $Name.ToUpper(); user = 'wintest-user'; windows = [Environment]::OSVersion.VersionString; tunnel_pubkey = $tunnelPub; host_key = $hostKey }
T 're-enrolment with the same host key and the same tunnel key: accepted, replaced = true, the same port, no key change' (($info2.ok -eq $true) -and ($info2.replaced -eq $true) -and ($info2.port -eq $info.port) -and ($info2.replaced_key -eq $false)) ($info2 | ConvertTo-Json -Compress -Depth 3)
$tk2 = Join-Path $Root 'tunnel_key2'
$r = Run-Native $kg ('-q -t ed25519 -N "" -C pc-remote@WINTEST2 -f "{0}"' -f $tk2) $null
$pub2 = (Get-Content -LiteralPath ($tk2 + '.pub') -Raw).Trim()
$info3 = Ask-Server 'enroll' @{ computer = $Name.ToUpper(); user = 'wintest-user'; windows = [Environment]::OSVersion.VersionString; tunnel_pubkey = $pub2; host_key = $hostKey }
T 're-enrolment with a NEW tunnel key: replaced = true, replaced_key = true, the same port (the old key line is gone from the server)' (($info3.ok -eq $true) -and ($info3.replaced -eq $true) -and ($info3.replaced_key -eq $true) -and ($info3.port -eq $info.port)) ($info3 | ConvertTo-Json -Compress -Depth 3)
$info4 = Ask-Server 'enroll' @{ computer = $Name.ToUpper(); user = 'wintest-user'; windows = [Environment]::OSVersion.VersionString; tunnel_pubkey = $tunnelPub; host_key = $hostKey }
T 'and back to the first key (the harness keeps using tunnel_key)' (($info4.ok -eq $true) -and ($info4.replaced_key -eq $true)) ($info4 | ConvertTo-Json -Compress -Depth 3)
Remove-Item -LiteralPath $tk2, ($tk2 + '.pub') -Force -ErrorAction SilentlyContinue

# binary files over the SSH channel
$zip = Join-Path $Root 'o.zip'; $exe = Join-Path $Root 'rd.exe'
Fetch-FromServer 'openssh-zip' $zip
T 'openssh-zip: arrives with the pinned SHA-256' ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -eq $ZipSha.ToUpper()) ''
Fetch-FromServer 'rustdesk-exe' $exe
T 'rustdesk-exe: arrives with the pinned SHA-256' ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -eq $RdSha.ToUpper()) ''
Remove-Item -LiteralPath $zip, $exe -Force

# registration of the RustDesk id + permanent password, fixed-IP request
$pw = New-RdPassword
T 'New-RdPassword: 16 characters, letters/digits' ($pw -match '^[A-Za-z0-9]{16}$') $pw
$g = Ask-Server 'gui' @{ name = $info.name; host_key = $hostLine; rd_id = '123456789'; rd_password = $pw; rd_version = $RdVer }
T 'gui request accepted' ($g.ok -eq $true) ($g | ConvertTo-Json -Compress)
$g2 = Ask-Server 'gui' @{ name = $info.name; host_key = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKE'; rd_id = '123456789'; rd_password = $pw }
T 'gui with another host key is refused' ($g2.ok -eq $false) ($g2 | ConvertTo-Json -Compress)
$d = Ask-Server 'direct' @{ name = $info.name; host_key = $hostLine; ssh_port = 2222; rd_port = 21118 }
T 'direct request accepted' ($d.ok -eq $true) ($d | ConvertTo-Json -Compress)
$d0 = Ask-Server 'direct' @{ name = $info.name; host_key = $hostLine; ssh_port = 0; rd_port = 0 }
T 'direct off accepted' ($d0.ok -eq $true) ($d0 | ConvertTo-Json -Compress)
# the computer's own channel (its tunnel key, no invitation): the health report and the reply the agent depends on
$hr = Ask-Server 'health' @{ version = $AgentVersion; ok = $true; windows = 'wintest'; checks = @{}; repairs = @(); local_ips = @('192.168.1.5'); clock_skew_s = 1; disk_free_mb = 5000; rd_id = ''; uptime_h = 1; boot = $false } 'node'
T 'health through the computer''s own channel: ok, tunnel state, controller keys' (($hr.ok -eq $true) -and ($null -ne $hr.PSObject.Properties['tunnel_up']) -and ($null -ne $hr.PSObject.Properties['ctl_pubkeys'])) ($hr | ConvertTo-Json -Compress -Depth 4)
$da = @($hr.direct_allow)
T 'health reply: direct_allow (the owner''s computers the server knows) holds only valid addresses' (($null -ne $hr.PSObject.Properties['direct_allow']) -and (@($da | Where-Object { -not (Test-IpText $_) }).Count -eq 0)) ($da -join ',')
Write-Host ('   direct_allow entries: ' + $da.Count)
# v2.2: the agent update path through the computer's own channel: the version + SHA-256, the exact agent.ps1 text, the setup file without an invitation
T 'health reply: agent_latest and agent_sha256 (the agent decides to self-update from these)' (($null -ne $hr.PSObject.Properties['agent_latest']) -and ([string]$hr.agent_sha256 -match '^[0-9A-Fa-f]{64}$')) ($hr | ConvertTo-Json -Compress -Depth 3)
$ai = Ask-Server 'agent-info' @{} 'node'
T 'agent-info: version, sha256, size' (($ai.ok -eq $true) -and ([string]$ai.sha256 -match '^[0-9A-Fa-f]{64}$') -and ([int]$ai.size -gt 100000)) ($ai | ConvertTo-Json -Compress)
$agf = Join-Path $Root 'agent-test.ps1'
Fetch-FromServer 'agent-ps1' $agf 'node'
T 'agent-ps1: arrives byte for byte (SHA-256 = agent-info)' ((Get-FileHash -LiteralPath $agf -Algorithm SHA256).Hash -eq ([string]$ai.sha256).ToUpper()) ''
$agb = [IO.File]::ReadAllBytes($agf)
T 'agent-ps1: UTF-8 with BOM and CRLF' (($agb[0] -eq 0xEF -and $agb[1] -eq 0xBB -and $agb[2] -eq 0xBF) -and ([Text.Encoding]::UTF8.GetString($agb).Contains("`r`n"))) ''
$agt = [Text.Encoding]::UTF8.GetString($agb)
T 'agent-ps1: no invitation key inside, and the version is the one agent-info announced' (($agt -match '\$EnrollKeyB64 = ''''') -and $agt.Contains("`$AgentVersion = '" + $ai.version + "'")) ''
$psx = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$sc = Run-Native $psx ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" selfcheck' -f $agf) $null 90
T 'agent-ps1: this Windows PowerShell loads it and answers selfcheck (the gate before a swap)' (([string]$sc.Out) -match ('PCR-SELFCHECK-OK ' + [regex]::Escape([string]$ai.version))) ([string]$sc.Out + [string]$sc.Err)
Remove-Item -LiteralPath $agf -Force -ErrorAction SilentlyContinue
$sbf = Join-Path $Root 'setup-test.bat'
Fetch-FromServer 'setup-bat' $sbf 'node'
$sbt = [IO.File]::ReadAllText($sbf)
T 'setup-bat: the setup file for the desktop copy, with no invitation key' (($sbt.Contains('#<PS1>')) -and ($sbt -match '\$EnrollKeyB64 = ''''')) ''
Remove-Item -LiteralPath $sbf -Force -ErrorAction SilentlyContinue
# the agent's own pull path end to end (Update-Agent: fetch, SHA-256, selfcheck, backup, swap) - on a COPY inside -Work (never the real C:\ProgramData\PCRemote\agent.ps1 of this PC)
$AgentFile = Join-Path $Root 'agent.ps1'
[IO.File]::WriteAllText($AgentFile, "# old agent (test)`r`n", (New-Object Text.UTF8Encoding $true))
$done = Update-Agent ([string]$ai.version) ([string]$ai.sha256)
T 'Update-Agent: fetches the new agent, checks SHA-256 and selfcheck, swaps it in' (($done -eq $true) -and ((Get-FileHash -LiteralPath $AgentFile -Algorithm SHA256).Hash -eq ([string]$ai.sha256).ToUpper())) ''
T 'Update-Agent: the previous agent is kept as agent.prev.ps1' ((Get-Content -LiteralPath (Join-Path $Root 'agent.prev.ps1') -Raw -Encoding UTF8).Contains('# old agent (test)')) ''
T 'Update-Agent: no pull file is left behind' (-not (Test-Path -LiteralPath (Join-Path $Root 'agent-pull.ps1'))) ''
$before = (Get-FileHash -LiteralPath $AgentFile -Algorithm SHA256).Hash
$threw = $false; try { [void](Update-Agent ([string]$ai.version) ('0' * 64)) } catch { $threw = ([string]$_.Exception.Message) -match 'SHA-256 does not match' }
T 'Update-Agent: a wrong SHA-256 is refused (PCR-E062), the working agent stays and nothing is left behind' ($threw -and ((Get-FileHash -LiteralPath $AgentFile -Algorithm SHA256).Hash -eq $before) -and -not (Test-Path -LiteralPath (Join-Path $Root 'agent-pull.ps1'))) ''
T 'Update-Agent: the error text is classified as PCR-E062' ((Err-Match 'agent update failed: SHA-256 does not match (ABC)' 'PCR-E090') -eq 'PCR-E062') ''
# the desktop copy of the setup file (Public Desktop\PC Remote): refreshed only if that folder exists; here a scratch Public folder
$realPublic = $env:PUBLIC; $env:PUBLIC = (Join-Path $Root 'public')
New-Item -ItemType Directory -Force -Path (Join-Path $env:PUBLIC 'Desktop\PC Remote') | Out-Null
$dc = Join-Path $env:PUBLIC 'Desktop\PC Remote\PC-Remote-Setup.bat'
$nochange = Update-DesktopCopy ([string]$ai.version)
T 'Update-DesktopCopy: no desktop copy there = nothing is created' (($nochange -eq $false) -and -not (Test-Path -LiteralPath $dc)) ''
[IO.File]::WriteAllText($dc, "@echo off`r`nrem old copy`r`n", (New-Object Text.UTF8Encoding $false))
$ch = Update-DesktopCopy ([string]$ai.version)
$dct = [IO.File]::ReadAllText($dc)
T 'Update-DesktopCopy: an existing desktop copy is replaced by the server''s current setup file (no invitation key)' (($ch -eq $true) -and $dct.Contains('#<PS1>') -and $dct.Contains("`$AgentVersion = '" + $ai.version + "'") -and ($dct -match '\$EnrollKeyB64 = ''''')) ''
$env:PUBLIC = $realPublic

# generated texts
$toml = Rd-Toml 0
T 'RustDesk2.toml: our server, key, relay, password-only, direct off' ($toml -match "custom-rendezvous-server = '$([regex]::Escape($RdHost)):$RdPort'" -and $toml -match "key = '$([regex]::Escape($RdKey))'" -and $toml -match "direct-server = 'N'" -and $toml -match "verification-method = 'use-permanent-password'") $toml
T 'RustDesk2.toml: api-server = the public default (the client sends no heartbeat/sysinfo/audit and tries no TCP-proxy)' ($toml -match "api-server = 'https://admin.rustdesk.com'") $toml
$cfgStr = Rd-ConfigString
T 'rustdesk --config string is built (host/key/api/relay, reversed base64)' ($cfgStr.Length -gt 40 -and $cfgStr -notmatch '[+/=]') $cfgStr
$toml2 = Rd-Toml 21118
T 'RustDesk2.toml (fixed IP): direct-server Y + port' ($toml2 -match "direct-server = 'Y'" -and $toml2 -match "direct-access-port = '21118'") $toml2
$cfgs = Configured-Text @('Port 22', '#ListenAddress 0.0.0.0', 'ListenAddress ::', 'Subsystem sftp sftp-server.exe') 0
T 'sshd_config (default): ListenAddress 127.0.0.1 only, old ListenAddress commented, no passwords' (($cfgs -split "`n" | Where-Object { $_ -match '^ListenAddress' }).Count -eq 1 -and $cfgs -match 'PasswordAuthentication no' -and $cfgs -match '#PCR# ListenAddress ::') $cfgs
$cfgd = Configured-Text @('Port 22') 2222
T 'sshd_config (fixed IP): extra ListenAddress 0.0.0.0:2222' ($cfgd -match 'ListenAddress 0.0.0.0:2222') $cfgd
# idempotent: running it again on its own output gives the same text
T 'sshd_config text is idempotent' ((Configured-Text ($cfgd -split "`n") 2222) -eq $cfgd) ''

# the reverse tunnel with the exact ssh options of tunnel.cmd, as an ordinary user process, for a few seconds
$cmd = Tunnel-Cmd $ssh $info
$sshLine = ($cmd -split "`r`n" | Where-Object { $_ -match '^"' } | Select-Object -First 1).Replace('%D%', ($Root + '\')).Replace('>>"' + $Root + '\tunnel.log" 2>&1', '')
T 'tunnel.cmd has the ssh line (-R 127.0.0.1:PORT:127.0.0.1:22, pinned host key, ExitOnForwardFailure)' ($sshLine -match '-R 127.0.0.1:' -and $sshLine -match 'StrictHostKeyChecking=yes' -and $sshLine -match 'ExitOnForwardFailure=yes') $sshLine
# our local stand-in "sshd" for the tunnel target = the ssh -L forward of this test (127.0.0.1:2290): the server's sandbox sshd answers with a banner
$sshLine2 = $sshLine -replace '127.0.0.1:22 ', ('127.0.0.1:' + $env:PCR_FWD_PORT + ' ')
$exeOnly = ($sshLine2 -split '" ', 2)[0].Trim('"')
$argsOnly = ($sshLine2 -split '" ', 2)[1]
$tp = Start-Process -FilePath $exeOnly -ArgumentList $argsOnly -PassThru -WindowStyle Hidden -RedirectStandardError (Join-Path $Root 'tun.err') -RedirectStandardOutput (Join-Path $Root 'tun.out')
Start-Sleep -Seconds 12
Write-Host ('   tunnel process alive: ' + (-not $tp.HasExited))
T 'tunnel ssh.exe stays up with the restricted tunnel key' (-not $tp.HasExited) ((Get-Content (Join-Path $Root 'tun.err') -Raw))
Set-Content -LiteralPath (Join-Path $Root 'tunnel.pid') -Value $tp.Id
if (-not $KeepTunnel) {
    # the tunnel we started is ours (its pid is $tp.Id): stop it so that it does not outlive the test and hold the caller's output pipe open
    try { Stop-Process -Id $tp.Id -Force -ErrorAction Stop } catch { }
    Start-Sleep -Milliseconds 500
    T 'the tunnel ssh.exe started by this harness is stopped at the end (nothing is left running)' ($null -eq (Get-Process -Id $tp.Id -ErrorAction SilentlyContinue)) ''
}
Write-Host ('RESULT: ' + $ok + ' passed, ' + $bad + ' failed')
Write-Host ('PORT=' + $info.port + ' NAME=' + $info.name + ' TUNPID=' + $(if ($KeepTunnel) { $tp.Id } else { '(stopped)' }))
Write-Host ('server cleanup (the enrolled test computer stays registered):  pc remove ' + $info.name)
