@echo off
rem ======================================================================================================
rem  PC Remote Controller (v2.2) - the owner's own console for his computers (Windows, one file, ONE double-click).
rem    * FIRST RUN SETS ITSELF UP: finds or fetches the ssh client (no Administrator rights needed), makes this computer's own SSH key,
rem      registers it with the server using the invitation inside this file (valid until @@EXPIRES@@; revoke it afterwards with `pc revoke`),
rem      and (v2.2) fetches the RustDesk client from the server right on the first run too (not only when [Screen] is first pressed)
rem    * the list of computers: online/offline (since when), health, last error (asked from the owner's server over SSH)
rem    * [Screen]  the graphical desktop (RustDesk, connected to the owner's own server only; this program NEVER rewrites your own RustDesk settings)
rem    * [Command line]  PowerShell on the computer over SSH, through the server as a jump host (or straight, for fixed-IP computers: the
rem      program first checks that the direct address answers from THIS PC and otherwise falls back to the tunnel, then to a jump to the direct address)
rem    * [File transfer], [One command]
rem    * [Diagnose]  asks the server what is wrong with a chosen computer and tells it in Persian (code PCR-Exxx, what to do, what to install);
rem      "fix it" repairs what can be repaired from afar
rem  Every problem is explained in Persian with a code, what to do, what to install and a "fix it" button. Log: %LOCALAPPDATA%\PCRemoteController\logs
rem  State: %LOCALAPPDATA%\PCRemoteController (the computer list is stored encrypted for this Windows user, DPAPI). Remove: delete that folder.
rem  Options: (none) = window | setup | list | screen NAME | run NAME COMMAND | put NAME LOCAL REMOTE | get NAME REMOTE LOCAL | diagnose [NAME]
rem           | doctor NAME [--fix] | rdsetup | selftest [NAME] | dryrun [put|get|run|screen NAME ...: prints the exact command lines, runs nothing] | shot FILE.png (v2.2.2: the picture is drawn in memory and NO window ever appears - not even for a missing FILE or a failing step: those are console text + exit code 2/1)
rem  (a path with spaces goes in double quotes:  put NAME "C:\my files\a.txt" "C:/Users/me/My Documents/a.txt")
rem ======================================================================================================
setlocal
set "PCR_SELF=%~f0"
set "PCR_ARGS=%*"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:PCR_SELF); $i=$s.IndexOf('#<PS1'+'>'); Invoke-Expression $s.Substring($i)"
set "PCR_RC=%ERRORLEVEL%"
echo %PCR_ARGS% | findstr /i /b /c:"selftest" /c:"dryrun" /c:"shot" /c:"list" /c:"screen" /c:"run" /c:"put" /c:"get" /c:"diagnose" /c:"doctor" /c:"rdsetup" /c:"setup" >nul && exit /b %PCR_RC%
if not "%PCR_RC%"=="0" pause
exit /b %PCR_RC%
#<PS1>
# ======================================================================================================
# بخشِ PowerShell ِ PC-Remote-Controller (بخشِ بالا فقط پوستهٔ .bat است): کنسولِ شخصیِ مالک برای کامپیوترهایش.
# ورودی (آرگومان‌های PCR_ARGS): بدونِ آرگومان = پنجره | setup | list | screen NAME | run NAME فرمان | put NAME محلی راه‌دور |
#   get NAME راه‌دور محلی | diagnose [NAME] | doctor NAME [--fix] | rdsetup (RustDesk ِ خودِ مالک را روی سرورِ ما تنظیم می‌کند؛ فقط اگر بخواهید) | selftest [NAME] | dryrun | shot FILE.png   (مسیرِ دارای فاصله را در نقل‌قول بگذارید).
# خروجی: کدِ خروج؛ در حالتِ بدونِ پنجره، متنِ نتیجه روی کنسول.
# اثرِ جانبی: فقط پوشهٔ %LOCALAPPDATA%\PCRemoteController (کلیدِ خودِ این رایانه، known_hosts، ssh_config، لاگِ چرخشی، فهرستِ رمزشده با DPAPI، و در
#   صورتِ نبودِ ssh نسخهٔ قابل‌حملِ OpenSSH ِ سنجاق‌شده). نیازی به Administrator نیست. تنظیماتِ RustDesk ِ خودِ مالک هرگز بازنویسی نمی‌شود: «تصویر» با
#   «شناسه@سرور» و یک پروندهٔ همتای (peers) جدا وصل می‌شود. dryrun همه‌چیز را فقط چاپ می‌کند.
# آزمون (فقط dryrun / PCR_TEST=1): PCR_INJECT=PCR-E103 ... خطا را تزریق می‌کند؛ PCR_CTL_HOME پوشهٔ داده، PCR_LOG_DIR لاگ، PCR_SHOT_DIR عکسِ پنجره‌ها را عوض می‌کند.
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
$ZipSha = '@@ZIP_SHA256@@'
$ZipUrl = '@@OPENSSH_ZIP_URL@@'
$Expires = '@@EXPIRES@@'
$CtlUser = '@@CTL_USER@@'
$EnrollUser = '@@ENROLL_USER@@'
# --- پوشهٔ داده و مسیرهای فایل‌ها (PCR_CTL_HOME برای آزمون)
$Utf8 = New-Object Text.UTF8Encoding $false
$Area = 'controller'
$CtlHome = $(if ($env:PCR_CTL_HOME) { $env:PCR_CTL_HOME } else { Join-Path $env:LOCALAPPDATA 'PCRemoteController' })
$KeyPath = Join-Path $CtlHome 'ctl_key'
$KnownPath = Join-Path $CtlHome 'known_hosts'
$CfgPath = Join-Path $CtlHome 'ssh_config'
$StatePath = Join-Path $CtlHome 'config.json'
$ListPath = Join-Path $CtlHome 'computers.dat'          # فهرست، رمزشده با DPAPI (فقط همین کاربرِ ویندوز می‌خواند)
$RdLocal = Join-Path $CtlHome 'rustdesk\rustdesk.exe'
$SshPortableDir = Join-Path $CtlHome 'openssh'
$script:TmpDir = Join-Path $CtlHome 'tmp'
$script:PortableSsh = $null
$script:Computers = @()
$script:ServerInfo = $null
$script:Offline = $false                                # فهرست از حافظهٔ رمزشده آمده (سرور در دسترس نبود)
$script:ListError = $null
$script:DirectProbe = @{}                               # نتیجهٔ سنجشِ «آیا از این رایانه به نشانیِ مستقیم می‌رسیم؟» به ازای هر کامپیوتر: @{ ok; at }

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
$DryRun = ($Tokens -contains 'dryrun')
$Cmd = $Tokens | Where-Object { $_ -ne 'dryrun' -and $_ -ne 'nogui' } | Select-Object -First 1
# v2.2.2 (قانونِ مالک: روی صفحهٔ او پنجرهٔ آزمون نه): `shot` هرگز و در هیچ مسیری پنجره نشان نمی‌دهد. $ShotMode آن را می‌شناسد و $NoGui را روشن می‌کند؛ پس
# Can-Ask / Show-FaDialog / Show-Or-Shoot / Decide-Action / Open-Terminal / Act-Screen همه «بی‌پنجره» رفتار می‌کنند و خطا فقط روی کنسول و در کدِ خروج می‌آید.
$ShotMode = ($Cmd -eq 'shot')
$ShotFile = $(if ($ShotMode) { [string]($Tokens | Where-Object { $_ -ne 'dryrun' -and $_ -ne 'nogui' } | Select-Object -Skip 1 -First 1) } else { '' })      # نامِ فایلِ PNG بعد از shot ('' = داده نشده)
$NoGui = (($Tokens -contains 'nogui') -or ($env:PCR_NOGUI -eq '1') -or $ShotMode)        # «nogui»: هیچ پنجره/ترمینال/RustDesk ِ گرافیکی باز نمی‌شود (آزمونِ بی‌مزاحمت)؛ فقط متن چاپ می‌شود. shot همیشه nogui است (عکس در حافظه کشیده می‌شود)
# حالت‌های خطِ فرمان پنجره باز نمی‌کنند (فقط متن)؛ پنجره فقط در حالتِ بدونِ آرگومان هست (shot هم فقط در حافظه می‌کشد و هیچ پنجره‌ای نشان نمی‌دهد)
$Silent = ($Cmd -in @('setup', 'list', 'screen', 'run', 'put', 'get', 'diagnose', 'doctor', 'rdsetup', 'selftest', 'shot'))

@@COMMON_PS@@

# اسلشِ رو به جلو (همان چیزی که ssh_config و گزینه‌های ssh روی ویندوز می‌پذیرند).
function Fs($p) { return ([string]$p).Replace('\', '/') }

# ---------------------------------------------------------------- DPAPI (فهرستِ رمزشده) --------------------------------------
# متنی را با DPAPI ِ کاربرِ فعلی رمز می‌کند (فقط همین کاربرِ ویندوز روی همین رایانه آن را باز می‌کند) و Base64 برمی‌گرداند.
function Protect-Text($text) {
    Add-Type -AssemblyName System.Security
    $entropy = [Text.Encoding]::UTF8.GetBytes('PCRemoteController-v2')
    return [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes([string]$text), $entropy, [Security.Cryptography.DataProtectionScope]::CurrentUser))
}

# عکسِ Protect-Text: Base64 ← متنِ اصلی؛ خراب/از کاربرِ دیگر ⇒ $null.
function Unprotect-Text($b64) {
    try {
        Add-Type -AssemblyName System.Security
        $entropy = [Text.Encoding]::UTF8.GetBytes('PCRemoteController-v2')
        return [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($b64), $entropy, [Security.Cryptography.DataProtectionScope]::CurrentUser))
    } catch { return $null }
}

# ---------------------------------------------------------------- ابزارها، کلید، ثبت ---------------------------------------------
# پوشهٔ داده را می‌سازد و لاگ را باز می‌کند (خطا ⇒ PCR-E113). در dryrun فقط اگر PCR_CTL_HOME / PCR_LOG_DIR داده شده بسازد.
function Ensure-Home {
    Inject-Throw 'PCR-E113' 'cannot write to the data folder: Access is denied'
    if (-not (Test-Path -LiteralPath $CtlHome)) {
        if ($DryRun -and -not $env:PCR_CTL_HOME) { return }
        try { New-Item -ItemType Directory -Force -Path $CtlHome | Out-Null } catch { throw ('cannot write to the data folder: ' + $_.Exception.Message) }
    }
    if (-not $DryRun -or $env:PCR_CTL_HOME) {
        New-Item -ItemType Directory -Force -Path $script:TmpDir | Out-Null
        Get-ChildItem -LiteralPath $script:TmpDir -Filter 'run-*' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue      # بقایای اجرای قطع‌شده (ممکن است محتوای فهرست باشد)
        Remove-Item -LiteralPath (Join-Path $CtlHome 'computers.json') -Force -ErrorAction SilentlyContinue                                           # نسخهٔ قدیمیِ متنِ ساده
    }
    Log-Init (Join-Path $CtlHome 'logs') 'controller.log'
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

# ssh/ssh-keygen/scp را پیدا می‌کند (ویندوز، Program Files، نسخهٔ قابل‌حملِ خودمان، PATH)؛ نبودنشان ⇒ خطای PCR-E101 (با «درستش کن»: دریافتِ نسخهٔ قابل‌حمل).
function Ensure-Tools {
    Inject-Throw 'UNKNOWN' 'unexpected failure 0x80004005 while looking for the tools'
    Inject-Throw 'PCR-E101' 'ssh.exe was not found on this Windows (OpenSSH client)'
    $pd = Get-ChildItem -LiteralPath $SshPortableDir -Recurse -Filter ssh.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pd -and -not $script:PortableSsh) { $script:PortableSsh = $pd.DirectoryName }
    $script:Ssh = Find-Tool 'ssh.exe'
    $script:Keygen = Find-Tool 'ssh-keygen.exe'
    $script:Scp = Find-Tool 'scp.exe'
    if (-not $script:Ssh -or -not $script:Keygen -or -not $script:Scp) {
        if ($DryRun) { $script:Ssh = 'ssh.exe'; $script:Keygen = 'ssh-keygen.exe'; $script:Scp = 'scp.exe'; return }
        throw 'ssh.exe was not found on this Windows (OpenSSH client): Settings > Apps > Optional features > add "OpenSSH Client"'
    }
}

# «درستش کن» برای PCR-E101: بستهٔ OpenSSH ِ سنجاق‌شده (GitHub) را در پوشهٔ برنامه (بدونِ دسترسیِ مدیر) باز می‌کند. تا ۴ بار با backoff؛ SHA-256 سنجیده می‌شود.
function Install-SshPortable {
    if ($DryRun) { Dry ('download ' + $ZipUrl + ' (SHA-256 ' + $ZipSha.Substring(0, 12) + '...) and unpack it into ' + $SshPortableDir + ' (no Administrator rights needed)'); return $true }
    if (-not $ZipUrl) { return $false }
    New-Item -ItemType Directory -Force -Path $SshPortableDir | Out-Null
    $zip = Join-Path $SshPortableDir 'OpenSSH-Win64.zip'
    Invoke-Retry 'download OpenSSH' {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        (New-Object Net.WebClient).DownloadFile($ZipUrl, $zip)
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $ZipSha.ToUpper()) { Remove-Item -LiteralPath $zip -Force; throw 'the OpenSSH package is damaged (SHA-256 does not match)' }
    } 4 3 | Out-Null
    Expand-Archive -LiteralPath $zip -DestinationPath $SshPortableDir -Force
    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
    $pd = Get-ChildItem -LiteralPath $SshPortableDir -Recurse -Filter ssh.exe | Select-Object -First 1
    if (-not $pd) { return $false }
    $script:PortableSsh = $pd.DirectoryName
    return $true
}

# جفت‌کلیدِ ed25519 ِ خودِ این رایانه را (یک بار) می‌سازد؛ کلیدِ خصوصی هرگز از اینجا بیرون نمی‌رود. در dryrun فقط چاپ.
function Ensure-Key {
    Inject-Throw 'PCR-E102' 'ssh-keygen failed: cannot create the key'
    # فقط یک بار روی همین رایانه ساخته می‌شود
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

# پاسخِ JSON ِ یک درخواستِ ssh را از خروجیِ برنامه بیرون می‌کشد؛ اگر پاسخی نبود استثنا با متنِ خامِ ssh (تا با فهرستِ خطا شناخته شود).
function Json-Reply($r) {
    $line = $r.Out -split "`n" | Where-Object { $_.Trim().StartsWith('{') } | Select-Object -Last 1
    if (-not $line) { throw ('the server did not answer: ' + ($r.Err + ' ' + $r.Out).Trim()) }
    return ($line | ConvertFrom-Json)
}

# کلیدِ «عمومیِ» این رایانه را با دعوتِ داخلِ این فایل در سرور ثبت می‌کند (تکرارپذیر؛ دعوت فقط تا پایانِ درخواست روی دیسک است).
# منقضی ⇒ PCR-E104؛ سرور نپذیرفت ⇒ PCR-E105؛ نرسید ⇒ PCR-E103.
function Enroll-Controller {
    # اگر قبلاً ثبت شده باشد کاری نمی‌کند
    $st = Get-State
    if ($st -and $st.enrolled) { return }
    Inject-Throw 'PCR-E103' 'ssh: connect to host server port 22: Connection timed out'
    Inject-Throw 'PCR-E106' 'WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!'
    Say 'ثبتِ این رایانه به‌عنوان کنترلر روی سرور ...'
    $inv = Join-Path $CtlHome 'invite_key'
    $pub = $(if (Test-Path -LiteralPath ($KeyPath + '.pub')) { (Get-Content -LiteralPath ($KeyPath + '.pub') -Raw).Trim() } else { 'ssh-ed25519 AAAA-dry-run' })
    $body = @{ label = ('controller-' + $env:COMPUTERNAME); pubkey = $pub } | ConvertTo-Json -Compress
    if ($DryRun) {
        Dry ('write the invitation key to ' + $inv + ' (current user only), then: ssh ' + $EnrollUser + '@' + $HostName + ':' + $SshPort + ' enroll-ctl <' + $body.Substring(0, 40) + '...>')
        Dry ('save ' + $StatePath + ' and delete the invitation key again')
        if (Test-Inject 'PCR-E104') { throw 'this setup file has expired - ask for a new one' }
        if (Test-Inject 'PCR-E105') { throw 'the server refused: the key must be ssh-ed25519' }
        return
    }
    if (-not $EnrollKeyB64) { throw 'this setup file has expired (it holds no invitation)' }
    [IO.File]::WriteAllBytes($inv, [Convert]::FromBase64String($EnrollKeyB64))
    Lock-ToMe $inv
    $in = Join-Path $script:TmpDir 'request.json'
    [IO.File]::WriteAllText($in, $body, $Utf8)
    try {
        $a = ('-i "{0}" -p {1} -o BatchMode=yes -o ConnectTimeout=20 -o StrictHostKeyChecking=yes -o "UserKnownHostsFile={2}" {4}@{3} enroll-ctl' -f (Fs $inv), $SshPort, (Fs $KnownPath), $HostName, $EnrollUser)
        $r = Invoke-Retry 'register this computer with the server' { Run-Native $script:Ssh $a $in 60 } 3 3 'HOST IDENTIFICATION|Permission denied'
    } finally {
        Remove-Item -LiteralPath $in, $inv -Force -ErrorAction SilentlyContinue
    }
    $j = Json-Reply $r
    if (-not $j.ok) { throw ('the server refused: ' + $j.message) }
    [IO.File]::WriteAllText($StatePath, (@{ enrolled = $true; id = $j.id; at = (Get-Date).ToString('s') } | ConvertTo-Json -Compress), $Utf8)
}

# «درستش کن»: ثبتِ دوبارهٔ این رایانه (وضعیتِ قبلی را پاک می‌کند و با دعوتِ داخلِ فایل دوباره ثبت می‌کند).
function Fix-Reenroll {
    if ($DryRun) { Dry 'delete config.json and register this computer again with the invitation inside this file'; return $true }
    Remove-Item -LiteralPath $StatePath -Force -ErrorAction SilentlyContinue
    Enroll-Controller
    return $true
}

# اجرای یک تعمیرِ نام‌دار (شناسه‌ها در windows/errors.json: فیلدِ fix). برمی‌گرداند موفقیت.
function Fix-Action($id, $err) {
    switch ($id) {
        'install-ssh-portable' { return (Install-SshPortable) }
        're-enroll' { return (Fix-Reenroll) }
        'rd-config-ours' { return (Apply-OurRdConfig) }
        'retry' { return $true }
        default { Log 'WARN' ('unknown fix ' + $id); return $false }
    }
}

# یک گام را با «مدیریتِ خطا» اجرا می‌کند: استثنا ⇒ کدِ شناخته‌شده ⇒ خطای فارسی ⇒ «درستش کن / دوباره» (تا ۳ بار). نشد ⇒ استثنای PCR-ABORT با کد.
function Guard($title, $defaultCode, [scriptblock]$body) {
    for ($try = 1; $try -le 3; $try++) {
        try { & $body; return }
        catch {
            $msg = $_.Exception.Message
            if ($msg -like 'PCR-ABORT*') { throw }
            $code = Err-Match $msg 'PCR-E190'                      # ناشناخته ⇒ PCR-E190 (مرحله + پیامِ اصلی + مسیرِ لاگ)؛ $defaultCode فقط راهنمای خواننده است
            $o = Report-Error $code $msg $title
            if ($try -ge 3) { throw ('PCR-ABORT ' + $code) }
            $act = Decide-Action $o $true
            if ($act -eq 'fix') { [void](Apply-Fix $o); continue }
            if ($act -eq 'retry') { continue }
            throw ('PCR-ABORT ' + $code)
        }
    }
}

# known_hosts (سرور + کلیدِ میزبانِ هر کامپیوتر) و ssh_config (پرش از سرور + برای هر کامپیوتر: pcr-NAME = از راهِ تونل؛ و اگر IP ثابت دارد pcr-NAME-direct = مستقیم با مهلتِ کوتاه و pcr-NAME-via = پرش از سرور به نشانیِ مستقیم) را می‌نویسد.
function Write-SshConfig {
    # فایل‌ها با هر بارِ گرفتنِ فهرست دوباره ساخته می‌شوند؛ دستی ویرایش نکنید
    $known = @($KnownHosts)
    $cfg = New-Object System.Collections.Generic.List[string]
    $common = @('  IdentitiesOnly yes', ('  IdentityFile "{0}"' -f (Fs $KeyPath)), ('  UserKnownHostsFile "{0}"' -f (Fs $KnownPath)), '  StrictHostKeyChecking yes', '  BatchMode yes', '  ServerAliveInterval 30', '  ConnectTimeout 20')
    $cfg.Add('# PC Remote Controller - written by the program; do not edit'); $cfg.Add('Host pcr-jump')
    $cfg.Add('  HostName ' + $HostName); $cfg.Add('  Port ' + $SshPort); $cfg.Add('  User ' + $CtlUser); foreach ($c in $common) { $cfg.Add($c) }
    foreach ($c in $script:Computers) {
        if (-not $c.host_key -or -not $c.port) { continue }
        $known += ('[127.0.0.1]:{0} {1}' -f $c.port, $c.host_key)
        $cfg.Add('Host pcr-' + $c.name); $cfg.Add('  HostName 127.0.0.1'); $cfg.Add('  Port ' + $c.port); $cfg.Add('  User ' + $c.user)
        $cfg.Add('  ProxyJump pcr-jump'); foreach ($x in $common) { $cfg.Add($x) }
        if ($c.direct -and $c.direct.host -and $c.direct.port) {
            $known += ('[{0}]:{1} {2}' -f $c.direct.host, $c.direct.port, $c.host_key)
            # مستقیم از این رایانه (مهلتِ اتصال کوتاه: اگر فایروالِ آن کامپیوتر ما را نمی‌پذیرد زود به راهِ دیگر برویم؛ اولین مقدارِ ssh_config برنده است)
            $cfg.Add('Host pcr-' + $c.name + '-direct'); $cfg.Add('  HostName ' + $c.direct.host); $cfg.Add('  Port ' + $c.direct.port); $cfg.Add('  User ' + $c.user)
            $cfg.Add('  ConnectTimeout 8'); foreach ($x in $common) { $cfg.Add($x) }
            # پرش از سرور به نشانیِ مستقیم: وقتی تونل پایین است و فایروالِ آن کامپیوتر فقط سرور را می‌پذیرد (سرور permitopen ِ این نشانی را دارد)
            $cfg.Add('Host pcr-' + $c.name + '-via'); $cfg.Add('  HostName ' + $c.direct.host); $cfg.Add('  Port ' + $c.direct.port); $cfg.Add('  User ' + $c.user)
            $cfg.Add('  ProxyJump pcr-jump'); foreach ($x in $common) { $cfg.Add($x) }
        }
    }
    if ($DryRun) { Dry ('write ' + $KnownPath + ' (' + $known.Count + ' lines) and ' + $CfgPath + ' (' + $cfg.Count + ' lines)'); return }
    [IO.File]::WriteAllText($KnownPath, (($known -join "`n") + "`n"), $Utf8)
    [IO.File]::WriteAllText($CfgPath, (($cfg -join "`n") + "`n"), $Utf8)
}

# فهرستِ کامپیوترها را (کاملِ با رمزهای RustDesk) رمزشده با DPAPI روی دیسک می‌گذارد: برای وقتی که سرور در دسترس نیست (وضعِ آخرین‌باری که دیده شد).
# هیچ رمزی به‌صورتِ متنِ ساده روی دیسک نمی‌ماند. ورودی: شیءِ جوابِ list.
function Save-ListCache($j) {
    if ($DryRun) { Dry ('save the list encrypted with DPAPI to ' + $ListPath + ' (no plain-text passwords on disk)'); return }
    [IO.File]::WriteAllText($ListPath, (Protect-Text ($j | ConvertTo-Json -Depth 8 -Compress)), $Utf8)
}

# فهرستِ رمزشدهٔ آخرین بار را می‌خواند (یا $null اگر نیست/خراب است).
function Load-ListCache {
    if (-not (Test-Path -LiteralPath $ListPath)) { return $null }
    $t = Unprotect-Text ([IO.File]::ReadAllText($ListPath))
    if (-not $t) { return $null }
    try { return ($t | ConvertFrom-Json) } catch { return $null }
}

# اختلافِ ساعتِ این رایانه با سرور را می‌سنجد (از server_time ِ پاسخ)؛ بیشتر از ۵ دقیقه ⇒ PCR-E112 (هشدار). برمی‌گرداند ثانیه.
function Check-Clock($serverTime) {
    $skew = $null
    if ($serverTime) { $skew = [int]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$serverTime) }
    if (Test-Inject 'PCR-E112') { $skew = 900 }
    if ($null -ne $skew -and [Math]::Abs($skew) -gt 300) { [void](Report-Error 'PCR-E112' ('the clock differs from the server by ' + $skew + ' s') 'clock') }
    return $skew
}

# فهرست را از سرور می‌گیرد (دستورِ اجباریِ list ِ کاربرِ کنترلر): کامپیوترها، وضعیتِ تونل/مستقیم/RustDesk، سلامت، شناسه و رمزِ RustDesk.
# موفق ⇒ $true (و فهرستِ رمزشده به‌روز می‌شود). شکست ⇒ $false، خطای فارسی در $script:ListError و فهرستِ آخرین‌بار (اگر هست) با $script:Offline.
function Load-List {
    # کاربرِ کنترلر روی سرور: pcctl (فقط همین دستورها را می‌تواند)
    $script:ListError = $null; $script:Offline = $false
    if ($DryRun) {
        Dry ('ssh ' + $CtlUser + '@' + $HostName + ':' + $SshPort + ' list   (the server answers with the computers)')
        try {
            Inject-Throw 'PCR-E103' 'ssh: connect to host server port 22: Connection timed out'
            Inject-Throw 'PCR-E107' 'pcctl@server: Permission denied (publickey).'
            Inject-Throw 'PCR-E106' 'WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!'
        } catch { $m = $_.Exception.Message; $script:ListError = Report-Error (Err-Match $m 'PCR-E103') $m 'the computer list'; $script:Offline = $true }
        $script:Computers = @([pscustomobject]@{ name = 'demo-pc'; user = 'user'; port = 22301; windows = 'Windows 10'; tunnel = $true; host_key = 'ssh-ed25519 AAAA';
            direct = $null; rd = [pscustomobject]@{ id = '123456789'; online = $true; password = 'xxxx' }; health = [pscustomobject]@{ ok = $true; age_s = 30; last_error = $null };
            status = [pscustomobject]@{ tunnel_up = $true; since = '2026-12-03 10:00:00' }; last_seen = '2026-12-03 10:00:00'; last_ip = '203.0.113.7' },
            [pscustomobject]@{ name = 'off-pc'; user = 'user'; port = 22302; windows = 'Windows 11'; tunnel = $false; host_key = 'ssh-ed25519 AAAA'; direct = $null; rd = $null;
            health = [pscustomobject]@{ ok = $false; age_s = 7200; last_error = [pscustomobject]@{ code = 'PCR-E024'; message = 'remote port forwarding failed'; at = '2026-12-03T08:00:00' } };
            status = [pscustomobject]@{ tunnel_up = $false; since = '2026-12-03 08:05:00' }; last_seen = '2026-12-03 08:04:00'; last_ip = '203.0.113.9' },
            [pscustomobject]@{ name = 'fixed-pc'; user = 'user'; port = 22303; windows = 'Windows 11'; tunnel = $true; host_key = 'ssh-ed25519 AAAA';
            direct = [pscustomobject]@{ host = '203.0.113.50'; port = 2222; up = $true }; rd = [pscustomobject]@{ id = '987654321'; online = $true; password = 'yyyy' };
            health = [pscustomobject]@{ ok = $true; age_s = 60; last_error = $null }; status = [pscustomobject]@{ tunnel_up = $true; since = '2026-12-03 09:00:00' };
            last_seen = '2026-12-03 10:00:00'; last_ip = '203.0.113.50' })
        $script:ServerInfo = [pscustomobject]@{ rd_host = $RdHost; rd_port = $RdPort; rd_relay_port = $RdRelay; rd_key = $RdKey }
        [void](Check-Clock $null)
        return (-not $script:Offline)
    }
    try {
        $r = Invoke-Retry 'the computer list' { $x = Run-Native $script:Ssh (Ssh-Base $CtlUser 'list') $null 60; $null = Json-Reply $x; $x } 2 3 'HOST IDENTIFICATION|Permission denied'
        $j = Json-Reply $r
        if (-not $j.ok) { throw ('the server refused: ' + $j.message) }
        $script:Computers = @($j.computers)
        $script:ServerInfo = $j.server
        Save-ListCache $j
        Write-SshConfig
        [void](Check-Clock $j.server.server_time)
        return $true
    } catch {
        $m = $_.Exception.Message
        $script:ListError = Report-Error (Err-Match $m 'PCR-E103') $m 'the computer list'
        $c = Load-ListCache
        if ($c) { $script:Computers = @($c.computers); $script:ServerInfo = $c.server; $script:Offline = $true; Write-SshConfig }
        return $false
    }
}

# کامپیوتر روشن است؟ (تونل بالاست یا مسیرِ مستقیم جواب می‌دهد؛ از فهرستِ ذخیره‌شده (آفلاین) «نامعلوم» حساب می‌شود)
function Is-Online($c) { return (-not $script:Offline) -and (($c.tunnel -eq $true) -or ($c.direct -and $c.direct.up -eq $true)) }

# آیا خودِ «این رایانه» (رایانهٔ مالک) به نشانیِ مستقیمِ کامپیوترِ IP ثابت می‌رسد؟ سرور فقط می‌گوید «سرور به آن می‌رسد» (direct.up)؛ ولی فایروالِ آن کامپیوتر ممکن است فقط
# نشانیِ سرور را باز کرده باشد و رایانهٔ مالک را نه. پس یک اتصالِ TCP ِ کوتاه (۳ ثانیه) از همین رایانه می‌زنیم و نتیجه را ۹۰ ثانیه نگه می‌داریم.
# آزمون: PCR_MOCK_DIRECT_REACH=ok|fail در dryrun؛ PCR_INJECT=PCR-E117 «باز نیست» را تزریق می‌کند. بسته بود ⇒ یک بار پیامِ فارسیِ PCR-E117 (اطلاع، نه خطا).
function Direct-Reachable($c) {
    if (-not ($c.direct -and $c.direct.host -and $c.direct.port)) { return $false }
    $key = [string]$c.name
    $hit = $script:DirectProbe[$key]
    if ($hit -and (([DateTime]::UtcNow - $hit.at).TotalSeconds -lt 90)) { return [bool]$hit.ok }
    $mock = Mock-Value 'DIRECT_REACH' ''
    if ($mock) { $ok = ($mock -eq 'ok') }
    elseif ($DryRun) { $ok = $true }
    else { $ok = (Test-Tcp ([string]$c.direct.host) ([int]$c.direct.port) 3000) }
    if (Test-Inject 'PCR-E117') { $ok = $false }
    $script:DirectProbe[$key] = @{ ok = $ok; at = [DateTime]::UtcNow }
    if (-not $ok) { [void](Report-Error 'PCR-E117' ('the direct address does not answer from this computer: ' + $c.direct.host + ':' + $c.direct.port + ' (' + $c.name + ')') ('route to ' + $c.name)) }
    return $ok
}

# در حین کار معلوم شد مسیرِ مستقیم وصل نمی‌شود (مهلتِ ssh): تا ۹۰ ثانیهٔ بعد دوباره امتحانش نکن.
function Direct-Mark-Failed($c) {
    if (-not $script:DirectProbe[[string]$c.name] -or $script:DirectProbe[[string]$c.name].ok) {
        $script:DirectProbe[[string]$c.name] = @{ ok = $false; at = [DateTime]::UtcNow }
        [void](Report-Error 'PCR-E117' ('the direct address did not answer while connecting: ' + $c.direct.host + ':' + $c.direct.port) ('route to ' + $c.name))
    }
}

# فهرستِ نام‌های مستعارِ ssh برای رفتن به یک کامپیوتر، به ترتیبِ اولویت (هر کدام که وصل نشد نفرِ بعدی):
#   pcr-NAME-direct  مستقیم (فقط اگر سرور می‌گوید جواب می‌دهد «و» همین رایانه هم می‌رسد)
#   pcr-NAME         از راهِ تونل و پرش از سرور (اگر تونل بالاست، یا کامپیوتر IP ثابت ندارد)
#   pcr-NAME-via     پرش از سرور به نشانیِ مستقیم (وقتی تونل پایین است ولی سرور مستقیم می‌رسد)
# اگر فهرستِ زنده نبود (سرور در دسترس نیست)، مسیرِ مستقیم هم‌چنان امتحان می‌شود (به سرور نیازی ندارد).
function Alias-Chain($c) {
    $n = [string]$c.name
    $hasDirect = [bool]($c.direct -and $c.direct.host -and $c.direct.port)
    $directUp = ($hasDirect -and $c.direct.up -eq $true) -or ($hasDirect -and $script:Offline)
    $chain = @()
    if ($directUp -and (Direct-Reachable $c)) { $chain += ('pcr-' + $n + '-direct') }
    if ($c.tunnel -eq $true -or -not $directUp) { $chain += ('pcr-' + $n) }
    if ($directUp -and -not $script:Offline) { $chain += ('pcr-' + $n + '-via') }
    if ($chain.Count -eq 0) { $chain += ('pcr-' + $n) }
    return $chain
}

# نامِ مستعارِ ssh برای رفتن به کامپیوتر = اولین راهِ Alias-Chain (مستقیم اگر از این رایانه هم جواب می‌دهد، وگرنه پرش از راهِ سرور).
function Host-Alias($c) {
    return [string]@(Alias-Chain $c)[0]
}

# آیا متنِ خطای ssh یعنی «وصل نشد» (پیش از ورود: مهلت، رد‌شدن، نبودِ مسیر، پرش ممنوع)؟ فقط در این حالت راهِ بعدی امتحان می‌شود
# (خطای «Permission denied» یا خطای خودِ فرمان با راهِ دیگر درست نمی‌شود و فرمان هم دوباره اجرا نمی‌شود).
function Is-ConnectFailure($errText) {
    return ([string]$errText -match 'timed out|Connection refused|No route to host|Network is unreachable|Could not resolve|kex_exchange_identification|banner exchange|administratively prohibited|stdio forwarding failed|Connection reset')
}

# سنجشِ مسیرِ مستقیمِ همهٔ کامپیوترهای IP ثابتِ فهرست (برای نمایشِ درستِ «مسیرِ اتصال» در پنجره)؛ هر کدام حداکثر ۳ ثانیه.
function Probe-Directs {
    foreach ($c in @($script:Computers)) { if ($c.direct -and $c.direct.up -eq $true) { [void](Direct-Reachable $c) } }
}

# متنِ فارسیِ مسیرِ اتصال برای ستونِ فهرست (مستقیم / از راهِ سرور / —). از نتیجهٔ سنجشِ ذخیره‌شده استفاده می‌کند (خودش شبکه نمی‌زند).
function Route-Text($c) {
    if ($c.direct -and $c.direct.up -eq $true) {
        $p = $script:DirectProbe[[string]$c.name]
        if ($p -and $p.ok) { return 'مستقیم (IP ثابت)' }
        if ($p -and -not $p.ok) { return $(if ($c.tunnel -eq $true) { 'از راهِ سرور (مستقیم از اینجا بسته)' } else { 'از راهِ سرور ← نشانیِ مستقیم' }) }
        return 'مستقیم یا از راهِ سرور'
    }
    if ($c.tunnel -eq $true) { return 'از راهِ سرور (تونل)' }
    return '—'
}

# متنِ فارسیِ «سلامت» برای ستونِ فهرست: سالم / خطای PCR-Exxx / هنوز گزارشی نداده.
function Health-Text($c) {
    $h = $c.health
    if (-not $h) { return 'هنوز گزارشی نداده (نسخهٔ قدیمی؟)' }
    if ($h.ok -eq $false) { return ('مشکل دارد: ' + $(if ($h.last_error -and $h.last_error.code) { [string]$h.last_error.code } else { '?' })) }
    $age = [int]$h.age_s
    $ago = $(if ($age -lt 120) { 'همین الان' } elseif ($age -lt 7200) { [string][int]($age / 60) + ' دقیقه پیش' } else { [string][int]($age / 3600) + ' ساعت پیش' })
    return ('سالم (' + $ago + ')')
}

# جزئیاتِ «چرا آفلاین است»: از کی، آخرین بارِ دیده‌شدن، آخرین نشانی، آخرین خطای گزارش‌شده (برای پیامِ PCR-E108).
function Offline-Detail($c) {
    $t = @()
    if ($c.status -and $c.status.last_up) { $t += ('از ' + $c.status.since + ' (ساعتِ سرور) آفلاین است؛ آخرین بار ' + $c.status.last_up + ' آنلاین دیده شد') }
    elseif ($c.status -and $c.status.since) { $t += ('هیچ‌وقت آنلاین دیده نشده (نگهبانِ سرور از ' + $c.status.since + ' به آن نگاه می‌کند، و در این مدت تونلش هرگز بالا نبوده)') }
    else { $t += 'هیچ‌وقت آنلاین دیده نشده' }
    if ($c.last_seen) { $t += ('آخرین تماس با سرور ' + $c.last_seen) } else { $t += 'تا حالا با سرور تماسی نگرفته' }
    if ($c.last_ip) { $t += ('آخرین نشانی ' + $c.last_ip) }
    if ($c.health -and $c.health.last_error -and $c.health.last_error.code) { $t += ('آخرین خطای گزارش‌شدهٔ خودِ کامپیوتر: ' + $c.health.last_error.code + ' ' + $c.health.last_error.message) }
    return ($t -join ' · ')
}

# اگر کامپیوتر آفلاین است پیامِ فارسیِ PCR-E108 را (با «از کی» و «آخرین خطا») نشان می‌دهد و $true برمی‌گرداند؛ وگرنه $false.
function Refuse-If-Offline($c) {
    if (Is-Online $c) { return $false }
    if ($script:Offline) { return $false }                      # فهرستِ قدیمی: وضعِ زنده را نمی‌دانیم؛ بگذار ssh خودش نتیجه بدهد
    $o = Report-Error 'PCR-E108' (Offline-Detail $c) ('computer ' + $c.name)
    if (Can-Ask) { [void](Show-FaDialog $o $false) }
    return $true
}

# ---------------------------------------------------------------- کارهای دکمه‌ها ---------------------------------------------------------
# یک ترمینال باز می‌کند و ssh را در آن اجرا می‌کند: Windows Terminal اگر هست، وگرنه پنجرهٔ معمولی.
function Open-Terminal($title, $argLine) {
    # (در dryrun فقط می‌گوید چه باز می‌شد)
    $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
    if ($DryRun -or $NoGui) { Dry ('open a terminal: ssh ' + $argLine); return }
    if ($wt) { Start-Process -FilePath $wt.Source -ArgumentList ('new-tab --title "{0}" "{1}" {2}' -f $title, $script:Ssh, $argLine) }
    else { Start-Process -FilePath $script:Ssh -ArgumentList $argLine }
}

# دکمهٔ «خط فرمان (SSH)»: ترمینالِ تعاملیِ PowerShell روی کامپیوتر (از راهِ سرور، یا مستقیم).
function Act-Ssh($c) {
    if (Refuse-If-Offline $c) { return }
    Open-Terminal ('PC: ' + $c.name) ('-F "{0}" -t {1}' -f (Fs $CfgPath), (Host-Alias $c))
}

# دکمهٔ «فرمانِ تکی»: یک فرمانِ PowerShell را روی کامپیوتر اجرا می‌کند و {Code, Out, Err} برمی‌گرداند (در dryrun فقط چاپ).
# مسیرها به ترتیبِ Alias-Chain امتحان می‌شوند؛ فقط وقتی «وصل نشد» (Is-ConnectFailure) نفرِ بعدی امتحان می‌شود؛ پس فرمان هیچ‌وقت دوبار اجرا نمی‌شود.
# «Permission denied» از خودِ کامپیوتر (سرور کلید را پذیرفته) ⇒ PCR-E110: کلیدِ این رایانه هنوز روی آن کامپیوتر مجاز نشده.
function Act-Command($c, $text) {
    $aliases = @(Alias-Chain $c)
    if ($DryRun) {
        Dry ('routes to ' + $c.name + ' (tried in this order): ' + ($aliases -join ' -> '))
        Dry ('ssh ' + ('-F "{0}" {1} {2}' -f (Fs $CfgPath), $aliases[0], $text))
        if (Test-Inject 'PCR-E110') { [void](Report-Error 'PCR-E110' ($c.name + ': Permission denied (publickey).') ('command on ' + $c.name)) }
        return @{ Code = 0; Out = '(dry-run)'; Err = '' }
    }
    if (Refuse-If-Offline $c) { return @{ Code = 255; Out = ''; Err = 'offline' } }
    $r = $null
    foreach ($al in $aliases) {
        $r = Run-Native $script:Ssh ('-F "{0}" {1} {2}' -f (Fs $CfgPath), $al, $text) $null 120
        if ($r.Code -eq 0 -or -not (Is-ConnectFailure $r.Err)) { break }
        if ($al -like '*-direct') { Direct-Mark-Failed $c }
        if ($al -ne $aliases[$aliases.Count - 1]) { Say ('[route] ' + $al + ' did not connect; trying the next route') }
    }
    if ($r.Code -ne 0 -and ($r.Err -match 'Permission denied')) { [void](Report-Error 'PCR-E110' ($c.name + ': ' + $r.Err.Trim()) ('command on ' + $c.name)) }
    elseif ($r.Code -ne 0 -and ($r.Err -match 'Connection (closed|refused|timed out)')) { [void](Report-Error 'PCR-E103' $r.Err.Trim() ('command on ' + $c.name)) }
    return $r
}

# از متنِ «ssh -V» می‌فهمد scp ِ این رایانه «قدیمی» (OpenSSH کمتر از ۹٫۰) است یا نه. OpenSSH ≥ 9.0 به‌طورِ پیش‌فرض با SFTP کار می‌کند و مسیرِ راه‌دور را بی‌نقل‌قول
# می‌خواهد؛ قدیمی‌تر (مثلِ 8.1 روی بعضی ویندوزهای ۱۰) مسیر را به پوستهٔ کامپیوترِ راه‌دور (PowerShell) می‌دهد و مسیرِ دارای فاصله باید در تک‌نقل‌قول باشد. ناشناخته ⇒ $false.
function Scp-LegacyFromText($text) {
    if ([string]$text -match 'OpenSSH_(?:for_Windows_)?(\d+)\.(\d+)') { return ([int]$Matches[1] -lt 9) }
    return $false
}

# آیا scp ِ این رایانه قدیمی است؟ (یک بار سنجیده و نگه داشته می‌شود؛ در dryrun همیشه $false.)
function Scp-Legacy {
    if ($DryRun) { return ((Mock-Value 'SCP_LEGACY' '') -eq '1') }          # (آزمون: PCR_MOCK_SCP_LEGACY=1 یعنی انگار scp ِ قدیمی است)
    if ($null -eq $script:ScpLegacy) {
        $script:ScpLegacy = $false
        try { $r = Run-Native $script:Ssh '-V' $null 10; $script:ScpLegacy = (Scp-LegacyFromText ($r.Err + ' ' + $r.Out)) } catch { }
        if ($script:ScpLegacy) { Log 'INFO' 'old OpenSSH (< 9.0): remote paths are single-quoted for the remote shell' }
    }
    return $script:ScpLegacy
}

# «نام‌مستعار:مسیر» را یک آرگومانِ نقل‌قول‌دار می‌کند تا مسیرِ دارای فاصله (در سمتِ کامپیوترِ راه‌دور) دو تکه نشود (scp ِ قدیمی: مسیر در تک‌نقل‌قول).
function Scp-Remote($alias, $path) {
    $p = [string]$path
    if (Scp-Legacy) { $p = "'" + $p.Replace("'", "''") + "'" }
    return ('"{0}:{1}"' -f $alias, $p)
}

# آرگومان‌های scp برای یک نامِ مستعار: جهتِ ارسال ($toPc) یا گرفتن؛ مسیرِ محلی و راه‌دور هر دو نقل‌قول‌دار (فاصله مشکل نمی‌سازد).
function Scp-Args($alias, $toPc, $local, $remote) {
    $src = $(if ($toPc) { ('"{0}"' -f $local) } else { (Scp-Remote $alias $remote) })
    $dst = $(if ($toPc) { (Scp-Remote $alias $remote) } else { ('"{0}"' -f $local) })
    return ('-F "{0}" {1} {2}' -f (Fs $CfgPath), $src, $dst)
}

# دکمهٔ «انتقالِ فایل»: scp در یک پنجرهٔ PowerShell (جهتِ ارسال یا گرفتن)؛ همهٔ مسیرها نقل‌قول‌دار تا فاصله مشکل نسازد. خطا ⇒ PCR-E111 (در dryrun با تزریق).
function Act-Copy($c, $toPc, $local, $remote) {
    $a = Scp-Args (Host-Alias $c) $toPc $local $remote
    if ($NoGui -and -not $DryRun) { Dry ('scp ' + $a); return }
    if ($DryRun) { Dry ('scp ' + $a); if (Test-Inject 'PCR-E111') { [void](Report-Error 'PCR-E111' 'scp: C:/x: No such file or directory' ('file transfer ' + $c.name)) }; return }
    if (Refuse-If-Offline $c) { return }
    Start-Process -FilePath 'powershell.exe' -ArgumentList ('-NoProfile -NoExit -Command "& ''{0}'' {1}; if ($?) {{ Write-Host ''OK: done'' }} else {{ Write-Host ''FAILED (see the Persian guide: PCR-E111)'' }}"' -f $script:Scp, $a)
}

# دکمهٔ RDP (ویندوزِ Pro): تونلِ ssh -L ِ ۳۳۹۰←۳۳۸۹ را از راهِ سرور باز می‌کند و mstsc را می‌زند.
function Act-Rdp($c) {
    $a = ('-F "{0}" -N -L 127.0.0.1:3390:127.0.0.1:3389 {1}' -f (Fs $CfgPath), (Host-Alias $c))
    if ($DryRun -or $NoGui) { Dry ('ssh ' + $a + '   then: mstsc /v:127.0.0.1:3390'); return }
    if (Refuse-If-Offline $c) { return }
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

# مسیرِ RustDesk ِ نصب‌شده یا نسخهٔ قابل‌حملِ خودمان؛ هیچ‌کدام نبود ⇒ $null.
function Find-RustDesk {
    $inst = Join-Path $env:ProgramFiles 'RustDesk\rustdesk.exe'
    if (Test-Path -LiteralPath $inst) { return $inst }
    if (Test-Path -LiteralPath $RdLocal) { return $RdLocal }
    return $null
}

# RustDesk روی این رایانه نیست: نسخهٔ قابل‌حملِ سنجاق‌شده را از سرور (کانالِ SSH، SHA-256 ِ سنجیده؛ تا ۳ بار با backoff) در پوشهٔ خودمان می‌گیرد. مسیرش را برمی‌گرداند.
function Get-RdClient {
    # (فایلِ ناقص با .part گرفته و فقط پس از سنجشِ SHA-256 جابه‌جا می‌شود)
    Inject-Throw 'PCR-E109' 'the RustDesk client did not arrive: SHA-256 does not match'
    $dir = Split-Path $RdLocal
    if ($DryRun) { Dry ('fetch the RustDesk client from the server (ssh ' + $CtlUser + '@' + $HostName + ' rustdesk-exe) into ' + $RdLocal + ' and check SHA-256 ' + $RdSha.Substring(0, 12) + '...'); return $RdLocal }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $tmp = $RdLocal + '.part'
    Invoke-Retry 'fetch the RustDesk client' {
        $null = Start-Process -FilePath $script:Ssh -ArgumentList (Ssh-Base $CtlUser 'rustdesk-exe') -NoNewWindow -Wait -RedirectStandardOutput $tmp -RedirectStandardError ($tmp + '.err')
        Remove-Item -LiteralPath ($tmp + '.err') -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $tmp) -or (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ne $RdSha.ToUpper()) {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
            throw 'the RustDesk client did not arrive: SHA-256 does not match'
        }
    } 3 3 | Out-Null
    Move-Item -LiteralPath $tmp -Destination $RdLocal -Force
    return $RdLocal
}

# قالبِ کاملِ پروندهٔ همتا (peers/NAME.toml) در RustDesk ۱٫۵٫۳ (همان مقدارهای پیش‌فرضی که خودِ کلاینت می‌نویسد؛ بدونِ هیچ داده‌ٔ شخصی).
$script:RdPeerTemplate = @'
password = []
size = [0, 0, 0, 0]
size_ft = [0, 0, 0, 0]
size_pf = [0, 0, 0, 0]
view_style = 'original'
scroll_style = 'scrollauto'
edge_scroll_edge_thickness = 100
image_quality = 'balanced'
custom_image_quality = [50]
show_remote_cursor = false
lock_after_session_end = false
terminal-persistent = false
privacy_mode = false
allow_swap_key = false
port_forwards = []
direct_failures = 0
disable_audio = false
disable_clipboard = false
enable-file-copy-paste = true
show_quality_monitor = false
follow_remote_cursor = false
follow_remote_window = false
view_only = false
show_my_cursor = false
sync-init-clipboard = false
trackpad-speed = 100

'@

# شناسهٔ همتا برای RustDesk: «ID@host» (یا «ID@host:port» اگر پورتِ سرور غیرِ استاندارد است) تا بدونِ دست‌زدن به تنظیماتِ سراسریِ RustDesk به سرورِ ما وصل شود.
function Rd-PeerId($id, $v) {
    return $(if ([int]$v.port -eq 21116) { ('{0}@{1}' -f $id, $v.host) } else { ('{0}@{1}:{2}' -f $id, $v.host, $v.port) })
}

# نامِ پروندهٔ همتا در RustDesk (peers\NAME.toml): نویسه‌های ممنوع (: / \ | ? * < >) ⇒ «base64_» + Base64 ِ شناسه (همان قاعدهٔ خودِ RustDesk).
function Rd-PeerFileName($peerId) {
    if ($peerId -match '[<>:/\\|\?\*]') { return ('base64_' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($peerId)) + '.toml') }
    return ($peerId + '.toml')
}

# «other-server-key» را در پروندهٔ همتا می‌گذارد (فقط همین یک پرونده؛ RustDesk2.toml و تنظیماتِ مالک دست‌نخورده می‌ماند). اگر پرونده هست و بخشِ
# [options] دارد، فقط همان یک خط اضافه/عوض می‌شود. برمی‌گرداند مسیرِ پرونده.
function Ensure-RdPeerFile($peerId, $key) {
    $dir = Join-Path (Rd-UserCfgDir) 'peers'
    $file = Join-Path $dir (Rd-PeerFileName $peerId)
    $line = ("other-server-key = '{0}'" -f $key)
    if ($DryRun) { Dry ('create/update ONLY the peer file ' + $file + ' with: ' + $line.Substring(0, 30) + '...  (RustDesk2.toml and your own settings are not touched)'); return $file }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    if (Test-Path -LiteralPath $file) {
        $txt = [IO.File]::ReadAllText($file)
        if ($txt -match [regex]::Escape($line)) { return $file }
        $lines = @($txt -split "`r?`n")
        $out = New-Object System.Collections.Generic.List[string]; $inOpt = $false; $done = $false
        foreach ($l in $lines) {
            if ($l -match '^\s*other-server-key\s*=') { continue }
            $out.Add($l)
            if ($l.Trim() -eq '[options]') { $out.Add($line); $done = $true }
        }
        if (-not $done) { $out.Add('[options]'); $out.Add($line) }
        [IO.File]::WriteAllText($file, (($out -join "`n").TrimEnd() + "`n"), $Utf8)
    } else {
        # پروندهٔ همتا باید «کامل» باشد (همان قالبی که خودِ RustDesk ۱٫۵٫۳ می‌نویسد)؛ پروندهٔ فقط-[options] را RustDesk نمی‌خواند و کلید را نادیده می‌گیرد
        [IO.File]::WriteAllText($file, ($script:RdPeerTemplate.Replace("`r`n", "`n") + "[options]`n" + $line + "`n"), $Utf8)
    }
    return $file
}

# پوشهٔ تنظیماتِ RustDesk ِ خودِ مالک (%APPDATA%\RustDesk\config)؛ برای آزمون با PCR_RD_CFG_DIR عوض می‌شود تا به تنظیماتِ واقعیِ مالک دست نخورد.
function Rd-UserCfgDir {
    if ($env:PCR_RD_CFG_DIR) { return $env:PCR_RD_CFG_DIR }
    return (Join-Path $env:APPDATA 'RustDesk\config')
}

# آیا RustDesk ِ خودِ مالک همین حالا به سرورِ ما (نشانی + کلید) اشاره می‌کند؟ ($v = خروجیِ Rd-Server-Values) فقط می‌خواند؛ هیچ‌چیز را عوض نمی‌کند.
# اگر بله، «--connect ID» ساده کافی است (بدونِ پروندهٔ همتا).
function Rd-OwnPointsToUs($v) {
    $f = Join-Path (Rd-UserCfgDir) 'RustDesk2.toml'
    if (-not (Test-Path -LiteralPath $f)) { return $false }
    try { $t = [IO.File]::ReadAllText($f) } catch { return $false }
    $hostOk = ($t -match ("(?m)^\s*custom-rendezvous-server\s*=\s*'" + [regex]::Escape([string]$v.host) + "(:" + [int]$v.port + ")?'"))
    $keyOk = ($t -match ("(?m)^\s*key\s*=\s*'" + [regex]::Escape([string]$v.key) + "'"))
    return ($hostOk -and $keyOk)
}

# «درستش کن» ِ PCR-E114 (فقط وقتی مالک خودش بخواهد): فقط چهار گزینهٔ سرورِ ما (نشانی، relay، کلید، api) را در [options] ِ RustDesk2.toml ِ خودِ مالک می‌گذارد؛
# بقیهٔ تنظیماتش دست‌نخورده می‌ماند و نسخهٔ قبلی یک بار به RustDesk2.toml.before-pc-remote پشتیبان می‌شود. RustDesk باز باشد ⇒ PCR-E115 (آخرِ کار آن را روی دیسک
# بازنویسی می‌کرد). برمی‌گرداند $true. در dryrun فقط چاپ.
function Apply-OurRdConfig {
    Inject-Throw 'PCR-E115' 'RustDesk is running: close it first'
    $v = Rd-Server-Values
    $dir = Rd-UserCfgDir
    $file = Join-Path $dir 'RustDesk2.toml'
    $opt = [ordered]@{ 'custom-rendezvous-server' = ('{0}:{1}' -f $v.host, $v.port); 'relay-server' = ('{0}:{1}' -f $v.host, $v.relay); 'key' = [string]$v.key; 'api-server' = 'https://admin.rustdesk.com' }
    if ($DryRun) { Dry ('merge ONLY these 4 options into [options] of ' + $file + ' (back it up once as RustDesk2.toml.before-pc-remote): ' + ($opt.Keys -join ', ') + '; RustDesk must be closed'); return $true }
    if (Get-Process -Name rustdesk -ErrorAction SilentlyContinue) { throw 'RustDesk is running: close it first' }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $lines = @()
    if (Test-Path -LiteralPath $file) {
        if (-not (Test-Path -LiteralPath ($file + '.before-pc-remote'))) { Copy-Item -LiteralPath $file -Destination ($file + '.before-pc-remote') -Force }
        $lines = @(([IO.File]::ReadAllText($file)) -split "`r?`n")
    }
    $out = New-Object System.Collections.Generic.List[string]; $done = $false
    foreach ($l in $lines) {
        $skip = $false
        foreach ($k in $opt.Keys) { if ($l -match ('^\s*' + [regex]::Escape($k) + '\s*=')) { $skip = $true } }
        if ($skip) { continue }
        $out.Add($l)
        if ($l.Trim() -eq '[options]') { foreach ($k in $opt.Keys) { $out.Add(("{0} = '{1}'" -f $k, $opt[$k])) }; $done = $true }
    }
    if (-not $done) { if ($out.Count -gt 0 -and $out[$out.Count - 1].Trim()) { $out.Add('') }; $out.Add('[options]'); foreach ($k in $opt.Keys) { $out.Add(("{0} = '{1}'" -f $k, $opt[$k])) } }
    [IO.File]::WriteAllText($file, (($out -join "`n").TrimEnd() + "`n"), $Utf8)
    Log 'INFO' ('RustDesk of the owner now points at our server (' + $file + ')')
    Say ('RustDesk ِ این رایانه روی سرورِ ما تنظیم شد: ' + $file + '  (نسخهٔ قبلی: RustDesk2.toml.before-pc-remote). RustDesk را باز کنید؛ حالا «Key mismatch» نمی‌دهد.')
    return $true
}

# دکمهٔ «تصویر (گرافیکی)»: RustDesk را با «شناسه@سرورِ ما» و رمزِ آن کامپیوتر راه می‌اندازد. تنظیماتِ RustDesk ِ خودِ مالک (RustDesk2.toml) هرگز بازنویسی
# نمی‌شود و RustDesk ِ بازِ او بسته نمی‌شود؛ فقط یک پروندهٔ همتای (peers) برای همین اتصال ساخته می‌شود (کلیدِ سرور). اگر RustDesk ِ مالک از قبل به سرورِ ما
# اشاره کند، «--connect ID» ساده می‌رود. متنِ راهنمای «Key mismatch» (PCR-E114) در $script:ScreenHint می‌ماند و روی کنسول هم چاپ می‌شود.
function Act-Screen($c) {
    if (-not $c.rd -or -not $c.rd.id) { throw ('RustDesk is not set up on this computer: ' + $c.name) }          # ⇒ PCR-E116 ِ فارسی (راه: pc NAME upgrade)
    if (-not $DryRun -and (Refuse-If-Offline $c)) { return }
    $v = Rd-Server-Values
    $exe = Find-RustDesk
    if (-not $exe) { $exe = Get-RdClient }
    $ours = Rd-OwnPointsToUs $v
    $peer = $(if ($ours) { [string]$c.rd.id } else { Rd-PeerId ([string]$c.rd.id) $v })
    if (-not $ours) { [void](Ensure-RdPeerFile $peer $v.key) }
    $e = Err-Entry 'PCR-E114'
    $script:ScreenHint = $(if ($ours) { '' } else { ($e.code + '  ' + $e.title + ' — ' + $e.todo) })
    if ($DryRun -or $NoGui) {
        Dry ('start ' + $exe + ' --connect ' + $peer + ' --password ***')
        if ($script:ScreenHint) { Say ('[hint] ' + $script:ScreenHint) }
        return
    }
    Start-Process -FilePath $exe -ArgumentList ('--connect "{0}" --password "{1}"' -f $peer, $c.rd.password)
    if ($script:ScreenHint) { Say ('[hint] ' + $script:ScreenHint) }
}

# ---------------------------------------------------------------- عیب‌یابی ---------------------------------------------------------------
# از سرور می‌پرسد چه مشکلی دارد این کامپیوتر (دستورِ doctor ِ pcctl) و جوابِ JSON را برمی‌گرداند؛ $fix = تعمیرهای امنِ از راهِ دور هم اجرا شود. شکست ⇒ $null.
function Doctor-Remote($name, $fix) {
    if ($DryRun) {
        Dry ('ssh ' + $CtlUser + '@' + $HostName + ' "doctor ' + $name + $(if ($fix) { ' --fix' } else { '' }) + '"')
        return [pscustomobject]@{ ok = $true; name = $name; findings = @([pscustomobject]@{ code = 'PCR-E201'; severity = 'error'; title = 'کامپیوتر آفلاین است'; what = '(dry-run)'; cause = ''; todo = ''; detail = ''; remote_fix = $null }); fixes = @() }
    }
    try {
        $r = Run-Native $script:Ssh (Ssh-Base $CtlUser ('"doctor ' + $name + $(if ($fix) { ' --fix' } else { '' }) + '"')) $null 150
        $j = Json-Reply $r
        if (-not $j.ok) { throw ('the server refused: ' + $j.message) }
        return $j
    } catch {
        $m = $_.Exception.Message
        [void](Report-Error (Err-Match $m 'PCR-E103') $m ('diagnose ' + $name))
        return $null
    }
}

# بررسی‌های «محلیِ» خودِ کنترلر (وقتی سرور نمی‌رسد یا برای تکمیلِ تشخیص): ssh، کلید، DNS، اینترنت، رسیدن به سرور، پروکسی/VPN. یافته‌ها را با Report-Error ثبت می‌کند
# و فهرستِ خطاهای این بررسی را برمی‌گرداند.
function Diagnose-Local {
    $before = $script:Errors.Count
    if (-not (Find-Tool 'ssh.exe')) { [void](Report-Error 'PCR-E101' 'ssh.exe was not found' 'local check') }
    if (-not (Test-Path -LiteralPath $KeyPath)) { [void](Report-Error 'PCR-E102' 'the key of this computer does not exist yet' 'local check') }
    $mock = (Mock-Value 'NET' '') -eq 'ok'
    if (-not $mock) {
        $inet = (Test-Tcp '1.1.1.1' 443 3000) -or (Test-Tcp '8.8.8.8' 53 3000)
        $srv = Test-Tcp $HostName $SshPort 6000
        if (-not $srv) { [void](Report-Error 'PCR-E103' $(if ($inet) { 'the internet works but ' + $HostName + ':' + $SshPort + ' does not answer' } else { 'no internet at all' }) 'local check') }
    }
    $proxy = ''
    try { $ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop; if ($ie.ProxyEnable -eq 1) { $proxy = [string]$ie.ProxyServer } } catch { }
    if ($proxy) { Say ('    note: a system proxy is set (' + $proxy + '); ssh.exe does not use it, but a VPN/proxy can block the server') }
    return @($script:Errors | Select-Object -Skip $before)
}

# فرمِ «نتیجهٔ عیب‌یابی» برای یک کامپیوتر: یافته‌های فارسیِ سرور (کد، چه شد، علت، چه کنید، جزئیات) + دکمهٔ «تعمیر از راهِ دور». در dryrun/silent فقط چاپ.
# برمی‌گرداند $true اگر کاربر «تعمیر» را زد.
function Show-Diagnosis($c, $j) {
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('کامپیوتر: ' + $c.name + '   ·   ' + $(if (Is-Online $c) { 'روشن' } else { 'آفلاین' }) + '   ·   سلامتِ گزارش‌شده: ' + (Health-Text $c))
    if (-not $j) { foreach ($e in (Diagnose-Local)) { foreach ($x in (Fa-Lines $e)) { $lines.Add($x) }; $lines.Add('') } }
    elseif (@($j.findings).Count -eq 0) { $lines.Add('✔ هیچ مشکلی دیده نشد.') }
    else {
        foreach ($f in @($j.findings)) {
            $lines.Add(''); $lines.Add([string]$f.code + '  ' + $f.title + '   [' + $f.severity + ']')
            if ($f.what) { $lines.Add('چه شد: ' + $f.what) }
            if ($f.cause) { $lines.Add('علتِ احتمالی: ' + $f.cause) }
            if ($f.todo) { $lines.Add('چه کنید: ' + $f.todo) }
            if ($f.detail) { $lines.Add('جزئیاتِ همین مورد: ' + $f.detail) }
            if ($f.remote_fix) { $lines.Add('«تعمیر از راهِ دور» این را درست می‌کند: ' + $f.remote_fix) }
        }
    }
    if ($j -and @($j.fixes).Count -gt 0) { $lines.Add(''); $lines.Add('نتیجهٔ تعمیرهای انجام‌شده:'); foreach ($x in @($j.fixes)) { $lines.Add('  ' + $(if ($x.ok) { '✔ ' } else { '✘ ' }) + $x.id + ' — ' + $x.text) } }
    if ($DryRun -or $Silent -or -not (Can-Ask)) { foreach ($l in $lines) { Say ('[diagnosis] ' + $l) }; if (-not $env:PCR_SHOT_DIR) { return $false } }
    $canFix = ($j -and (@($j.findings | Where-Object { $_.remote_fix }).Count -gt 0))
    $f = New-Dark ('عیب‌یابی - ' + $c.name) 760 580
    $t = Add-Lbl $f ('عیب‌یابیِ «' + $c.name + '»') 18 14 720
    $t.Font = New-Object Drawing.Font('Tahoma', 13, [Drawing.FontStyle]::Bold); $t.Size = New-Object Drawing.Size(720, 34)
    $b = Add-Box $f ($lines -join "`r`n") 18 54 724 $true 420; $b.ReadOnly = $true
    $script:DoFix = $false
    $x = 18
    if ($canFix) { $bf = Add-Btn $f 'تعمیر از راهِ دور' $x 492 200 { $script:DoFix = $true; $f.Close() }; $bf.BackColor = [Drawing.Color]::FromArgb(25, 78, 49); $x += 210 }
    Add-Btn $f 'بستن' 582 492 160 { $f.Close() } | Out-Null
    $null = Show-Or-Shoot $f ('diagnosis-' + $c.name)
    return $script:DoFix
}

# دکمهٔ «عیب‌یابی»: تشخیصِ فارسیِ سرور برای کامپیوترِ انتخاب‌شده (و در صورتِ نیاز «تعمیر از راهِ دور» و تشخیصِ دوباره).
function Act-Diagnose($c) {
    $j = Doctor-Remote $c.name $false
    $fix = Show-Diagnosis $c $j
    if ($fix) {
        $j2 = Doctor-Remote $c.name $true
        [void](Show-Diagnosis $c $j2)
    }
}

# ---------------------------------------------------------------- فرم‌های کوچک ----------------------------------------------------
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
    $out.ReadOnly = $true; $out.RightToLeft = 'No'; $out.Font = New-Object Drawing.Font('Consolas', 10)
    Add-Btn $f 'اجرا' 18 74 200 {
        $out.Text = 'در حال اجرا ...'; $f.Refresh()
        $r = Act-Command $c ('"' + $tCmd.Text.Replace('"', '\"') + '"')
        $out.Text = ($r.Out + $(if ($r.Err) { "`r`n--- stderr ---`r`n" + $r.Err } else { '' }) + "`r`n[exit " + $r.Code + ']').Replace("`n", "`r`n").Replace("`r`r`n", "`r`n")
    } | Out-Null
    Add-Btn $f 'بستن' 482 74 200 { $f.Close() } | Out-Null
    [void]$f.ShowDialog($owner)
}

# ---------------------------------------------------------------- پنجرهٔ اصلی --------------------------------------------------
# عکسِ یک فرم را در PNG می‌گذارد «بی‌آنکه هیچ پنجره‌ای دیده شود» (حالتِ `shot`؛ قانونِ مالک: روی صفحهٔ او پنجرهٔ آزمون نه). فرم هرگز Show نمی‌شود: فقط دستگیرهٔ ویندوزِ
# خودِ فرم و (با CreateControl ِ درونیِ WinForms که Visible را نادیده می‌گیرد) دستگیرهٔ همهٔ کنترل‌هایش ساخته و با DrawToBitmap (پیامِ WM_PRINT) در حافظه کشیده می‌شود؛
# برای اطمینان فرم بیرون از صفحه (-۳۲۰۰۰)، شفاف (Opacity 0)، بی‌نشانه در نوار وظیفه و بدونِ TopMost هم هست. ورودی: فرم و مسیرِ PNG؛ خروجی: ندارد (فایل را می‌نویسد
# و پوشهٔ مقصد را اگر نبود می‌سازد). اگر CreateControl در نسخهٔ .NET نبود فقط دستگیرهٔ خودِ فرم ساخته می‌شود (عکس بی‌کنترل؛ باز هم پنجره‌ای نشان داده نمی‌شود).
function Render-FormShot($f, $path) {
    $f.StartPosition = 'Manual'; $f.Location = New-Object Drawing.Point(-32000, -32000); $f.ShowInTaskbar = $false; $f.TopMost = $false; $f.Opacity = 0
    $null = $f.Handle
    $cc = [Windows.Forms.Control].GetMethod('CreateControl', [Reflection.BindingFlags]'NonPublic,Instance', $null, [Type[]]@([bool]), $null)
    if ($cc) { [void]$cc.Invoke($f, @($true)) }
    $f.PerformLayout()
    $dir = Split-Path -Parent $path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $bmp = New-Object Drawing.Bitmap($f.Width, $f.Height)
    try {
        $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $f.Width, $f.Height)))
        $bmp.Save($path, [Drawing.Imaging.ImageFormat]::Png)
    } finally { $bmp.Dispose() }
}

# پنجرهٔ اصلی: فهرستِ کامپیوترها (وضعیت، از کی، سلامت، آخرین خطا) و دکمه‌های تصویر / خط فرمان / انتقال فایل / فرمانِ تکی / RDP / عیب‌یابی / تازه‌سازی.
# با $shotPath فقط عکسِ پنجره را در PNG می‌گذارد — بی‌آنکه پنجره‌ای دیده شود (Render-FormShot؛ v2.2.1: پیش‌تر Show ِ دیدنی بود).
# v2.2.2: در حالتِ shot ($ShotMode) بدونِ مسیرِ فایل «خطا» است (کدِ خروج ۲، فقط متنِ کنسول)، نه پنجرهٔ اصلی با ShowDialog؛ پس در حالتِ shot هیچ مسیری به Show/ShowDialog نمی‌رسد.
# ورودی: مسیرِ PNG یا $null (پنجرهٔ تعاملی، فقط وقتی shot نیست). خروجی: کدِ خروج. اثرِ جانبی: نوشتنِ PNG؛ در حالتِ تعاملی یک پنجره.
function Show-Main($shotPath) {
    if ($ShotMode -and -not $shotPath) { Say 'shot: نامِ فایلِ PNG داده نشده؛ هیچ پنجره‌ای باز نمی‌شود. مثال:  PC-Remote-Controller.bat shot C:\temp\main.png'; return 2 }
    Ensure-WinForms
    $fg = [Drawing.Color]::FromArgb(230, 232, 238)
    $muted = [Drawing.Color]::FromArgb(154, 160, 166)
    $f = New-Object Windows.Forms.Form
    $f.Text = 'PC Remote Controller'
    $f.ClientSize = New-Object Drawing.Size(1040, 610); $f.StartPosition = 'CenterScreen'
    $f.RightToLeft = 'Yes'; $f.RightToLeftLayout = $true
    $f.BackColor = [Drawing.Color]::FromArgb(17, 19, 24); $f.ForeColor = $fg; $f.Font = New-Object Drawing.Font('Tahoma', 10)
    $f.FormBorderStyle = 'FixedSingle'; $f.MaximizeBox = $false

    $title = New-Object Windows.Forms.Label
    $title.Text = 'کنترلِ کامپیوترها'; $title.Font = New-Object Drawing.Font('Tahoma', 15, [Drawing.FontStyle]::Bold); $title.Location = New-Object Drawing.Point(18, 12); $title.Size = New-Object Drawing.Size(600, 34)
    $f.Controls.Add($title)
    $sub = New-Object Windows.Forms.Label
    $sub.ForeColor = $muted; $sub.Location = New-Object Drawing.Point(18, 48); $sub.Size = New-Object Drawing.Size(1000, 24)
    $f.Controls.Add($sub)

    $lv = New-Object Windows.Forms.ListView
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.MultiSelect = $false; $lv.HideSelection = $false; $lv.GridLines = $false
    $lv.BackColor = [Drawing.Color]::FromArgb(23, 26, 33); $lv.ForeColor = $fg; $lv.BorderStyle = 'FixedSingle'
    $lv.Location = New-Object Drawing.Point(18, 82); $lv.Size = New-Object Drawing.Size(1004, 330)
    $lv.RightToLeft = 'Yes'; $lv.RightToLeftLayout = $true; $lv.Font = New-Object Drawing.Font('Tahoma', 10.5)
    foreach ($col in @(@('نام', 120), @('وضعیت', 160), @('تصویر (RustDesk)', 150), @('مسیرِ اتصال', 140), @('سلامت', 190), @('کاربر', 90), @('ویندوز', 140))) { [void]$lv.Columns.Add($col[0], $col[1]) }
    $f.Controls.Add($lv)

    $msg = New-Object Windows.Forms.Label
    $msg.Location = New-Object Drawing.Point(18, 418); $msg.Size = New-Object Drawing.Size(1004, 52); $msg.ForeColor = $muted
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
            $sinceT = $(if ($c.status -and $c.status.since) { [string]$c.status.since } else { '' })
            $state = $(if ($script:Offline) { 'نامعلوم (آخرین وضع)' } elseif ($on) { 'روشن' } elseif ($sinceT.Length -ge 16) { 'خاموش از ' + $sinceT.Substring(5, 11) } else { 'خاموش' })
            $it = New-Object Windows.Forms.ListViewItem([string]$c.name)
            [void]$it.SubItems.Add($state)
            [void]$it.SubItems.Add($rdText)
            [void]$it.SubItems.Add((Route-Text $c))
            [void]$it.SubItems.Add((Health-Text $c))
            [void]$it.SubItems.Add([string]$c.user)
            [void]$it.SubItems.Add([string]$c.windows)
            $it.ForeColor = $(if ($script:Offline) { [Drawing.Color]::FromArgb(240, 190, 90) } elseif ($on) { [Drawing.Color]::FromArgb(86, 217, 138) } else { [Drawing.Color]::FromArgb(154, 160, 166) })
            $it.Tag = $c
            [void]$lv.Items.Add($it)
        }
        if ($lv.Items.Count -gt 0) { $lv.Items[0].Selected = $true }
        $on = @($script:Computers | Where-Object { Is-Online $_ }).Count
        $sub.Text = ('سرور: ' + $HostName + '  ·  ' + @($script:Computers).Count + ' کامپیوتر، ' + $on + ' روشن  ·  ' + (Get-Date).ToString('HH:mm:ss') + $(if ($script:Offline) { '  ·  ⚠ سرور در دسترس نیست؛ فهرستِ آخرین بار' } else { '' }))
    }
    if ($shotPath) { $script:RdTried = $true }          # v2.2.2: برای فقط یک عکس، کلاینتِ RustDesk دانلود نمی‌شود (مثلِ First-Run-Client که shot را کنار می‌گذارد)
    $refresh = {
        $msg.Text = 'در حال گرفتنِ فهرست از سرور ...'; $f.Refresh()
        $script:Errors.Clear()
        $okList = $false
        try { $okList = Load-List } catch { $okList = $false; $script:ListError = Report-Error (Err-Match $_.Exception.Message 'PCR-E103') $_.Exception.Message 'the computer list' }
        if ($okList) { $msg.Text = ''; $msg.ForeColor = $muted }
        # اجرای اول: کلاینتِ RustDesk (فقط اگر روی این رایانه نیست) یک بار از سرور گرفته می‌شود؛ شکست ⇒ خطای فارسیِ PCR-E109 (دکمهٔ تصویر دوباره تلاش می‌کند)
        if ($okList -and -not $script:RdTried -and $RdExe -and -not (Find-RustDesk)) {
            $script:RdTried = $true
            $msg.Text = 'اجرای اول: در حال گرفتنِ کلاینتِ RustDesk از سرور (فقط یک بار) ...'; $f.Refresh()
            try { [void](Get-RdClient); $msg.Text = '' }
            catch { $e = Report-Error (Err-Match $_.Exception.Message 'PCR-E109') $_.Exception.Message 'RustDesk client'; $msg.Text = ($e.code + '  ' + $e.title + ' — ' + $e.todo); $msg.ForeColor = [Drawing.Color]::FromArgb(240, 190, 90) }
        }
        if ($okList) { $msg.Text = 'در حال سنجشِ مسیرِ مستقیمِ کامپیوترهای IP ثابت ...'; $f.Refresh(); Probe-Directs; $msg.Text = '' }
        elseif ($script:ListError) { $e = $script:ListError; $msg.Text = ($e.code + '  ' + $e.title + ' — ' + $e.todo + '   (دکمهٔ «عیب‌یابی» جزئیات می‌دهد)'); $msg.ForeColor = [Drawing.Color]::FromArgb(249, 138, 138) }
        & $fill
        # کامپیوتری که الان آفلاین است: «از کی» و «آخرین خطا» زیرِ فهرست
        if ($okList -and $lv.SelectedItems.Count -gt 0) { $c0 = $lv.SelectedItems[0].Tag; if (-not (Is-Online $c0)) { $msg.Text = ('«' + $c0.name + '»: ' + (Offline-Detail $c0)); $msg.ForeColor = [Drawing.Color]::FromArgb(240, 190, 90) } }
    }
    $guard = { param($sb) try { & $sb } catch { $o = Report-Error (Err-Match $_.Exception.Message 'PCR-E190') $_.Exception.Message 'button'; [void](Show-FaDialog $o $false) } }
    $lv.Add_SelectedIndexChanged({
        if ($lv.SelectedItems.Count -gt 0 -and -not $script:Offline) { $c1 = $lv.SelectedItems[0].Tag; if (-not (Is-Online $c1)) { $msg.Text = ('«' + $c1.name + '»: ' + (Offline-Detail $c1)); $msg.ForeColor = [Drawing.Color]::FromArgb(240, 190, 90) } elseif ($script:ListError -eq $null) { $msg.Text = '' } }
    })

    $by = 482
    Add-Btn $f 'تصویر (گرافیکی)' 18 $by 190 { & $guard { $c = & $selected; if ($c) { Act-Screen $c; if ($script:ScreenHint) { $msg.Text = ('RustDesk باز شد. اگر «Key mismatch» نشان داد: ' + $script:ScreenHint); $msg.ForeColor = [Drawing.Color]::FromArgb(240, 190, 90) } } } } | Out-Null
    Add-Btn $f 'خط فرمان (SSH)' 218 $by 190 { & $guard { $c = & $selected; if ($c) { Act-Ssh $c } } } | Out-Null
    Add-Btn $f 'انتقالِ فایل' 418 $by 190 { & $guard { $c = & $selected; if ($c) { Show-FileForm $c $f } } } | Out-Null
    Add-Btn $f 'فرمانِ تکی' 618 $by 190 { & $guard { $c = & $selected; if ($c) { Show-CommandForm $c $f } } } | Out-Null
    Add-Btn $f 'RDP (ویندوزِ Pro)' 818 $by 204 { & $guard { $c = & $selected; if ($c) { Act-Rdp $c } } } | Out-Null
    $bd = Add-Btn $f 'عیب‌یابی' 18 528 300 { & $guard { $c = & $selected; if ($c) { Act-Diagnose $c } } }
    $bd.BackColor = [Drawing.Color]::FromArgb(30, 58, 90)
    Add-Btn $f 'تازه‌سازی' 328 528 200 { & $refresh } | Out-Null
    Add-Btn $f 'باز کردنِ پوشهٔ لاگ' 538 528 230 { try { Start-Process explorer.exe -ArgumentList ('"' + (Join-Path $CtlHome 'logs') + '"') } catch { } } | Out-Null
    Add-Btn $f 'RustDesk ِ من ← سرورِ ما' 778 528 244 {
        & $guard {
            $ask = [Windows.Forms.MessageBox]::Show('این کار فقط چهار گزینهٔ سرورِ ما (نشانی، relay، کلید، api) را در تنظیماتِ RustDesk ِ خودِ شما می‌گذارد و نسخهٔ قبلی را پشتیبان می‌گیرد؛ از این به بعد RustDesk ِ شما به سرورِ ما وصل می‌شود (نه سرورِ عمومیِ RustDesk). لازم است RustDesk کاملاً بسته باشد. ادامه بدهم؟', 'PC Remote', 'YesNo')
            if ($ask -eq 'Yes') { if (Apply-OurRdConfig) { $msg.Text = 'RustDesk ِ شما روی سرورِ ما تنظیم شد. RustDesk را باز کنید.'; $msg.ForeColor = $muted } }
        }
    } | Out-Null
    $foot = New-Object Windows.Forms.Label
    $foot.ForeColor = $muted; $foot.Font = New-Object Drawing.Font('Tahoma', 9); $foot.Location = New-Object Drawing.Point(18, 574); $foot.Size = New-Object Drawing.Size(1004, 30)
    $st = Get-State
    $foot.Text = ('کلیدِ این رایانه روی خودِ همین رایانه می‌ماند · فهرست رمزشده ذخیره می‌شود · شناسهٔ کنترلر: ' + $(if ($st) { $st.id } else { '-' }) + ' · پوشهٔ داده: ' + $CtlHome)
    $f.Controls.Add($foot)

    & $refresh
    if ($shotPath) {
        try { Render-FormShot $f $shotPath } finally { $f.Dispose() }          # v2.2.2: شکستِ نوشتنِ PNG ⇒ استثنا ⇒ خطای کنسول + کدِ ۱ (هرگز پنجره)؛ فرم در هر حال آزاد می‌شود
        Say ('screenshot: ' + $shotPath)
        return 0
    }
    [void]$f.ShowDialog()
    return 0
}

# ---------------------------------------------------------------- راه‌اندازیِ اولِ خودکار + حالت‌های بدونِ پنجره ----------------------------
# راه‌اندازیِ خودکارِ اولین اجرا: ابزارها (ssh)، کلید، ثبت در سرور، گرفتنِ فهرست، و (اگر لازم و ممکن) کلاینتِ RustDesk. خلاصهٔ فارسی چاپ می‌کند. برمی‌گرداند کدِ خروج.
function Setup-Controller {
    Say 'راه‌اندازیِ خودکار: ابزارها، کلید، ثبت در سرور، فهرست ...'
    $items = New-Object System.Collections.Generic.List[string]
    $items.Add('✔ ابزارِ ssh: ' + $script:Ssh)
    $items.Add('✔ کلیدِ این رایانه: ' + $KeyPath)
    $st = Get-State
    $items.Add($(if ($st -and $st.enrolled) { '✔ این رایانه روی سرور ثبت است (شناسهٔ کنترلر ' + $st.id + ')' } elseif ($DryRun) { 'ℹ ثبت در سرور (در dryrun فقط چاپ)' } else { '✘ ثبت در سرور انجام نشد' }))
    $ok = Load-List
    $items.Add($(if ($ok) { '✔ فهرستِ کامپیوترها از سرور گرفته شد (' + @($script:Computers).Count + ' کامپیوتر)' } else { '✘ فهرست از سرور گرفته نشد' + $(if ($script:ListError) { ' (' + $script:ListError.code + ')' } else { '' }) }))
    $rd = Find-RustDesk
    if (-not $rd -and $ok -and $RdExe) { try { $rd = Get-RdClient } catch { [void](Report-Error (Err-Match $_.Exception.Message 'PCR-E109') $_.Exception.Message 'RustDesk client') } }
    $items.Add($(if ($rd) { '✔ کلاینتِ RustDesk آماده است: ' + $rd + ' (تنظیماتِ RustDesk ِ خودتان دست نمی‌خورد)' } else { 'ℹ کلاینتِ RustDesk هنوز نیست؛ با اولین دکمهٔ «تصویر» گرفته می‌شود' }))
    foreach ($i in $items) { Say ('[setup] ' + $i) }
    Say '[setup] اتصال: برنامه را بدونِ آرگومان باز کنید (پنجره)، یا:  list | screen NAME | run NAME CMD | put | get | diagnose NAME'
    return $(if ($ok -or $DryRun) { 0 } else { 1 })
}

# اجرای اولِ خودکار (v2.2، طبقِ شرحِ اولیه: «اجرای اول ابزارها را هم آماده می‌کند»): کلاینتِ قابل‌حملِ RustDesk — فقط اگر روی این رایانه نیست — همان لحظهٔ اولین اجرا (در هر حالت: پنجره یا خطِ فرمان)
# از سرور گرفته می‌شود، نه فقط وقتی «تصویر» زده شد. تنظیماتِ RustDesk ِ خودِ مالک دست نمی‌خورد. شکست (سرور/اینترنت) ⇒ خطای فارسیِ PCR-E109 (هشدار) و کارِ دیگر ادامه می‌دهد؛ دکمهٔ «تصویر» دوباره امتحان می‌کند.
function First-Run-Client {
    if (-not $RdExe -or $Cmd -eq 'shot' -or $Cmd -eq 'rdsetup') { return }
    if (Find-RustDesk) { return }
    Say 'اجرای اول: گرفتنِ کلاینتِ RustDesk از سرور (فقط یک بار؛ تنظیماتِ RustDesk ِ خودتان دست نمی‌خورد) ...'
    try { [void](Get-RdClient) } catch { [void](Report-Error (Err-Match $_.Exception.Message 'PCR-E109') $_.Exception.Message 'RustDesk client (first run)') }
}

# آزمونِ بدونِ پنجره: ثبت (اولین اجرا)، فهرست، بعد از راهِ سرور (پرش) به «یک» کامپیوترِ روشن می‌رود و `hostname` می‌زند.
# $want = نامِ کامپیوتر (selftest NAME)؛ بدونِ آن، اولین کامپیوترِ روشن؛ و برنامه می‌گوید کدام را برداشت (و اگر چند تا روشن بود، آن را هم می‌گوید).
function Self-Test($want) {
    Say 'selftest: key + enrolment + list'
    if (-not (Load-List)) { throw 'PCR-ABORT PCR-E103' }        # خطای فارسیِ Load-List همین الان چاپ شده
    Say ('selftest: ' + @($script:Computers).Count + ' computer(s)')
    foreach ($c in $script:Computers) { Say ('  ' + $c.name + '  online=' + (Is-Online $c) + '  route=' + (Route-Text $c) + '  health=' + (Health-Text $c) + '  rd=' + $(if ($c.rd) { $c.rd.id + ' online=' + $c.rd.online } else { '-' })) }
    $online = @($script:Computers | Where-Object { Is-Online $_ })
    if ($want) {
        $c = $script:Computers | Where-Object { $_.name -eq $want } | Select-Object -First 1
        if (-not $c) { throw (Computer-Not-Found-Text $want) }
        if (-not (Is-Online $c)) { Say ('selftest: ' + $want + ' is offline (' + (Offline-Detail $c) + '); nothing to test'); return 1 }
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

# متنِ خامِ خطای «کامپیوتری با این نام نیست» (برای PCR-E118): نامِ تایپ‌شده، نام‌های موجود، و پیشنهادِ «منظورتان این بود؟» برای نامِ شبیه
# (زیررشته یا فاصلهٔ ویرایشِ ≤ ۲). خالص (فقط از $script:Computers می‌خواند).
function Computer-Not-Found-Text($name) {
    $names = @($script:Computers | ForEach-Object { [string]$_.name })
    $typed = ([string]$name).ToLower()
    $near = @($names | Where-Object { $n = $_.ToLower(); $typed.Length -ge 2 -and ($n.Contains($typed) -or $typed.Contains($n) -or ((Edit-Distance $n $typed) -le 2)) })
    return ('computer not found in the list: ' + $name + $(if ($near.Count) { ' (did you mean: ' + ($near -join ', ') + '?)' } else { '' }) + $(if ($names.Count) { ' | available: ' + ($names -join ', ') } else { ' | the list is empty' }) + ' | run: list')
}

# فاصلهٔ ویرایش (Levenshtein) بینِ دو رشته؛ برای پیشنهادِ نامِ شبیه. خالص.
function Edit-Distance($a, $b) {
    $a = [string]$a; $b = [string]$b
    $prev = 0..$b.Length
    for ($i = 1; $i -le $a.Length; $i++) {
        $cur = @($i)
        for ($j = 1; $j -le $b.Length; $j++) {
            $cost = $(if ($a[$i - 1] -eq $b[$j - 1]) { 0 } else { 1 })
            $cur += [Math]::Min([Math]::Min($prev[$j] + 1, $cur[$j - 1] + 1), $prev[$j - 1] + $cost)
        }
        $prev = $cur
    }
    return $prev[$b.Length]
}

# یک کامپیوتر را با نامش از فهرستِ گرفته‌شده برمی‌گرداند (یا خطای فارسیِ روشن).
function Find-Computer($name) {
    # یک کامپیوتر را با نامش از فهرستِ گرفته‌شده برمی‌گرداند. نامِ غلط (غلطِ تایپی) ⇒ کدِ مشخصِ PCR-E118 با «نام‌های موجود» و (اگر شبیه بود) پیشنهاد، نه خطای ناشناخته
    $c = $script:Computers | Where-Object { $_.name -eq $name } | Select-Object -First 1
    if (-not $c) { throw (Computer-Not-Found-Text $name) }
    return $c
}

# حالتِ خطِ فرمان (بدونِ پنجره): list | screen NAME | run NAME فرمان | put/get NAME مسیرها | diagnose [NAME] | doctor NAME [--fix]. برمی‌گرداند کدِ خروج.
function Cli-Mode($mode, $rest) {
    # حالتِ خطِ فرمان (بدونِ پنجره): list | screen NAME | run NAME فرمان | put/get NAME مسیرها | diagnose | doctor.  برمی‌گرداند کدِ خروج.
    if (-not $NoGui) { Ensure-WinForms }
    if ($mode -eq 'rdsetup') { [void](Apply-OurRdConfig); return 0 }
    [void](Load-List)
    if (@($script:Computers).Count -eq 0 -and $mode -ne 'diagnose') { throw 'PCR-ABORT PCR-E103' }        # خطای فارسیِ Load-List همین الان چاپ شده
    if ($mode -eq 'list') {
        foreach ($c in $script:Computers) { Say ($c.name + '  online=' + (Is-Online $c) + '  route=' + (Route-Text $c) + '  health=' + (Health-Text $c) + '  rd=' + $(if ($c.rd) { $c.rd.id + ' online=' + $c.rd.online } else { '-' })) }
        return $(if ($script:Offline) { 1 } else { 0 })
    }
    if ($mode -eq 'diagnose' -or $mode -eq 'doctor') {
        if (-not $rest -or -not $rest[0]) {
            foreach ($c in $script:Computers) { $j = Doctor-Remote $c.name $false; Say ('== ' + $c.name + ': ' + $(if ($j -and @($j.findings).Count -eq 0) { 'همه‌چیز سالم است' } elseif ($j) { ([string]@($j.findings)[0].code + ' ' + @($j.findings)[0].title) } else { 'تشخیص ممکن نشد' })) }
            if ($script:Computers.Count -eq 0) { [void](Show-Diagnosis ([pscustomobject]@{ name = '(سرور)'; tunnel = $false; health = $null }) $null) }
            return 0
        }
        $c = Find-Computer $rest[0]
        $j = Doctor-Remote $c.name ($rest -contains '--fix')
        [void](Show-Diagnosis $c $j)
        return $(if ($j -and @($j.findings | Where-Object { $_.severity -eq 'error' }).Count -gt 0) { 1 } else { 0 })
    }
    if (-not $rest -or -not $rest[0]) { throw 'نامِ کامپیوتر را بدهید.' }
    $c = Find-Computer $rest[0]
    if ($mode -eq 'screen') { Act-Screen $c; Say $(if ($NoGui) { 'screen: nogui - the RustDesk client was NOT started (it would have been for ' + $c.name + ')' } else { 'screen: the RustDesk client was started for ' + $c.name }); return 0 }
    if ($mode -eq 'put' -or $mode -eq 'get') {
        # put NAME محلی راه‌دور  |  get NAME راه‌دور محلی   (scp از راهِ سرور؛ بدونِ پنجره، نتیجه روی خروجی؛ مسیرِ دارای فاصله نقل‌قول‌دار می‌شود)
        if ($rest.Count -lt 3) { throw 'put/get: NAME و دو مسیر لازم است.' }
        if (Refuse-If-Offline $c) { return 1 }
        $isPut = ($mode -eq 'put')
        $lp = $(if ($isPut) { $rest[1] } else { $rest[2] }); $rp = $(if ($isPut) { $rest[2] } else { $rest[1] })
        $aliases = @(Alias-Chain $c)
        if ($DryRun) { Dry ('routes to ' + $c.name + ' (tried in this order): ' + ($aliases -join ' -> ')) }
        $r = $null
        foreach ($al in $aliases) {
            $r = Run-Native $script:Scp (Scp-Args $al $isPut $lp $rp) $null 300
            if ($r.Code -eq 0 -or -not (Is-ConnectFailure $r.Err)) { break }
            if ($al -like '*-direct') { Direct-Mark-Failed $c }
            if ($al -ne $aliases[$aliases.Count - 1]) { Say ('[route] ' + $al + ' did not connect; trying the next route') }
        }
        if ($r.Out) { Say $r.Out.TrimEnd() }
        if ($r.Err) { Say ('stderr: ' + $r.Err.TrimEnd()) }
        if ($r.Code -ne 0) { [void](Report-Error (Err-Match $r.Err 'PCR-E111') $r.Err.Trim() ($mode + ' ' + $c.name)) }
        Say ($mode + ': exit ' + $r.Code)
        return $r.Code
    }
    $text = (Raw-After $env:PCR_ARGS 2) -replace '(\s+(dryrun|nogui))+\s*$', ''          # «run NAME …»: از تکهٔ سوم به بعد، دقیقاً همان‌طور که تایپ شده (واژه‌های آزمونِ dryrun/nogui ته‌اش نمی‌ماند)
    if (-not $text) { $text = (@($rest | Select-Object -Skip 1) -join ' ') }
    if (-not $text) { throw 'فرمان را بدهید.' }
    $r = Act-Command $c ('"' + $text.Replace('"', '\"') + '"')
    Say $r.Out.TrimEnd()
    if ($r.Err) { Say ('stderr: ' + $r.Err.TrimEnd()) }
    return $r.Code
}

# dryrun: ثبت (چاپ)، فهرستِ ساختگی و همهٔ کارِ دکمه‌ها (تصویر، خط فرمان، انتقال فایل با مسیرِ دارای فاصله، فرمانِ تکی، RDP، عیب‌یابی) را فقط چاپ می‌کند؛ هیچ چیز اجرا یا ساخته نمی‌شود.
function Dry-Actions {
    Say '*** DRY RUN: nothing is started or changed; every action is only printed ***'
    $null = Load-List
    $c = $script:Computers | Select-Object -First 1
    $off = $script:Computers | Select-Object -Skip 1 -First 1
    Write-SshConfig
    Say '--- button «تصویر (گرافیکی)»'; try { Act-Screen $c } catch { [void](Report-Error (Err-Match $_.Exception.Message 'PCR-E190') $_.Exception.Message 'button تصویر') }
    if ($off) { Say '--- button «تصویر (گرافیکی)» on a computer that has no RustDesk yet'; try { Act-Screen $off } catch { [void](Report-Error (Err-Match $_.Exception.Message 'PCR-E190') $_.Exception.Message 'button تصویر') } }
    $fx = $script:Computers | Where-Object { $_.name -eq 'fixed-pc' } | Select-Object -First 1
    if ($fx) {
        Say '--- routes to a fixed-IP computer (the direct address is used only if THIS computer reaches it; then the tunnel; then a jump to the direct address)'
        Say ('[route] ' + $fx.name + ': ' + (@(Alias-Chain $fx) -join ' -> ') + '   (column: ' + (Route-Text $fx) + ')')
    }
    Say '--- button «RustDesk روی سرورِ ما» (only if the owner asks for it)'; try { [void](Apply-OurRdConfig) } catch { [void](Report-Error (Err-Match $_.Exception.Message 'PCR-E190') $_.Exception.Message 'button RustDesk روی سرور') }
    Say '--- button «خط فرمان (SSH)»'; Act-Ssh $c
    Say '--- button «انتقالِ فایل» (send; a path with spaces)'; Act-Copy $c $true 'C:\my files\x y.txt' ('C:/Users/' + $c.user + '/My Documents/')
    Say '--- button «انتقالِ فایل» (get; a path with spaces)'; Act-Copy $c $false 'C:\my files\' ('C:/Users/' + $c.user + '/My Documents/a b.txt')
    Say '--- button «فرمانِ تکی»'; $null = Act-Command $c '"hostname"'
    Say '--- button «RDP»'; Act-Rdp $c
    Say '--- button «عیب‌یابی» (a computer)'; Act-Diagnose $c
    if ($off) { Say '--- a computer that is offline'; $script:Offline = $false; [void](Refuse-If-Offline $off) }
    Say '--- a mistyped computer name (CLI mode: run / put / get / screen / doctor NAME): its own code PCR-E118 with the list of names, not the unknown error'
    try { [void](Find-Computer ($(if ($c) { ([string]$c.name).Substring(0, [Math]::Max(1, ([string]$c.name).Length - 1)) + 'x' } else { 'typo' }))) } catch { [void](Report-Error (Err-Match $_.Exception.Message 'PCR-E190') $_.Exception.Message 'mistyped computer name') }
    Say 'PCR-RESULT: ok'
    return 0
}

# --- نقطهٔ ورود: پوشهٔ داده و لاگ، ابزارها، کلید، known_hosts، ثبت؛ سپس بر اساسِ آرگومان: dryrun / setup / selftest / shot / حالتِ خطِ فرمان / پنجره. خطا ⇒ پیامِ فارسی (کد) + کدِ ۱
$code = 0
try {
    if ($ShotMode -and -not $DryRun) {
        # v2.2.2: shot فقط با «نامِ فایلِ .png» (پیش از هر کارِ دیگر: نه پوشهٔ داده، نه ثبت). نبودِ نام یا پسوندِ غلط = خطای کاربرد؛ کدِ خروج ۲ و فقط متنِ کنسول، هرگز پنجره.
        if (-not $ShotFile -or -not $ShotFile.ToLower().EndsWith('.png')) { Say ('shot: ' + $(if ($ShotFile) { 'پسوندِ فایل باید .png باشد: ' + $ShotFile } else { 'نامِ فایلِ PNG داده نشده' }) + '؛ هیچ پنجره‌ای باز نمی‌شود. مثال:  PC-Remote-Controller.bat shot C:\temp\main.png'); exit 2 }
    }
    Guard 'data folder' 'PCR-E113' { Ensure-Home }
    Guard 'tools' 'PCR-E101' { Ensure-Tools }
    Guard 'key' 'PCR-E102' { Ensure-Key }
    Write-BaseKnown
    Guard 'registration' 'PCR-E105' { Enroll-Controller }
    First-Run-Client
    if ($DryRun -and $Cmd -in @('put', 'get', 'run', 'screen') -and @($Tokens | Where-Object { $_ -ne 'dryrun' -and $_ -ne 'nogui' }).Count -ge 2) { $code = Cli-Mode $Cmd @($Tokens | Where-Object { $_ -ne 'dryrun' -and $_ -ne 'nogui' } | Select-Object -Skip 1) }          # dryrun با آرگومانِ واقعی: همان مسیرِ خطِ فرمان، فقط چاپ (مسیرِ دارای فاصله را هم می‌آزماید)
    elseif ($DryRun) { if (-not $NoGui) { Ensure-WinForms }; $code = Dry-Actions }
    elseif ($Cmd -eq 'setup') { $code = Setup-Controller }
    elseif ($Cmd -eq 'selftest') { $code = Self-Test ($Tokens | Select-Object -Skip 1 -First 1) }
    elseif ($ShotMode) { $code = Show-Main $ShotFile }          # v2.2.2: shot همیشه همین شاخه است (NoGui روشن است)؛ Show-Main با مسیر فقط در حافظه می‌کشد
    elseif ($NoGui -and -not $Cmd) { $code = Cli-Mode 'list' @() }          # nogui: به‌جای پنجره، فهرستِ متنی
    elseif ($Cmd -in @('list', 'screen', 'run', 'put', 'get', 'diagnose', 'doctor', 'rdsetup')) { $code = Cli-Mode $Cmd @($Tokens | Select-Object -Skip 1) }
    else { $code = Show-Main $null }
} catch {
    $m = $_.Exception.Message
    if ($m -notlike 'PCR-ABORT*') { $o = Report-Error (Err-Match $m 'PCR-E190') $m 'main'; if (Can-Ask) { [void](Show-FaDialog $o $false) } }
    elseif ((Can-Ask) -and $script:Errors.Count -gt 0) { [void](Show-FaDialog $script:Errors[$script:Errors.Count - 1] $false) }
    $code = 1
}
exit $code
