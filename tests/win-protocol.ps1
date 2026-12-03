# تست‌ِ پروتکل: (Persian note) the port is only range-checked (1024-65535): the sandbox uses 228xx, the live server 223xx.
# Test harness (temporary): loads the FUNCTIONS of the filled setup file (not its main flow) with $Root pointed at a scratch folder
# and exercises the network protocol with the real Windows ssh.exe against the sandbox server (through the ssh -L forward).
param([string]$Setup, [string]$Work)
$ErrorActionPreference = 'Stop'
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

$info = Ask-Server 'enroll' @{ computer = 'WINTEST'; user = 'wintest-user'; windows = [Environment]::OSVersion.VersionString; tunnel_pubkey = $tunnelPub; host_key = $hostKey }
T 'enroll through the real ssh.exe' ($info.ok -eq $true) ($info | ConvertTo-Json -Compress)
T 'the invitation key is not left on disk after a request' (-not (Test-Path -LiteralPath (Join-Path $Root 'enroll_key'))) ''
T 'enroll reply: name, port, admin key, RustDesk key' ($info.name -eq 'wintest' -and [int]$info.port -ge 1024 -and [int]$info.port -le 65535 -and $info.admin_pubkey -like 'ssh-ed25519 *' -and $info.rd.rd_key.Length -gt 20) ($info | ConvertTo-Json -Compress)
Write-Host ('   port ' + $info.port + ', tunnel user ' + $info.tunnel_user + ', RustDesk server ' + $info.rd.rd_host + ':' + $info.rd.rd_port)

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
Write-Host ('RESULT: ' + $ok + ' passed, ' + $bad + ' failed')
Write-Host ('PORT=' + $info.port + ' NAME=' + $info.name + ' TUNPID=' + $tp.Id)
