@echo off
rem ======================================================================================================
rem  PC Remote Controller - the owner's own console for his computers (Windows, one file).
rem    * the list of computers with online / offline (asked from the owner's server over SSH)
rem    * [Screen]  the graphical desktop (RustDesk, connected to the owner's own server only)
rem    * [Command line]  PowerShell on the computer over SSH, through the server as a jump host (or straight, for fixed-IP computers)
rem    * [File transfer] and [One command]
rem  First run: creates its own SSH key on THIS computer (the private key never leaves it) and registers the public part with the
rem  server using the invitation inside this file (valid until @@EXPIRES@@; revoke it afterwards with `pc revoke`).
rem  It needs no Administrator rights and installs nothing. State: %LOCALAPPDATA%\PCRemoteController. Remove: delete that folder.
rem  Options: (none) = window | list | screen NAME | run NAME COMMAND | put NAME LOCAL REMOTE | get NAME REMOTE LOCAL | selftest [NAME] | dryrun | shot FILE.png
rem  (a path with spaces goes in double quotes:  put NAME "C:\my files\a.txt" /tmp/a.txt)
rem ======================================================================================================
setlocal
set "PCR_SELF=%~f0"
set "PCR_ARGS=%*"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:PCR_SELF); $i=$s.IndexOf('#<PS1'+'>'); Invoke-Expression $s.Substring($i)"
set "PCR_RC=%ERRORLEVEL%"
echo %PCR_ARGS% | findstr /i /b /c:"selftest" /c:"dryrun" /c:"shot" /c:"list" /c:"screen" /c:"run" /c:"put" /c:"get" >nul && exit /b %PCR_RC%
if not "%PCR_RC%"=="0" pause
exit /b %PCR_RC%
#<PS1>
# ======================================================================================================
# بخشِ PowerShell ِ PC-Remote-Controller (بخشِ بالا فقط پوستهٔ .bat است): کنسولِ شخصیِ مالک برای کامپیوترهایش.
# ورودی (آرگومان‌های PCR_ARGS): بدونِ آرگومان = پنجره | list | screen NAME | run NAME فرمان | put NAME محلی راه‌دور |
#   get NAME راه‌دور محلی | selftest [NAME] | dryrun | shot FILE.png   (مسیرِ دارای فاصله را در نقل‌قول بگذارید).
# خروجی: کدِ خروج؛ در حالتِ بدونِ پنجره، متنِ نتیجه روی کنسول.
# اثرِ جانبی: فقط پوشهٔ %LOCALAPPDATA%\PCRemoteController (کلیدِ خودِ این رایانه، known_hosts، ssh_config، فهرستِ بدونِ رمز)؛ و در دکمهٔ
#   «تصویر»، RustDesk2.toml ِ همین کاربر (با پشتیبان). نیازی به Administrator نیست و چیزی نصب نمی‌شود. dryrun همه‌چیز را فقط چاپ می‌کند.
# ======================================================================================================
# --- مقدارهای زمانِ ساختنِ فایل (`pc invite-ctl`)
$HostName = '@@HOST@@'
$SshPort = @@SSH_PORT@@
$KnownHosts = '@@KNOWN_HOSTS@@'
$EnrollKeyB64 = '@@ENROLL_KEY_B64@@'
$RdHost = '@@RD_HOST@@'
$RdPort = @@RD_PORT@@
$RdRelay = @@RD_RELAY@@
$RdKey = '@@RD_KEY@@'
$RdExe = '@@RD_EXE@@'
$RdSha = '@@RD_SHA256@@'
$RdVer = '@@RD_VERSION@@'
$RdApi = 'https://admin.rustdesk.com'          # مثلِ Setup: api-server عمومی ⇒ RustDesk نبض/sysinfo/audit نمی‌فرستد و تلاشِ بیهودهٔ TCP-proxy هم نمی‌کند (توضیحِ کامل در PC-Remote-Setup)
$ZipSha = '@@ZIP_SHA256@@'
$Expires = '@@EXPIRES@@'
$CtlUser = '@@CTL_USER@@'
$EnrollUser = '@@ENROLL_USER@@'
# --- پوشهٔ داده و مسیرهای فایل‌ها (PCR_CTL_HOME برای آزمون)
$Utf8 = New-Object Text.UTF8Encoding $false
$CtlHome = $(if ($env:PCR_CTL_HOME) { $env:PCR_CTL_HOME } else { Join-Path $env:LOCALAPPDATA 'PCRemoteController' })
$KeyPath = Join-Path $CtlHome 'ctl_key'
$KnownPath = Join-Path $CtlHome 'known_hosts'
$CfgPath = Join-Path $CtlHome 'ssh_config'
$StatePath = Join-Path $CtlHome 'config.json'
$ListPath = Join-Path $CtlHome 'computers.json'
$RdLocal = Join-Path $CtlHome 'rustdesk\rustdesk.exe'
# «a "b c" d» ← @('a','b c','d'): بخشِ داخلِ نقل‌قول را یک تکه می‌کند و نقل‌قول را برمی‌دارد (برای مسیرِ دارای فاصله در put/get).
function Split-Args($s) {
    $out = @()
    foreach ($m in [regex]::Matches([string]$s, '"([^"]*)"|(\S+)')) {
        if ($m.Groups[1].Success) { $out += $m.Groups[1].Value } else { $out += $m.Groups[2].Value }
    }
    return $out          # عناصر تک‌تک خارج می‌شوند؛ فراخوان با @(...) آن‌ها را دوباره آرایه می‌کند
}

# متنِ خامِ آرگومان‌ها از تکهٔ شمارهٔ $n به بعد (بدونِ دست‌زدن به نقل‌قول‌ها): برای «run NAME فرمان» که فرمان باید همان‌طور که تایپ شده برود.
function Raw-After($s, $n) {
    $m = [regex]::Matches([string]$s, '"[^"]*"|\S+')
    if ($m.Count -le $n) { return '' }
    return ([string]$s).Substring($m[$n].Index).Trim()
}

$Tokens = @(Split-Args "$env:PCR_ARGS")
$Cmd = $Tokens | Select-Object -First 1
$DryRun = ($Cmd -eq 'dryrun')
$Computers = @()
$ServerInfo = $null

# چاپِ یک پیام روی کنسول.
function Say($m) { Write-Host $m }
# در حالتِ dryrun: کاری را که «انجام می‌شد» چاپ می‌کند.
function Dry($m) { Say ('[dry-run] ' + $m) }

# اسلشِ رو به جلو (همان چیزی که ssh_config و گزینه‌های ssh روی ویندوز می‌پذیرند).
function Fs($p) { return ([string]$p).Replace('\', '/') }

# مسیرِ یک برنامهٔ OpenSSH (ssh.exe, ssh-keygen.exe, scp.exe) را پیدا می‌کند؛ نبود ⇒ $null.
function Find-Tool($name) {
    foreach ($d in @((Join-Path $env:SystemRoot 'System32\OpenSSH'), (Join-Path $env:ProgramFiles 'OpenSSH'))) {
        $p = Join-Path $d $name
        if (Test-Path -LiteralPath $p) { return $p }
    }
    $c = Get-Command $name -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    return $null
}

# برنامهٔ کنسولی را اجرا می‌کند؛ {Code, Out, Err} برمی‌گرداند (ورودیِ اختیاری از فایل؛ بعد از $timeoutSec ثانیه کشته می‌شود و کد ۱۲۴).
function Run-Native($exe, $argLine, $stdinFile, $timeoutSec) {
    # خروجی‌ها در فایل گرفته می‌شود (دردسرِ stderr ِ PowerShell 5.1 را ندارد)
    $base = Join-Path $CtlHome ('run-' + [guid]::NewGuid().ToString('N'))
    $p = @{ FilePath = $exe; ArgumentList = $argLine; NoNewWindow = $true; PassThru = $true; RedirectStandardOutput = ($base + '.out'); RedirectStandardError = ($base + '.err') }
    if ($stdinFile) { $p.RedirectStandardInput = $stdinFile }
    $proc = Start-Process @p
    $null = $proc.Handle
    $timeout = $(if ($timeoutSec) { [int]$timeoutSec } else { 60 })
    $timedOut = $false
    if (-not $proc.WaitForExit($timeout * 1000)) { $timedOut = $true; try { $proc.Kill() } catch {} }
    $o = ''; $e = ''
    if (Test-Path -LiteralPath ($base + '.out')) { $o = [IO.File]::ReadAllText($base + '.out') }
    if (Test-Path -LiteralPath ($base + '.err')) { $e = [IO.File]::ReadAllText($base + '.err') }
    Remove-Item -LiteralPath ($base + '.out'), ($base + '.err') -Force -ErrorAction SilentlyContinue
    return @{ Code = $(if ($timedOut) { 124 } else { $proc.ExitCode }); Out = $o; Err = $e }
}

# دسترسیِ یک فایل را فقط به کاربرِ فعلی می‌دهد (ssh کلیدِ خصوصیِ خوانا برای دیگران را رد می‌کند).
function Lock-ToMe($path) {
    # بدونِ نیاز به دسترسیِ مدیر: فقط کاربرِ فعلی می‌ماند
    $null = & icacls.exe $path /inheritance:r /grant:r ($env:USERNAME + ':F')
}

# آرگومان‌های پایهٔ ssh به سرور (کلیدِ همین رایانه، known_hosts ِ سنجاق‌شده، کاربر، درخواست).
function Ssh-Base($user, $request) {
    return ('-i "{0}" -p {1} -o BatchMode=yes -o ConnectTimeout=20 -o StrictHostKeyChecking=yes -o "UserKnownHostsFile={2}" {3}@{4} {5}' -f `
            (Fs $KeyPath), $SshPort, (Fs $KnownPath), $user, $HostName, $request)
}

# ssh/ssh-keygen/scp را پیدا می‌کند؛ نبودنشان ⇒ خطای فارسی با راهِ نصبِ «OpenSSH Client».
function Ensure-Tools {
    $script:Ssh = Find-Tool 'ssh.exe'
    $script:Keygen = Find-Tool 'ssh-keygen.exe'
    $script:Scp = Find-Tool 'scp.exe'
    if (-not $script:Ssh -or -not $script:Keygen -or -not $script:Scp) {
        throw 'این ویندوز ssh ندارد: تنظیمات ▸ برنامه‌ها ▸ ویژگی‌های اختیاری ▸ «OpenSSH Client» را اضافه کنید.'
    }
}

# جفت‌کلیدِ ed25519 ِ خودِ این رایانه را (یک بار) می‌سازد؛ کلیدِ خصوصی هرگز از اینجا بیرون نمی‌رود. در dryrun فقط چاپ.
function Ensure-Key {
    # فقط یک بار روی همین رایانه ساخته می‌شود
    if (-not (Test-Path -LiteralPath $CtlHome) -and -not $DryRun) { New-Item -ItemType Directory -Force -Path $CtlHome | Out-Null }
    if ((Test-Path -LiteralPath $KeyPath) -and (Test-Path -LiteralPath ($KeyPath + '.pub'))) { return }
    if ($DryRun) { Dry ('ssh-keygen -t ed25519 -> ' + $KeyPath + ' (+ .pub); only the current user may read the private key'); return }
    Remove-Item -LiteralPath $KeyPath, ($KeyPath + '.pub') -Force -ErrorAction SilentlyContinue
    $r = Run-Native $script:Keygen ('-q -t ed25519 -N "" -C pc-remote-controller@{0} -f "{1}"' -f $env:COMPUTERNAME, $KeyPath) $null 30
    if ($r.Code -ne 0) { throw ('ssh-keygen failed: ' + $r.Err) }
    Lock-ToMe $KeyPath
}

# known_hosts را با کلیدِ میزبانِ سنجاق‌شدهٔ سرور می‌نویسد. در dryrun فقط چاپ.
function Write-BaseKnown {
    # کلیدِ میزبان سنجاق است: «StrictHostKeyChecking yes»، هرگز accept-new
    if ($DryRun) { Dry ('write ' + $KnownPath + ' (the server''s host key)'); return }
    [IO.File]::WriteAllText($KnownPath, ($KnownHosts + "`n"), $Utf8)
}

# وضعیتِ ثبتِ این کنترلر (config.json: enrolled, id, at) یا $null.
function Get-State {
    if (Test-Path -LiteralPath $StatePath) { try { return (Get-Content -LiteralPath $StatePath -Raw -Encoding UTF8 | ConvertFrom-Json) } catch {} }
    return $null
}

# کلیدِ «عمومیِ» این رایانه را با دعوتِ داخلِ این فایل در سرور ثبت می‌کند (تکرارپذیر؛ دعوت فقط تا پایانِ درخواست روی دیسک است).
function Enroll-Controller {
    # اگر قبلاً ثبت شده باشد کاری نمی‌کند
    $st = Get-State
    if ($st -and $st.enrolled) { return }
    Say 'ثبتِ این رایانه به‌عنوان کنترلر روی سرور ...'
    $inv = Join-Path $CtlHome 'invite_key'
    $pub = $(if (Test-Path -LiteralPath ($KeyPath + '.pub')) { (Get-Content -LiteralPath ($KeyPath + '.pub') -Raw).Trim() } else { 'ssh-ed25519 AAAA-dry-run' })
    $body = @{ label = ('controller-' + $env:COMPUTERNAME); pubkey = $pub } | ConvertTo-Json -Compress
    if ($DryRun) {
        Dry ('write the invitation key to ' + $inv + ' (current user only), then: ssh ' + $EnrollUser + '@' + $HostName + ':' + $SshPort + ' enroll-ctl <' + $body.Substring(0, 40) + '...>')
        Dry ('save ' + $StatePath + ' and delete the invitation key again')
        return
    }
    [IO.File]::WriteAllBytes($inv, [Convert]::FromBase64String($EnrollKeyB64))
    Lock-ToMe $inv
    $in = Join-Path $CtlHome 'request.json'
    [IO.File]::WriteAllText($in, $body, $Utf8)
    try {
        $a = ('-i "{0}" -p {1} -o BatchMode=yes -o ConnectTimeout=20 -o StrictHostKeyChecking=yes -o "UserKnownHostsFile={2}" {4}@{3} enroll-ctl' -f (Fs $inv), $SshPort, (Fs $KnownPath), $HostName, $EnrollUser)
        $r = Run-Native $script:Ssh $a $in 60
    } finally {
        Remove-Item -LiteralPath $in, $inv -Force -ErrorAction SilentlyContinue
    }
    $line = $r.Out -split "`n" | Where-Object { $_.Trim().StartsWith('{') } | Select-Object -Last 1
    if (-not $line) { throw ('سرور جواب نداد: ' + ($r.Err + ' ' + $r.Out).Trim()) }
    $j = $line | ConvertFrom-Json
    if (-not $j.ok) { throw ('سرور نپذیرفت: ' + $j.message + ' (شاید مهلتِ این فایل تمام شده؛ فایلِ تازه بخواهید)') }
    [IO.File]::WriteAllText($StatePath, (@{ enrolled = $true; id = $j.id; at = (Get-Date).ToString('s') } | ConvertTo-Json -Compress), $Utf8)
}

# known_hosts (سرور + کلیدِ میزبانِ هر کامپیوتر) و ssh_config (پرش از سرور + یک نامِ مستعار برای هر کامپیوتر و برای مسیرِ مستقیم) را می‌نویسد.
function Write-SshConfig {
    # فایل‌ها با هر بارِ گرفتنِ فهرست دوباره ساخته می‌شوند؛ دستی ویرایش نکنید
    $known = @($KnownHosts)
    $cfg = New-Object System.Collections.Generic.List[string]
    $common = @('  IdentitiesOnly yes', ('  IdentityFile "{0}"' -f (Fs $KeyPath)), ('  UserKnownHostsFile "{0}"' -f (Fs $KnownPath)), '  StrictHostKeyChecking yes', '  BatchMode yes', '  ServerAliveInterval 30')
    $cfg.Add('# PC Remote Controller - written by the program; do not edit'); $cfg.Add('Host pcr-jump')
    $cfg.Add('  HostName ' + $HostName); $cfg.Add('  Port ' + $SshPort); $cfg.Add('  User ' + $CtlUser); foreach ($c in $common) { $cfg.Add($c) }
    foreach ($c in $script:Computers) {
        if (-not $c.host_key -or -not $c.port) { continue }
        $known += ('[127.0.0.1]:{0} {1}' -f $c.port, $c.host_key)
        $cfg.Add('Host pcr-' + $c.name); $cfg.Add('  HostName 127.0.0.1'); $cfg.Add('  Port ' + $c.port); $cfg.Add('  User ' + $c.user)
        $cfg.Add('  ProxyJump pcr-jump'); foreach ($x in $common) { $cfg.Add($x) }
        if ($c.direct -and $c.direct.host -and $c.direct.port) {
            $known += ('[{0}]:{1} {2}' -f $c.direct.host, $c.direct.port, $c.host_key)
            $cfg.Add('Host pcr-' + $c.name + '-direct'); $cfg.Add('  HostName ' + $c.direct.host); $cfg.Add('  Port ' + $c.direct.port); $cfg.Add('  User ' + $c.user)
            foreach ($x in $common) { $cfg.Add($x) }
        }
    }
    if ($DryRun) { Dry ('write ' + $KnownPath + ' (' + $known.Count + ' lines) and ' + $CfgPath + ' (' + $cfg.Count + ' lines)'); return }
    [IO.File]::WriteAllText($KnownPath, (($known -join "`n") + "`n"), $Utf8)
    [IO.File]::WriteAllText($CfgPath, (($cfg -join "`n") + "`n"), $Utf8)
}

# نسخهٔ نگه‌داشته‌شدهٔ فهرست (computers.json) را بدونِ هیچ رمز می‌نویسد: رمزِ RustDesk فقط در حافظه می‌ماند و هر بار از سرور گرفته می‌شود
# (پیش‌تر کلِ جوابِ سرور با رمزِ همهٔ کامپیوترها به‌صورتِ متنِ ساده روی دیسک می‌ماند). ورودی: شیءِ جوابِ list.
function Save-ListCache($j) {
    $copy = $j | ConvertTo-Json -Depth 8 | ConvertFrom-Json
    foreach ($c in @($copy.computers)) {
        if ($c.rd -and $c.rd.PSObject.Properties['password']) { $c.rd.PSObject.Properties.Remove('password') }
    }
    [IO.File]::WriteAllText($ListPath, ($copy | ConvertTo-Json -Depth 8 -Compress), $Utf8)
}

# فهرست را از سرور می‌گیرد (دستورِ اجباریِ list ِ کاربرِ کنترلر): کامپیوترها، وضعیتِ تونل/مستقیم/RustDesk، شناسه و رمزِ RustDesk. رمزها فقط در حافظه می‌مانند.
function Load-List {
    # کاربرِ کنترلر روی سرور: @@CTL_USER@@ (فقط همین دستور را می‌تواند)
    if ($DryRun) {
        Dry ('ssh ' + $CtlUser + '@' + $HostName + ':' + $SshPort + ' list   (the server answers with the computers)')
        $script:Computers = @([pscustomobject]@{ name = 'demo-pc'; user = 'user'; port = 22301; windows = 'Windows 10'; tunnel = $true; host_key = 'ssh-ed25519 AAAA';
            direct = $null; rd = [pscustomobject]@{ id = '123456789'; online = $true; password = 'xxxx' } })
        $script:ServerInfo = [pscustomobject]@{ rd_host = $RdHost; rd_port = $RdPort; rd_relay_port = $RdRelay; rd_key = $RdKey }
        return $true
    }
    $r = Run-Native $script:Ssh (Ssh-Base $CtlUser 'list') $null 60
    $line = $r.Out -split "`n" | Where-Object { $_.Trim().StartsWith('{') } | Select-Object -Last 1
    if (-not $line) { $script:LastError = ('سرور جواب نداد: ' + ($r.Err + ' ' + $r.Out).Trim()); return $false }
    $j = $line | ConvertFrom-Json
    if (-not $j.ok) { $script:LastError = [string]$j.message; return $false }
    $script:Computers = @($j.computers)
    $script:ServerInfo = $j.server
    Save-ListCache $j
    Write-SshConfig
    return $true
}

# کامپیوتر روشن است؟ (تونل بالاست یا مسیرِ مستقیم جواب می‌دهد)
function Is-Online($c) { return ($c.tunnel -eq $true) -or ($c.direct -and $c.direct.up -eq $true) }

# نامِ مستعارِ ssh برای رفتن به کامپیوتر: مستقیم (IP ثابت) اگر جواب می‌دهد، وگرنه پرش از راهِ سرور.
function Host-Alias($c) {
    # (دو نامِ مستعار در ssh_config هست: pcr-NAME و pcr-NAME-direct)
    if ($c.direct -and $c.direct.up -eq $true) { return ('pcr-' + $c.name + '-direct') }
    return ('pcr-' + $c.name)
}

# متنِ فارسیِ مسیرِ اتصال برای ستونِ فهرست (مستقیم / از راهِ سرور / —).
function Route-Text($c) {
    if ($c.direct -and $c.direct.up -eq $true) { return 'مستقیم (IP ثابت)' }
    if ($c.tunnel -eq $true) { return 'از راهِ سرور (تونل)' }
    return '—'
}

# ---------------------------------------------------------------- کارهای دکمه‌ها ---------------------------------------------------------
# یک ترمینال باز می‌کند و ssh را در آن اجرا می‌کند: Windows Terminal اگر هست، وگرنه پنجرهٔ معمولی.
function Open-Terminal($title, $argLine) {
    # (در dryrun فقط می‌گوید چه باز می‌شد)
    $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
    if ($DryRun) { Dry ('open a terminal: ssh ' + $argLine); return }
    if ($wt) { Start-Process -FilePath $wt.Source -ArgumentList ('new-tab --title "{0}" "{1}" {2}' -f $title, $script:Ssh, $argLine) }
    else { Start-Process -FilePath $script:Ssh -ArgumentList $argLine }
}

# دکمهٔ «خط فرمان (SSH)»: ترمینالِ تعاملیِ PowerShell روی کامپیوتر (از راهِ سرور، یا مستقیم).
function Act-Ssh($c) {
    Open-Terminal ('PC: ' + $c.name) ('-F "{0}" -t {1}' -f (Fs $CfgPath), (Host-Alias $c))
}

# دکمهٔ «فرمانِ تکی»: یک فرمانِ PowerShell را روی کامپیوتر اجرا می‌کند و {Code, Out, Err} برمی‌گرداند (در dryrun فقط چاپ).
function Act-Command($c, $text) {
    $a = ('-F "{0}" {1} {2}' -f (Fs $CfgPath), (Host-Alias $c), $text)
    if ($DryRun) { Dry ('ssh ' + $a); return @{ Code = 0; Out = '(dry-run)'; Err = '' } }
    return (Run-Native $script:Ssh $a $null 120)
}

# «نام‌مستعار:مسیر» را یک آرگومانِ نقل‌قول‌دار می‌کند تا مسیرِ دارای فاصله (در سمتِ کامپیوترِ راه‌دور) دو تکه نشود.
function Scp-Remote($c, $path) { return ('"{0}:{1}"' -f (Host-Alias $c), $path) }

# دکمهٔ «انتقالِ فایل»: scp در یک پنجرهٔ PowerShell (جهتِ ارسال یا گرفتن)؛ همهٔ مسیرها نقل‌قول‌دار تا فاصله مشکل نسازد.
function Act-Copy($c, $toPc, $local, $remote) {
    $src = $(if ($toPc) { ('"{0}"' -f $local) } else { (Scp-Remote $c $remote) })
    $dst = $(if ($toPc) { (Scp-Remote $c $remote) } else { ('"{0}"' -f $local) })
    $a = ('-F "{0}" {1} {2}' -f (Fs $CfgPath), $src, $dst)
    if ($DryRun) { Dry ('scp ' + $a); return }
    Start-Process -FilePath 'powershell.exe' -ArgumentList ('-NoProfile -NoExit -Command "& ''{0}'' {1}; if ($?) {{ Write-Host ''OK: done'' }} else {{ Write-Host ''FAILED'' }}"' -f $script:Scp, $a)
}

# دکمهٔ RDP (ویندوزِ Pro): تونلِ ssh -L ِ ۳۳۹۰←۳۳۸۹ را از راهِ سرور باز می‌کند و mstsc را می‌زند.
function Act-Rdp($c) {
    $a = ('-F "{0}" -N -L 127.0.0.1:3390:127.0.0.1:3389 {1}' -f (Fs $CfgPath), (Host-Alias $c))
    if ($DryRun) { Dry ('ssh ' + $a + '   then: mstsc /v:127.0.0.1:3390'); return }
    Start-Process -FilePath $script:Ssh -ArgumentList $a -WindowStyle Minimized
    Start-Sleep -Seconds 2
    Start-Process -FilePath 'mstsc.exe' -ArgumentList '/v:127.0.0.1:3390'
}

# تنظیماتِ RustDesk ِ سرور (host, port, relay, key): جوابِ list معتبر است و مقدارهای داخلِ فایل پشتیبان‌اند.
function Rd-Server-Values {
    # (اگر سرور نشانی/کلیدش را عوض کند، همین جا درست می‌شود)
    $s = $script:ServerInfo
    $rh = $(if ($s -and $s.rd_host) { [string]$s.rd_host } else { $RdHost })
    $rp = $(if ($s -and $s.rd_port) { [int]$s.rd_port } else { $RdPort })
    $rr = $(if ($s -and $s.rd_relay_port) { [int]$s.rd_relay_port } else { $RdRelay })
    $rk = $(if ($s -and $s.rd_key) { [string]$s.rd_key } else { $RdKey })
    return @{ host = $rh; port = $rp; relay = $rr; key = $rk }
}

# هر چه مالک در RustDesk2.toml ِ خودش دارد نگه می‌دارد و فقط تنظیماتِ سرورِ «ما» را جایگزین می‌کند. برمی‌گرداند متنِ تازه.
function Merge-RdToml($existing, $v) {
    # بخشِ [options] ِ مالک (مثلاً تم یا رمزِ خودش) دست‌نخورده می‌ماند
    $mine = '^\s*(rendezvous_server|custom-rendezvous-server|relay-server|key|api-server)\s*='
    $top = New-Object System.Collections.Generic.List[string]
    $opt = New-Object System.Collections.Generic.List[string]
    $inOpt = $false
    foreach ($ln in ($existing -split "`r?`n")) {
        if ($ln.Trim() -eq '[options]') { $inOpt = $true; continue }
        if ($ln.Trim().StartsWith('[')) { $inOpt = $false }
        if ($ln -match $mine) { continue }
        if ($inOpt) { if ($ln.Trim()) { $opt.Add($ln) } } else { if ($ln.Trim()) { $top.Add($ln) } }
    }
    $lines = @(("rendezvous_server = '{0}:{1}'" -f $v.host, $v.port)) + @($top) + @('', '[options]',
        ("custom-rendezvous-server = '{0}:{1}'" -f $v.host, $v.port), ("relay-server = '{0}:{1}'" -f $v.host, $v.relay),
        ("key = '{0}'" -f $v.key), ("api-server = '{0}'" -f $RdApi)) + @($opt)
    return (($lines -join "`n") + "`n")
}

# مسیرِ RustDesk ِ نصب‌شده یا نسخهٔ قابل‌حملِ خودمان؛ هیچ‌کدام نبود ⇒ $null.
function Find-RustDesk {
    $inst = Join-Path $env:ProgramFiles 'RustDesk\rustdesk.exe'
    if (Test-Path -LiteralPath $inst) { return $inst }
    if (Test-Path -LiteralPath $RdLocal) { return $RdLocal }
    return $null
}

# RustDesk روی این رایانه نیست: نسخهٔ قابل‌حملِ سنجاق‌شده را از سرور (کانالِ SSH، SHA-256 ِ سنجیده) در پوشهٔ خودمان می‌گیرد. مسیرش را برمی‌گرداند.
function Get-RdClient {
    # (فایلِ ناقص با .part گرفته و فقط پس از سنجشِ SHA-256 جابه‌جا می‌شود)
    $dir = Split-Path $RdLocal
    if ($DryRun) { Dry ('fetch the RustDesk client from the server (ssh ' + $CtlUser + '@' + $HostName + ' rustdesk-exe) into ' + $RdLocal + ' and check SHA-256 ' + $RdSha.Substring(0, 12) + '...'); return $RdLocal }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $tmp = $RdLocal + '.part'
    $null = Start-Process -FilePath $script:Ssh -ArgumentList (Ssh-Base $CtlUser 'rustdesk-exe') -NoNewWindow -Wait -RedirectStandardOutput $tmp -RedirectStandardError ($tmp + '.err')
    Remove-Item -LiteralPath ($tmp + '.err') -Force -ErrorAction SilentlyContinue
    if (-not (Test-Path -LiteralPath $tmp) -or (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ne $RdSha.ToUpper()) {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        throw 'کلاینتِ RustDesk از سرور درست نرسید (SHA-256 نمی‌خواند).'
    }
    Move-Item -LiteralPath $tmp -Destination $RdLocal -Force
    return $RdLocal
}

# دکمهٔ «تصویر (گرافیکی)»: RustDesk را با تنظیمِ سرورِ ما، شناسه و رمزِ آن کامپیوتر راه می‌اندازد (تنظیمِ قبلیِ مالک پشتیبان می‌شود).
function Act-Screen($c) {
    if (-not $c.rd -or -not $c.rd.id) { throw ('روی «' + $c.name + '» هنوز RustDesk راه‌اندازی نشده (فایلِ راه‌اندازیِ تازه را روی آن اجرا کنید).') }
    $v = Rd-Server-Values
    $exe = Find-RustDesk
    if (-not $exe) { $exe = Get-RdClient }
    $cfgDir = Join-Path $env:APPDATA 'RustDesk\config'
    $toml = Join-Path $cfgDir 'RustDesk2.toml'
    $old = $(if (Test-Path -LiteralPath $toml) { [IO.File]::ReadAllText($toml) } else { '' })
    $new = Merge-RdToml $old $v
    $changed = ($old -notmatch [regex]::Escape(("custom-rendezvous-server = '{0}:{1}'" -f $v.host, $v.port))) -or ($old -notmatch [regex]::Escape(("key = '{0}'" -f $v.key))) -or ($old -notmatch [regex]::Escape(("api-server = '{0}'" -f $RdApi)))
    if ($DryRun) {
        if ($changed) { Dry ('back up ' + $toml + ' once (.before-pc-remote-controller) and set OUR server in it: ' + $v.host + ':' + $v.port + ' relay ' + $v.relay + ' key ' + $v.key.Substring(0, 8) + '...') }
        Dry ('start ' + $exe + ' --connect ' + $c.rd.id + ' --password ***'); return
    }
    if ($changed) {
        $running = @(Get-Process rustdesk -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq (Get-Process -Id $PID).SessionId })
        if ($running.Count -gt 0) {
            $ans = [Windows.Forms.MessageBox]::Show('RustDesk الان باز است و روی سرورِ دیگری تنظیم شده. برای اتصال به سرورِ خودتان باید یک بار بسته شود و تنظیمِ سرور عوض شود (نسخهٔ قبلیِ تنظیمات نگه داشته می‌شود). ادامه؟', 'PC Remote', [Windows.Forms.MessageBoxButtons]::YesNo)
            if ($ans -ne [Windows.Forms.DialogResult]::Yes) { return }
            $running | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch {} }
            Start-Sleep -Seconds 2
        }
        New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null
        if ((Test-Path -LiteralPath $toml) -and -not (Test-Path -LiteralPath ($toml + '.before-pc-remote-controller'))) { Copy-Item -LiteralPath $toml -Destination ($toml + '.before-pc-remote-controller') }
        [IO.File]::WriteAllText($toml, $new, $Utf8)
    }
    Start-Process -FilePath $exe -ArgumentList ('--connect {0} --password "{1}"' -f $c.rd.id, $c.rd.password)
}

# ---------------------------------------------------------------- فرم‌های کوچک ----------------------------------------------------
# یک فرمِ کوچکِ تیره و راست‌به‌چپ می‌سازد (عنوان، عرض، ارتفاع).
function New-Dark($title, $w, $h) {
    $f = New-Object Windows.Forms.Form
    $f.Text = $title; $f.ClientSize = New-Object Drawing.Size($w, $h); $f.StartPosition = 'CenterParent'
    $f.RightToLeft = 'Yes'; $f.RightToLeftLayout = $true
    $f.BackColor = [Drawing.Color]::FromArgb(17, 19, 24); $f.ForeColor = [Drawing.Color]::FromArgb(230, 232, 238)
    $f.Font = New-Object Drawing.Font('Tahoma', 10); $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    return $f
}

# دکمهٔ تیره روی فرم می‌گذارد و رویدادِ کلیک را به $cb وصل می‌کند.
function Add-Btn($form, $text, $x, $y, $w, $cb) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.Location = New-Object Drawing.Point($x, $y); $b.Size = New-Object Drawing.Size($w, 36); $b.FlatStyle = 'Flat'
    $b.ForeColor = [Drawing.Color]::FromArgb(230, 232, 238); $b.BackColor = [Drawing.Color]::FromArgb(38, 43, 53)
    $b.Add_Click($cb); $form.Controls.Add($b); return $b
}

# برچسبِ متنی روی فرم می‌گذارد.
function Add-Lbl($form, $text, $x, $y, $w) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text; $l.Location = New-Object Drawing.Point($x, $y); $l.Size = New-Object Drawing.Size($w, 24); $l.ForeColor = [Drawing.Color]::FromArgb(154, 160, 166)
    $form.Controls.Add($l); return $l
}

# جعبهٔ متن روی فرم می‌گذارد (چندخطی اختیاری).
function Add-Box($form, $text, $x, $y, $w, $multi, $h) {
    $t = New-Object Windows.Forms.TextBox
    $t.Text = $text; $t.Location = New-Object Drawing.Point($x, $y); $t.Size = New-Object Drawing.Size($w, $(if ($h) { $h } else { 26 }))
    $t.BackColor = [Drawing.Color]::FromArgb(11, 13, 17); $t.ForeColor = [Drawing.Color]::FromArgb(230, 232, 238); $t.BorderStyle = 'FixedSingle'
    if ($multi) { $t.Multiline = $true; $t.ScrollBars = 'Vertical'; $t.Font = New-Object Drawing.Font('Consolas', 10); $t.RightToLeft = 'No' }
    $form.Controls.Add($t); return $t
}

# فرمِ «انتقالِ فایل»: جهت، مسیرِ محلی (با دکمهٔ انتخاب) و مسیرِ راه‌دور؛ «شروع» Act-Copy را صدا می‌زند.
function Show-FileForm($c, $owner) {
    $f = New-Dark ('انتقالِ فایل - ' + $c.name) 560 300
    Add-Lbl $f 'جهت:' 18 16 80 | Out-Null
    $rUp = New-Object Windows.Forms.RadioButton; $rUp.Text = 'ارسال به آن کامپیوتر'; $rUp.Checked = $true; $rUp.Location = New-Object Drawing.Point(110, 14); $rUp.Size = New-Object Drawing.Size(200, 26); $f.Controls.Add($rUp)
    $rDown = New-Object Windows.Forms.RadioButton; $rDown.Text = 'گرفتن از آن کامپیوتر'; $rDown.Location = New-Object Drawing.Point(330, 14); $rDown.Size = New-Object Drawing.Size(200, 26); $f.Controls.Add($rDown)
    Add-Lbl $f 'فایل روی این رایانه (مسیر کامل):' 18 54 500 | Out-Null
    $tLocal = Add-Box $f '' 18 80 410 $false 0; $tLocal.RightToLeft = 'No'
    Add-Btn $f 'انتخاب…' 436 76 100 {
        if ($rUp.Checked) { $d = New-Object Windows.Forms.OpenFileDialog; if ($d.ShowDialog() -eq 'OK') { $tLocal.Text = $d.FileName } }
        else { $d = New-Object Windows.Forms.FolderBrowserDialog; if ($d.ShowDialog() -eq 'OK') { $tLocal.Text = $d.SelectedPath } }
    } | Out-Null
    Add-Lbl $f 'مسیر روی کامپیوتر راه‌دور (مثل C:/Users/Name/Desktop/x.txt):' 18 120 520 | Out-Null
    $tRemote = Add-Box $f ('C:/Users/' + $c.user + '/Desktop/') 18 146 518 $false 0; $tRemote.RightToLeft = 'No'
    Add-Btn $f 'شروع' 18 200 250 {
        if (-not $tLocal.Text.Trim() -or -not $tRemote.Text.Trim()) { [void][Windows.Forms.MessageBox]::Show('هر دو مسیر لازم است.', 'PC Remote'); return }
        Act-Copy $c $rUp.Checked $tLocal.Text.Trim() $tRemote.Text.Trim(); $f.Close()
    } | Out-Null
    Add-Btn $f 'بستن' 286 200 250 { $f.Close() } | Out-Null
    [void]$f.ShowDialog($owner)
}

# فرمِ «فرمانِ تکی»: یک فرمانِ PowerShell می‌گیرد، اجرا می‌کند و خروجی/خطا/کدِ خروج را نشان می‌دهد.
function Show-CommandForm($c, $owner) {
    $f = New-Dark ('فرمانِ تکی - ' + $c.name) 700 460
    Add-Lbl $f 'یک فرمانِ PowerShell (روی همان کامپیوتر، با دسترسیِ Administrator اجرا می‌شود):' 18 14 660 | Out-Null
    $tCmd = Add-Box $f 'hostname; whoami' 18 40 664 $false 0; $tCmd.RightToLeft = 'No'; $tCmd.Font = New-Object Drawing.Font('Consolas', 10)
    $out = Add-Box $f '' 18 120 664 $true 270
    $out.ReadOnly = $true
    Add-Btn $f 'اجرا' 18 74 200 {
        $out.Text = 'در حال اجرا ...'; $f.Refresh()
        $r = Act-Command $c ('"' + $tCmd.Text.Replace('"', '\"') + '"')
        $out.Text = ($r.Out + $(if ($r.Err) { "`r`n--- stderr ---`r`n" + $r.Err } else { '' }) + "`r`n[exit " + $r.Code + ']').Replace("`n", "`r`n").Replace("`r`r`n", "`r`n")
    } | Out-Null
    Add-Btn $f 'بستن' 482 74 200 { $f.Close() } | Out-Null
    [void]$f.ShowDialog($owner)
}

# ---------------------------------------------------------------- پنجرهٔ اصلی --------------------------------------------------
# پنجرهٔ اصلی: فهرستِ کامپیوترها با وضعیت و دکمه‌های تصویر / خط فرمان / انتقال فایل / فرمانِ تکی / RDP / تازه‌سازی. با $shotPath فقط عکسِ پنجره را در PNG می‌گذارد.
function Show-Main($shotPath) {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $fg = [Drawing.Color]::FromArgb(230, 232, 238)
    $muted = [Drawing.Color]::FromArgb(154, 160, 166)
    $f = New-Object Windows.Forms.Form
    $f.Text = 'PC Remote Controller'
    $f.ClientSize = New-Object Drawing.Size(980, 560); $f.StartPosition = 'CenterScreen'
    $f.RightToLeft = 'Yes'; $f.RightToLeftLayout = $true
    $f.BackColor = [Drawing.Color]::FromArgb(17, 19, 24); $f.ForeColor = $fg; $f.Font = New-Object Drawing.Font('Tahoma', 10)
    $f.FormBorderStyle = 'FixedSingle'; $f.MaximizeBox = $false

    $title = New-Object Windows.Forms.Label
    $title.Text = 'کنترلِ کامپیوترها'; $title.Font = New-Object Drawing.Font('Tahoma', 15, [Drawing.FontStyle]::Bold); $title.Location = New-Object Drawing.Point(18, 12); $title.Size = New-Object Drawing.Size(600, 34)
    $f.Controls.Add($title)
    $sub = New-Object Windows.Forms.Label
    $sub.ForeColor = $muted; $sub.Location = New-Object Drawing.Point(18, 48); $sub.Size = New-Object Drawing.Size(940, 24)
    $f.Controls.Add($sub)

    $lv = New-Object Windows.Forms.ListView
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.MultiSelect = $false; $lv.HideSelection = $false; $lv.GridLines = $false
    $lv.BackColor = [Drawing.Color]::FromArgb(23, 26, 33); $lv.ForeColor = $fg; $lv.BorderStyle = 'FixedSingle'
    $lv.Location = New-Object Drawing.Point(18, 82); $lv.Size = New-Object Drawing.Size(944, 340)
    $lv.RightToLeft = 'Yes'; $lv.RightToLeftLayout = $true; $lv.Font = New-Object Drawing.Font('Tahoma', 10.5)
    foreach ($col in @(@('نام', 150), @('وضعیت', 110), @('تصویر (RustDesk)', 150), @('مسیرِ اتصال', 170), @('کاربر', 110), @('ویندوز', 240))) { [void]$lv.Columns.Add($col[0], $col[1]) }
    $f.Controls.Add($lv)

    $msg = New-Object Windows.Forms.Label
    $msg.Location = New-Object Drawing.Point(18, 430); $msg.Size = New-Object Drawing.Size(944, 26); $msg.ForeColor = $muted
    $f.Controls.Add($msg)

    $selected = {
        if ($lv.SelectedItems.Count -eq 0) { [void][Windows.Forms.MessageBox]::Show('اول یک کامپیوتر را از فهرست انتخاب کنید.', 'PC Remote'); return $null }
        return $lv.SelectedItems[0].Tag
    }
    $fill = {
        $lv.Items.Clear()
        foreach ($c in $script:Computers) {
            $on = Is-Online $c
            $rdText = $(if ($c.rd -and $c.rd.id) { $(if ($c.rd.online -eq $true) { 'آنلاین · ' } elseif ($c.rd.online -eq $false) { 'آفلاین · ' } else { '' }) + $c.rd.id } else { 'نصب نشده' })
            $it = New-Object Windows.Forms.ListViewItem([string]$c.name)
            [void]$it.SubItems.Add($(if ($on) { 'روشن' } else { 'خاموش' }))
            [void]$it.SubItems.Add($rdText)
            [void]$it.SubItems.Add((Route-Text $c))
            [void]$it.SubItems.Add([string]$c.user)
            [void]$it.SubItems.Add([string]$c.windows)
            $it.ForeColor = $(if ($on) { [Drawing.Color]::FromArgb(86, 217, 138) } else { [Drawing.Color]::FromArgb(154, 160, 166) })
            $it.Tag = $c
            [void]$lv.Items.Add($it)
        }
        if ($lv.Items.Count -gt 0) { $lv.Items[0].Selected = $true }
        $on = @($script:Computers | Where-Object { Is-Online $_ }).Count
        $sub.Text = ('سرور: ' + $HostName + '  ·  ' + $script:Computers.Count + ' کامپیوتر، ' + $on + ' روشن  ·  ' + (Get-Date).ToString('HH:mm:ss'))
    }
    $refresh = {
        $msg.Text = 'در حال گرفتنِ فهرست از سرور ...'; $f.Refresh()
        try {
            if (Load-List) { $msg.Text = ''; $msg.ForeColor = $muted } else { $msg.Text = 'خطا: ' + $script:LastError; $msg.ForeColor = [Drawing.Color]::FromArgb(249, 138, 138) }
        } catch { $msg.Text = 'خطا: ' + $_.Exception.Message; $msg.ForeColor = [Drawing.Color]::FromArgb(249, 138, 138) }
        & $fill
    }
    $guard = { param($sb) try { & $sb } catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'PC Remote') } }

    $by = 468
    Add-Btn $f 'تصویر (گرافیکی)' 18 $by 175 { & $guard { $c = & $selected; if ($c) { Act-Screen $c } } } | Out-Null
    Add-Btn $f 'خط فرمان (SSH)' 203 $by 175 { & $guard { $c = & $selected; if ($c) { Act-Ssh $c } } } | Out-Null
    Add-Btn $f 'انتقالِ فایل' 388 $by 160 { & $guard { $c = & $selected; if ($c) { Show-FileForm $c $f } } } | Out-Null
    Add-Btn $f 'فرمانِ تکی' 558 $by 160 { & $guard { $c = & $selected; if ($c) { Show-CommandForm $c $f } } } | Out-Null
    Add-Btn $f 'RDP (ویندوزِ Pro)' 728 $by 140 { & $guard { $c = & $selected; if ($c) { Act-Rdp $c } } } | Out-Null
    Add-Btn $f 'تازه‌سازی' 878 $by 84 { & $refresh } | Out-Null
    $foot = New-Object Windows.Forms.Label
    $foot.ForeColor = $muted; $foot.Font = New-Object Drawing.Font('Tahoma', 9); $foot.Location = New-Object Drawing.Point(18, 516); $foot.Size = New-Object Drawing.Size(944, 30)
    $st = Get-State
    $foot.Text = ('کلیدِ این رایانه روی خودِ همین رایانه می‌ماند · شناسهٔ کنترلر: ' + $(if ($st) { $st.id } else { '-' }) + ' · پوشهٔ داده: ' + $CtlHome)
    $f.Controls.Add($foot)

    & $refresh
    if ($shotPath) {
        $f.Show(); $f.Refresh(); [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 400; [Windows.Forms.Application]::DoEvents()
        $bmp = New-Object Drawing.Bitmap($f.Width, $f.Height)
        $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $f.Width, $f.Height)))
        $bmp.Save($shotPath, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); $f.Close(); $f.Dispose()
        Say ('screenshot: ' + $shotPath)
        return 0
    }
    [void]$f.ShowDialog()
    return 0
}

# ---------------------------------------------------------------- حالت‌های بدونِ پنجره ----------------------------------------------------
# آزمونِ بدونِ پنجره: ثبت (اولین اجرا)، فهرست، بعد از راهِ سرور (پرش) به «یک» کامپیوترِ روشن می‌رود و `hostname` می‌زند.
# $want = نامِ کامپیوتر (selftest NAME)؛ بدونِ آن، اولین کامپیوترِ روشن؛ و برنامه می‌گوید کدام را برداشت (و اگر چند تا روشن بود، آن را هم می‌گوید).
function Self-Test($want) {
    Say 'selftest: key + enrolment + list'
    if (-not (Load-List)) { throw ('list failed: ' + $script:LastError) }
    Say ('selftest: ' + $script:Computers.Count + ' computer(s)')
    foreach ($c in $script:Computers) { Say ('  ' + $c.name + '  online=' + (Is-Online $c) + '  route=' + (Route-Text $c) + '  rd=' + $(if ($c.rd) { $c.rd.id + ' online=' + $c.rd.online } else { '-' })) }
    $online = @($script:Computers | Where-Object { Is-Online $_ })
    if ($want) {
        $c = $script:Computers | Where-Object { $_.name -eq $want } | Select-Object -First 1
        if (-not $c) { throw ('کامپیوتری به نام «' + $want + '» در فهرست نیست.') }
        if (-not (Is-Online $c)) { Say ('selftest: ' + $want + ' is offline; nothing to test'); return 1 }
    } else {
        $c = $online | Select-Object -First 1
        if (-not $c) { Say 'selftest: no computer is online; stopping after the list'; return 0 }
        if ($online.Count -gt 1) { Say ('selftest: ' + $online.Count + ' computers are online (' + (($online | ForEach-Object { $_.name }) -join ', ') + '); testing «' + $c.name + '». To test another one:  selftest NAME') }
    }
    $r = Act-Command $c '"hostname"'
    Say ('selftest: ssh through the jump host to ' + $c.name + ' -> exit ' + $r.Code + ' : ' + $r.Out.Trim())
    if ($r.Code -ne 0) { Say ('selftest: stderr: ' + $r.Err.Trim()); return 1 }
    Say 'selftest: OK'
    return 0
}

# یک کامپیوتر را با نامش از فهرستِ گرفته‌شده برمی‌گرداند (یا خطای فارسیِ روشن).
function Find-Computer($name) {
    # یک کامپیوتر را با نامش از فهرستِ گرفته‌شده برمی‌گرداند (یا خطای فارسیِ روشن)
    $c = $script:Computers | Where-Object { $_.name -eq $name } | Select-Object -First 1
    if (-not $c) { throw ('کامپیوتری به نام «' + $name + '» در فهرست نیست.') }
    return $c
}

# حالتِ خطِ فرمان (بدونِ پنجره): list | screen NAME | run NAME فرمان | put/get NAME مسیرها. برمی‌گرداند کدِ خروج.
function Cli-Mode($mode, $rest) {
    # حالتِ خطِ فرمان (بدونِ پنجره): list | screen NAME | run NAME فرمان | put/get NAME مسیرها.  برمی‌گرداند کدِ خروج.
    Add-Type -AssemblyName System.Windows.Forms
    if (-not (Load-List)) { throw ('list failed: ' + $script:LastError) }
    if ($mode -eq 'list') {
        foreach ($c in $script:Computers) { Say ($c.name + '  online=' + (Is-Online $c) + '  route=' + (Route-Text $c) + '  rd=' + $(if ($c.rd) { $c.rd.id + ' online=' + $c.rd.online } else { '-' })) }
        return 0
    }
    if (-not $rest -or -not $rest[0]) { throw 'نامِ کامپیوتر را بدهید.' }
    $c = Find-Computer $rest[0]
    if ($mode -eq 'screen') { Act-Screen $c; Say ('screen: the RustDesk client was started for ' + $c.name); return 0 }
    if ($mode -eq 'put' -or $mode -eq 'get') {
        # put NAME محلی راه‌دور  |  get NAME راه‌دور محلی   (scp از راهِ سرور؛ بدونِ پنجره، نتیجه روی خروجی)
        if ($rest.Count -lt 3) { throw 'put/get: NAME و دو مسیر لازم است.' }
        $src = $(if ($mode -eq 'put') { ('"{0}"' -f $rest[1]) } else { (Scp-Remote $c $rest[1]) })
        $dst = $(if ($mode -eq 'put') { (Scp-Remote $c $rest[2]) } else { ('"{0}"' -f $rest[2]) })
        $r = Run-Native $script:Scp ('-F "{0}" {1} {2}' -f (Fs $CfgPath), $src, $dst) $null 300
        if ($r.Out) { Say $r.Out.TrimEnd() }
        if ($r.Err) { Say ('stderr: ' + $r.Err.TrimEnd()) }
        Say ($mode + ': exit ' + $r.Code)
        return $r.Code
    }
    $text = Raw-After $env:PCR_ARGS 2          # «run NAME …»: از تکهٔ سوم به بعد، دقیقاً همان‌طور که تایپ شده
    if (-not $text) { $text = (@($rest | Select-Object -Skip 1) -join ' ') }
    if (-not $text) { throw 'فرمان را بدهید.' }
    $r = Act-Command $c ('"' + $text.Replace('"', '\"') + '"')
    Say $r.Out.TrimEnd()
    if ($r.Err) { Say ('stderr: ' + $r.Err.TrimEnd()) }
    return $r.Code
}

# dryrun: ثبت (چاپ)، فهرستِ ساختگی و همهٔ پنج کارِ دکمه‌ها را فقط چاپ می‌کند؛ هیچ چیز اجرا یا ساخته نمی‌شود.
function Dry-Actions {
    Say '*** DRY RUN: nothing is started or changed; every action is only printed ***'
    $null = Load-List
    $c = $script:Computers | Select-Object -First 1
    Write-SshConfig
    Say '--- button «تصویر (گرافیکی)»'; try { Act-Screen $c } catch { Say ('(' + $_.Exception.Message + ')') }
    Say '--- button «خط فرمان (SSH)»'; Act-Ssh $c
    Say '--- button «انتقالِ فایل» (send)'; Act-Copy $c $true 'C:\temp\x.txt' ('C:/Users/' + $c.user + '/Desktop/')
    Say '--- button «فرمانِ تکی»'; $null = Act-Command $c '"hostname"'
    Say '--- button «RDP»'; Act-Rdp $c
    Say 'PCR-RESULT: ok'
    return 0
}

# --- نقطهٔ ورود: ابزارها، کلید، known_hosts؛ سپس بر اساسِ آرگومان: dryrun / selftest / shot / حالتِ خطِ فرمان / پنجره. خطا ⇒ پیام + کدِ ۱
try {
    $script:LastError = ''
    Ensure-Tools
    Ensure-Key
    Write-BaseKnown
    if ($DryRun) { Add-Type -AssemblyName System.Windows.Forms; Enroll-Controller; $code = Dry-Actions }
    else {
        Enroll-Controller
        if ($Cmd -eq 'selftest') { $code = Self-Test ($Tokens | Select-Object -Skip 1 -First 1) }
        elseif ($Cmd -eq 'shot') { $code = Show-Main ($Tokens | Select-Object -Skip 1 -First 1) }
        elseif ($Cmd -in @('list', 'screen', 'run', 'put', 'get')) { $code = Cli-Mode $Cmd @($Tokens | Select-Object -Skip 1) }
        else { $code = Show-Main $null }
    }
} catch {
    Say ('[!] ' + $_.Exception.Message)
    if (-not $Cmd) { try { Add-Type -AssemblyName System.Windows.Forms; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'PC Remote Controller') } catch {} }
    $code = 1
}
exit $code
