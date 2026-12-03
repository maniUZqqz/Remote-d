@echo off
rem ======================================================================================================
rem  PC Remote (v2) - lets the server's administrator work on THIS computer like on a server:
rem    * command line (PowerShell over SSH) + files   - through an encrypted reverse tunnel (works with a changing IP)
rem    * the graphical desktop (RustDesk, connected ONLY to the owner's own server @@RD_HOST@@)
rem    * optional "fixed IP" mode: the computer also listens on a port of its own (keys only), off by default.
rem  Run it once (double-click; Windows asks "Yes" for Administrator rights). Valid until @@EXPIRES@@.
rem  Nothing is opened to the internet or to the local network unless you switch on the fixed-IP mode:
rem  this computer keeps an encrypted tunnel to the server (@@HOST@@), and its SSH server listens only on
rem  127.0.0.1 of this computer, keys only.
rem  Undo everything:  PC-Remote-Setup.bat remove       Test without changing anything:  PC-Remote-Setup.bat dryrun
rem  Options:  setup silent user=NAME | direct ssh=2222 rd=21118 from=1.2.3.4,5.6.7.8 | direct off | panel | guide | remove
rem  Independent of NMarketing / InstAI - it is for the whole computer.
rem ======================================================================================================
setlocal
set "PCR_SELF=%~f0"
set "PCR_ARGS=%*"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:PCR_SELF); $i=$s.IndexOf('#<PS1'+'>'); Invoke-Expression $s.Substring($i)"
set "PCR_RC=%ERRORLEVEL%"
if "%PCR_RC%"=="3" exit /b 0
if /i "%~1"=="panel" exit /b 0
if /i "%~1"=="guide" exit /b 0
echo %PCR_ARGS% | findstr /i /c:"silent" /c:"dryrun" >nul && exit /b %PCR_RC%
echo.
pause
exit /b 0
#<PS1>
# ======================================================================================================
# بخشِ PowerShell ِ PC-Remote-Setup (از اینجا به بعد فقط PowerShell می‌خواند؛ بخشِ بالا فقط یک پوستهٔ .bat است).
# کارش: دسترسیِ مدیرِ سرور به همین کامپیوتر؛ خطِ فرمان (SSH روی تونلِ رمزشده)، تصویرِ گرافیکی (RustDesk که فقط به سرورِ مالک وصل
# است) و «حالتِ IP ثابت» (اختیاری، پیش‌فرض خاموش).
# ورودی: PCR_SELF (مسیرِ همین فایل) و PCR_ARGS (setup / remove / panel / guide / direct ... / dryrun / silent) از بخشِ .bat.
# خروجی: کدِ خروج + خطِ «PCR-RESULT: ...». اثرِ جانبی (جز در dryrun): سرویس‌ها، کارِ زمان‌بندی‌شده، قاعدهٔ فایروال، کلیدها و
# پوشهٔ ProgramData\PCRemote، RustDesk.
# هر تغییر از توابعِ آگاه از dryrun می‌گذرد (W-Text, W-Bytes, Mk-Dir, Rm-It, Svc, Fw-Rule ...) تا «dryrun» فقط چاپ کند.
# ======================================================================================================
# --- مقدارهایی که هنگامِ ساختنِ فایل پر شده‌اند (`pc invite`): سرور، پورت، کلیدِ دعوت، RustDesk ...
$HostName = '@@HOST@@'
$EnrollUser = '@@ENROLL_USER@@'
$SshPort = @@SSH_PORT@@
$KnownHosts = '@@KNOWN_HOSTS@@'
$EnrollKeyB64 = '@@ENROLL_KEY_B64@@'
$ZipSha = '@@ZIP_SHA256@@'
$RdHost = '@@RD_HOST@@'
$RdPort = @@RD_PORT@@
$RdRelay = @@RD_RELAY@@
$RdKey = '@@RD_KEY@@'
$RdExe = '@@RD_EXE@@'
$RdSha = '@@RD_SHA256@@'
$RdVer = '@@RD_VERSION@@'
# api-server: خالی بگذاریم RustDesk نشانیِ «حدسی» http://سرورِ-ما:21114 را می‌سازد و بعد از هر اتصال sysinfo/audit به آن می‌فرستد (پورت بسته است:
# فقط خطای تکراری + تلاشِ بیهودهٔ TCP-proxy از راهِ hbbs). کلاینتِ ۱٫۵٫۳ برای نشانیِ «عمومی» (*.rustdesk.com) نبض/sysinfo/audit را اصلاً نمی‌فرستد
# (src/common.rs: heartbeat_url / get_audit_server وقتی is_public) و تلاشِ TCP-proxy هم فقط برای نشانیِ غیرعمومی است؛ پس همان پیش‌فرضِ خودِ RustDesk
# را می‌گذاریم: چیزی گزارش نمی‌شود و به جایی هم وصل نمی‌شود (ورود به حسابِ RustDesk را هم کسی در این کامپیوترها نمی‌زند).
$RdApi = 'https://admin.rustdesk.com'
$Root = Join-Path $env:ProgramData 'PCRemote'
$TaskPath = '\PCRemote\'
$TaskName = 'PC Remote tunnel'
$SshData = Join-Path $env:ProgramData 'ssh'
$SshdConfig = Join-Path $SshData 'sshd_config'
$AdminKeys = Join-Path $SshData 'administrators_authorized_keys'
$BlockBegin = '# >>> PC Remote: only through the tunnel to the server'
$BlockEnd = '# <<< PC Remote'
$KeyMark = 'pc-remote-admin'
$CtlMark = 'pc-remote-ctl'
$RdPath = Join-Path $env:ProgramFiles 'RustDesk\rustdesk.exe'
$RdService = 'RustDesk'
$FwSsh = 'PCRemote-Direct-SSH'
$FwRd = 'PCRemote-Direct-RustDesk'
$Utf8 = New-Object Text.UTF8Encoding $false

# ---- خطِ فرمان: «setup silent user=NAME»، «direct ssh=2222 rd=21118»، «dryrun» ... (PCR_ARGS را بخشِ .bat می‌دهد)
$Tokens = @("$env:PCR_ARGS".Trim() -split '\s+' | Where-Object { $_ })
$DryRun = ($Tokens -contains 'dryrun')
$Silent = ($Tokens -contains 'silent')
$Opt = @{}
foreach ($t in $Tokens) { if ($t -match '^([a-z-]+)=(.*)$') { $Opt[$Matches[1]] = $Matches[2] } }
$Cmd = $Tokens | Where-Object { $_ -notmatch '=' -and $_ -ne 'dryrun' -and $_ -ne 'silent' -and $_ -ne 'off' } | Select-Object -First 1
$DirectOff = ($Tokens -contains 'off')

# راهنما/رابط: یک صفحهٔ HTML ِ فارسی (کنسول فارسی را خراب نشان می‌دهد، صفحه نه). جاگذارهای @@..@@ ِ آن را Write-GuideFile پر می‌کند.
$GuideTemplate = @'
<!doctype html><html lang="fa" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>راهنمای PC Remote</title>
<style>
:root{color-scheme:dark light}
body{margin:0;background:#0f1115;color:#e7e9ee;font-family:Tahoma,"Segoe UI",sans-serif;line-height:2;padding:26px}
.wrap{max-width:760px;margin:0 auto}
h1{font-size:21px;margin:0 0 4px}
.sub{color:#9aa0a6;font-size:13px;margin-bottom:18px}
.badge{display:inline-block;padding:6px 16px;border-radius:999px;font-weight:bold;font-size:14px}
.ok{background:#15351f;color:#56d98a}.local{background:#13314c;color:#67a8f5}.err{background:#3a1717;color:#f98a8a}
.card{background:#171a21;border:1px solid #262b35;border-radius:14px;padding:14px 18px;margin:13px 0}
.k{color:#9aa0a6;font-size:13px;margin-bottom:3px}
.v{font-size:19px;font-weight:bold;direction:ltr;text-align:right;unicode-bidi:plaintext}
code{background:#0b0d11;border:1px solid #262b35;border-radius:6px;padding:2px 7px;direction:ltr;unicode-bidi:plaintext}
ol{margin:4px 0 0;padding-inline-start:20px}
.errbox{margin-top:10px;background:#2a1414;border:1px solid #5a2626;border-radius:10px;padding:10px 12px;direction:ltr;text-align:left;font-size:12px;white-space:pre-wrap;color:#f2b8b8}
.foot{color:#7b818a;font-size:12px;margin-top:20px}
</style></head><body><div class="wrap">
<h1>راهنمای دسترسی از راه دور — PC Remote</h1>
<div class="sub">این کامپیوتر از راهِ یک تونلِ رمزشده به سرور وصل می‌شود تا مدیر مثلِ یک سرور (VPS) به آن دسترسی داشته باشد؛ هم خطِ فرمان، هم تصویرِ گرافیکی.</div>
<div><span class="badge @@BC@@">@@BADGE@@</span> &nbsp; @@BADGEDESC@@</div>
<div class="card"><div class="k">نامِ این کامپیوتر روی سرور (شناسه برای اتصال)</div><div class="v">@@NAME@@</div></div>
<div class="card"><div class="k">خطِ فرمان و فایل</div>
<div>روی سرور، با دستورِ <code>pc @@NAME@@</code> یک محیطِ کاملِ مدیریتی (PowerShell با دسترسیِ Administrator) روی همین کامپیوتر باز می‌شود؛ و با <code>pc @@NAME@@ put</code> / <code>get</code> فایل رد و بدل می‌شود. از طرفِ شما کاری لازم نیست. کامپیوترِ مالک (برنامهٔ «PC-Remote-Controller») هم از راهِ همان سرور وصل می‌شود.</div></div>
<div class="card"><div class="k">تصویرِ گرافیکی (RustDesk)</div>
<div>وضعیت: <b>@@RDSTATE@@</b> · شناسه: <span class="v" style="font-size:16px">@@RDID@@</span><br>
فقط به سرورِ خودِ مالک وصل می‌شود (نه سرورِ عمومیِ RustDesk) و فقط با «رمزِ دائمی» که روی همین کامپیوتر ساخته شده و فقط نزدِ مدیر است؛ برای همین رمز اینجا نوشته نمی‌شود. اگر کسی وصل شود، پنجرهٔ RustDesk آن را نشان می‌دهد.</div></div>
<div class="card"><div class="k">حالتِ IP ثابت (اختیاری، پیش‌فرض خاموش)</div>
<div>@@DIRECT@@</div></div>
<div class="card"><div class="k">رمز و امنیت</div>
<div>اتصالِ خطِ فرمان فقط با «کلیدِ رمزنگاری» است، نه رمزِ عبور — پس چیزی برای به‌خاطر سپردن نیست. اگر «حالتِ IP ثابت» خاموش باشد هیچ دری به اینترنت یا شبکهٔ محلی باز نمی‌شود؛ فقط همین کامپیوتر به سرور وصل می‌شود. سرویسِ داخلیِ SSH: <b>@@SSHD@@</b> · تونل: <b>@@TASK@@</b>.</div></div>
<div class="card"><div class="k">اگر وصل نشد (عیب‌یابی)</div>
<ol><li>اینترنتِ این کامپیوتر روشن باشد.</li><li>یکی دو دقیقه صبر کنید؛ تونل خودش دوباره تلاش می‌کند.</li><li>اگر باز نشد، همین فایل (<code>PC-Remote-Setup.bat</code>) را دوباره اجرا کنید.</li><li>لاگِ اتصال: <code>@@LOG@@</code></li></ol>@@ERR@@</div>
<div class="card"><div class="k">قطعِ کاملِ دسترسی</div>
<div>فایلِ <code>PC-Remote-Setup.bat</code> را با گزینهٔ <code>remove</code> اجرا کنید (خطِ فرمان: <code>PC-Remote-Setup.bat remove</code>). همه‌چیز — تونل، کلید، سرویس، قاعدهٔ فایروال و RustDesk ِ نصب‌شده توسطِ همین برنامه — برداشته می‌شود.</div></div>
<div class="foot">این صفحه هنگامِ اجرای فایل ساخته شد · @@WHEN@@ · یک نسخه هم روی دسکتاپِ عمومی هست.</div>
</div></body></html>
'@

# چاپِ یک پیام روی کنسول.
function Say($m) { Write-Host $m }

# متنِ ساده را برای گذاشتن در HTML امن می‌کند (& < > ← نهادِ HTML).
function Esc($s) { return ([string]$s).Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;') }

# ---------------------------------------------------------------- کمکی‌های آگاه از dryrun (هر تغییر از این‌ها می‌گذرد) -----
# در حالتِ dryrun: کاری را که «انجام می‌شد» چاپ می‌کند.
function Dry($what) { Say ('[dry-run] ' + $what) }

# یک فایلِ متنی می‌نویسد (در dryrun فقط می‌گوید می‌نوشت). ورودی: مسیر، متن، کدگذاری.
function W-Text($path, $text, $enc) {
    # (در dryrun فقط می‌گوید: مسیر و اندازه)
    if ($DryRun) { Dry ('write ' + $path + ' (' + ([string]$text).Length + ' chars)'); return }
    [IO.File]::WriteAllText($path, $text, $enc)
}

# یک فایلِ دودویی می‌نویسد (در dryrun فقط می‌گوید). ورودی: مسیر، بایت‌ها.
function W-Bytes($path, $bytes) {
    if ($DryRun) { Dry ('write ' + $path + ' (' + $bytes.Length + ' bytes)'); return }
    [IO.File]::WriteAllBytes($path, $bytes)
}

# پوشه می‌سازد (اگر هست هیچ نمی‌کند؛ در dryrun فقط می‌گوید).
function Mk-Dir($path) {
    if ($DryRun) { Dry ('create folder ' + $path); return }
    New-Item -ItemType Directory -Force -Path $path | Out-Null
}

# یک فایل یا پوشه را پاک می‌کند (بی‌خطا اگر نبود؛ در dryrun فقط می‌گوید).
function Rm-It($path) {
    if ($DryRun) { Dry ('delete ' + $path); return }
    Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue
}

# یک سرویسِ ویندوز را Start / Stop / Restart / Auto / Manual می‌کند (در dryrun فقط چاپ).
function Svc($action, $name) {
    # $action یکی از: Start | Stop | Restart | Auto | Manual
    if ($DryRun) { Dry ($action + ' service ' + $name); return }
    switch ($action) {
        'Start'   { Start-Service $name -ErrorAction SilentlyContinue }
        'Stop'    { Stop-Service $name -Force -ErrorAction SilentlyContinue }
        'Restart' { Restart-Service $name -Force -ErrorAction SilentlyContinue }
        'Auto'    { Set-Service $name -StartupType Automatic -ErrorAction SilentlyContinue }
        'Manual'  { Set-Service $name -StartupType Manual -ErrorAction SilentlyContinue }
    }
}

# قاعدهٔ فایروالِ ورودیِ TCP فقط برای «یک» پورت می‌سازد؛ اختیاری فقط از نشانی‌های داده‌شده (فهرستِ ویرگولی). در dryrun فقط چاپ.
function Fw-Rule($name, $display, $port, $from) {
    # قاعدهٔ ورودیِ TCP برای «یک» پورت؛ $from (ویرگولی) اگر داده شود فقط از همان نشانی‌ها
    if ($DryRun) { Dry ('firewall rule ' + $name + ': inbound TCP ' + $port + $(if ($from) { ' only from ' + $from } else { ' from anywhere' })); return }
    Remove-NetFirewallRule -Name $name -ErrorAction SilentlyContinue
    $p = @{ Name = $name; DisplayName = $display; Direction = 'Inbound'; Protocol = 'TCP'; LocalPort = $port; Action = 'Allow'; Profile = 'Any' }
    if ($from) { $p.RemoteAddress = @($from -split ',') }
    New-NetFirewallRule @p | Out-Null
}

# یک قاعدهٔ فایروال را برمی‌دارد (در dryrun فقط چاپ).
function Fw-Remove($name) {
    if ($DryRun) { Dry ('remove firewall rule ' + $name); return }
    Remove-NetFirewallRule -Name $name -ErrorAction SilentlyContinue
}

# اطلاعاتِ ثبتِ این کامپیوتر روی سرور (node.json: نام، پورت، کاربر) یا $null اگر هنوز ثبت نشده.
function Node-Info {
    $p = Join-Path $Root 'node.json'
    if (Test-Path -LiteralPath $p) { try { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json) } catch {} }
    return $null
}

# آنچه این کامپیوتر دربارهٔ RustDesk ِ خودش می‌داند (rd.json: id, password, version, installed_by_us) یا $null.
function Rd-Info {
    # فیلدها: id، password، version، installed_by_us (آیا خودِ این برنامه RustDesk را نصب کرده)
    $p = Join-Path $Root 'rd.json'
    if (Test-Path -LiteralPath $p) { try { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json) } catch {} }
    return $null
}

# انتخاب‌های «IP ثابت» که با اجرای دوباره می‌مانند (settings.json) ← {direct_ssh, direct_rd, allow_from}.
function Get-Settings {
    # پیش‌فرض: همه خاموش (۰)
    $s = @{ direct_ssh = 0; direct_rd = 0; allow_from = '' }
    $p = Join-Path $Root 'settings.json'
    if (Test-Path -LiteralPath $p) {
        try { $j = Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json; $s.direct_ssh = [int]$j.direct_ssh; $s.direct_rd = [int]$j.direct_rd; $s.allow_from = [string]$j.allow_from } catch {}
    }
    return $s
}

# انتخاب‌های «IP ثابت» را در settings.json می‌نویسد. ورودی: همان hashtable ِ Get-Settings.
function Save-Settings($s) {
    W-Text (Join-Path $Root 'settings.json') ($s | ConvertTo-Json -Compress) $Utf8
}

# سلامتِ محلی: sshd روشن است؟ کارِ زمان‌بندی‌شدهٔ تونل هست؟ سرویسِ RustDesk روشن است؟ ← hashtable ِ بولی.
function Local-Health {
    $svc = Get-Service sshd -ErrorAction SilentlyContinue
    $task = $null
    try { $task = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue } catch {}
    $rd = Get-Service $RdService -ErrorAction SilentlyContinue
    return @{ sshd = ($svc -and $svc.Status -eq 'Running'); tunnel = [bool]$task; rustdesk = ($rd -and $rd.Status -eq 'Running') }
}

# یک خط برای راهنما: حالتِ IP ثابت همین الان چیست (خاموش، یا روشن با پورت‌ها و نشانی‌های مجاز).
function Direct-Text {
    # (متن‌ها فارسی‌اند چون در راهنمای HTML می‌آیند)
    $s = Get-Settings
    if (-not $s.direct_ssh -and -not $s.direct_rd) { return 'خاموش. (تنها راهِ ورود، تونلِ رمزشده به سرور است؛ برای IP ثابت: PC-Remote-Setup.bat direct ssh=2222 rd=21118)' }
    $t = @()
    if ($s.direct_ssh) { $t += ('SSH روی پورتِ ' + $s.direct_ssh + ' (فقط با کلید)') }
    if ($s.direct_rd) { $t += ('RustDesk مستقیم روی پورتِ ' + $s.direct_rd) }
    $f = $(if ($s.allow_from) { ' · فقط از: ' + $s.allow_from } else { ' · از هر آدرس' })
    return ('روشن: ' + ($t -join ' و ') + $f)
}

# صفحهٔ HTML ِ راهنما را می‌نویسد (وضعیت، شناسه، RustDesk، IP ثابت، عیب‌یابی) و مسیرِ نسخه‌ای را برمی‌گرداند که مرورگر باز می‌کند.
function Write-GuideFile($status, $name, $errMsg) {
    if (-not $name) { $ni = Node-Info; if ($ni) { $name = $ni.name } }
    if (-not $name) { $name = '(not registered yet)' }
    $h = Local-Health
    switch ($status) {
        'ok'    { $bc = 'ok';    $bt = 'وصل است';      $bd = 'سرور به این کامپیوتر می‌رسد. کارِ دیگری لازم نیست.' }
        'local' { $bc = 'local'; $bt = 'آمادهٔ اتصال';  $bd = 'تنظیماتِ این کامپیوتر انجام شده؛ وصل‌بودنِ نهایی را سرور می‌داند.' }
        default { $bc = 'err';   $bt = 'هنوز وصل نشده'; $bd = 'تونل هنوز بالا نیامده؛ بخشِ عیب‌یابی را ببینید.' }
    }
    $err = ''
    if ($errMsg) { $err = '<div class="errbox">' + (Esc $errMsg) + '</div>' }
    $ri = Rd-Info
    $rdid = $(if ($ri -and $ri.id) { [string]$ri.id } else { '—' })
    $rdst = $(if ($h.rustdesk) { 'روشن' } else { 'خاموش یا نصب نشده' })
    $html = $GuideTemplate.
        Replace('@@BC@@', $bc).Replace('@@BADGE@@', $bt).Replace('@@BADGEDESC@@', $bd).
        Replace('@@NAME@@', (Esc $name)).
        Replace('@@RDID@@', (Esc $rdid)).Replace('@@RDSTATE@@', $rdst).Replace('@@DIRECT@@', (Esc (Direct-Text))).
        Replace('@@SSHD@@', $(if ($h.sshd) { 'روشن' } else { 'خاموش' })).
        Replace('@@TASK@@', $(if ($h.tunnel) { 'فعال' } else { 'نیست' })).
        Replace('@@LOG@@', (Esc (Join-Path $Root 'tunnel.log'))).
        Replace('@@ERR@@', $err).
        Replace('@@WHEN@@', (Get-Date).ToString('yyyy-MM-dd HH:mm'))
    $guide = Join-Path $Root 'guide.html'
    if ($DryRun) { Dry ('write the guide page ' + $guide + ' and the public copy'); return $guide }
    try { [IO.File]::WriteAllText($guide, $html, $Utf8) } catch { $guide = $null }
    # پوشهٔ C:\ProgramData\PCRemote فقط برای مدیرهاست و مرورگرِ کاربر guide.html را آنجا باز نمی‌کند (۲۰۲۶-۱۱-۱۱ «باز نمیشد»).
    # نسخهٔ روی دسکتاپِ عمومی را همه می‌خوانند؛ همان را برمی‌گردانیم تا Open-Guide صفحه‌ای نشان دهد که مرورگر بتواند باز کند.
    $public = Join-Path $env:PUBLIC 'Desktop\PC Remote - Guide.html'
    try { [IO.File]::WriteAllText($public, $html, $Utf8); return $public } catch {}
    return $guide
}

# راهنما را می‌سازد و در مرورگر باز می‌کند (در dryrun/silent باز نمی‌کند).
function Open-Guide($status, $name, $errMsg) {
    $g = Write-GuideFile $status $name $errMsg
    if ($g -and -not $DryRun -and -not $Silent) { try { Start-Process $g } catch {} }
}

# کارِ زمان‌بندی‌شدهٔ تونل را روشن/خاموش می‌کند (با روشن شدنِ ویندوز وصل شود یا نه). برمی‌گرداند موفقیت.
function Set-AutoStart($on) {
    try {
        if ($on) {
            Enable-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction Stop | Out-Null
            Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
        } else {
            Disable-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction Stop | Out-Null
        }
        return $true
    } catch { return $false }
}

# پوشهٔ «PC Remote» را روی دسکتاپِ عمومی می‌سازد (نسخهٔ این فایل، PC Remote.bat، راهنما، متنِ راهنما) و مسیرش را برمی‌گرداند.
function Build-Folder {
    $dir = Join-Path $env:PUBLIC 'Desktop\PC Remote'
    if ($DryRun) { Dry ('build the folder ' + $dir + ' (setup copy, PC Remote.bat, guide, readme)'); return $dir }
    try {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        Copy-Item -LiteralPath $env:PCR_SELF -Destination (Join-Path $dir 'PC-Remote-Setup.bat') -Force
        $launcher = @'
@echo off
cd /d "%~dp0"
start "" "%~dp0PC-Remote-Setup.bat" panel
'@
        [IO.File]::WriteAllText((Join-Path $dir 'PC Remote.bat'), ($launcher.Replace("`r`n", "`n").Replace("`n", "`r`n")), [Text.Encoding]::ASCII)
        if (Test-Path -LiteralPath (Join-Path $Root 'guide.html')) {
            Copy-Item -LiteralPath (Join-Path $Root 'guide.html') -Destination (Join-Path $dir 'PC Remote - Guide.html') -Force
        }
        $readme = "PC Remote`r`n`r`nبرای باز کردنِ کنترل، روی «PC Remote.bat» دو بار کلیک کنید.`r`nراهنما: فایلِ «PC Remote - Guide.html».`r`nبرداشتنِ کامل:  PC-Remote-Setup.bat remove"
        [IO.File]::WriteAllText((Join-Path $dir 'راهنما.txt'), $readme, (New-Object Text.UTF8Encoding $true))
    } catch {}
    return $dir
}

# ابزارِ پنل: یک برچسبِ متنی روی فرم می‌گذارد (جایگاه، اندازهٔ قلم، پررنگ، رنگ) و برمی‌گرداند.
function PL($form, $text, $x, $y, $w, $size, $bold, $color) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text
    $l.Location = New-Object Drawing.Point($x, $y)
    $l.Size = New-Object Drawing.Size($w, 26)
    $l.ForeColor = $color
    $l.Font = New-Object Drawing.Font('Tahoma', $size, $(if ($bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }))
    $form.Controls.Add($l)
    return $l
}

# ابزارِ پنل: یک دکمهٔ تیره روی فرم می‌گذارد و رویدادِ کلیک را به $cb وصل می‌کند.
function PB($form, $text, $x, $y, $w, $cb) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text
    $b.Location = New-Object Drawing.Point($x, $y)
    $b.Size = New-Object Drawing.Size($w, 38)
    $b.FlatStyle = 'Flat'
    $b.ForeColor = [Drawing.Color]::FromArgb(230, 232, 238)
    $b.BackColor = [Drawing.Color]::FromArgb(38, 43, 53)
    $b.Add_Click($cb)
    $form.Controls.Add($b)
    return $b
}

# پنجرهٔ کنترلِ فارسی (راست‌به‌چپ، تیره): وضعیت، وصل/قطعِ تونل، شروعِ خودکار، حالتِ IP ثابت، حذفِ کامل. در dryrun/silent فقط می‌گوید.
function Show-Panel {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $ni = Node-Info
    $name = if ($ni) { [string]$ni.name } else { '-' }
    $fg = [Drawing.Color]::FromArgb(230, 232, 238)
    $muted = [Drawing.Color]::FromArgb(154, 160, 166)
    $st = Get-Settings

    $f = New-Object Windows.Forms.Form
    $f.Text = 'PC Remote'
    $f.ClientSize = New-Object Drawing.Size(540, 700)
    $f.StartPosition = 'CenterScreen'
    $f.RightToLeft = 'Yes'
    $f.RightToLeftLayout = $true
    $f.BackColor = [Drawing.Color]::FromArgb(17, 19, 24)
    $f.Font = New-Object Drawing.Font('Tahoma', 10)
    $f.FormBorderStyle = 'FixedSingle'
    $f.MaximizeBox = $false

    PL $f 'PC Remote - دسترسی از راه دور' 18 14 500 13 $true $fg | Out-Null
    $status = PL $f '' 18 46 500 11 $false $fg
    $idlbl = PL $f '' 18 76 500 11 $true ([Drawing.Color]::FromArgb(103, 168, 245))
    $rdlbl = PL $f '' 18 104 500 10 $false $muted
    $refresh = {
        $h = Local-Health
        if ($h.sshd -and $h.tunnel) {
            $status.Text = 'وضعیت: آمادهٔ اتصال - تونل روشن، سرویس روشن'
            $status.ForeColor = [Drawing.Color]::FromArgb(86, 217, 138)
        } elseif ($h.sshd) {
            $status.Text = 'وضعیت: سرویس روشن، تونل خاموش'
            $status.ForeColor = [Drawing.Color]::FromArgb(240, 190, 90)
        } else {
            $status.Text = 'وضعیت: هنوز راه‌اندازی نشده'
            $status.ForeColor = [Drawing.Color]::FromArgb(249, 138, 138)
        }
        $idlbl.Text = 'شناسهٔ این کامپیوتر روی سرور:  ' + $name
        $ri = Rd-Info
        $rdlbl.Text = 'تصویر (RustDesk): ' + $(if ($h.rustdesk) { 'روشن' } else { 'خاموش/نصب نشده' }) + $(if ($ri -and $ri.id) { '   ·   شناسه ' + $ri.id } else { '' })
    }
    & $refresh

    PL $f 'کنترل' 18 142 300 10 $true $muted | Out-Null
    PB $f 'راه‌اندازی / تعمیر' 18 168 250 { Start-Process $env:PCR_SELF -ArgumentList 'setup' } | Out-Null
    PB $f 'نمایش راهنما' 280 168 240 { Open-Guide 'local' $name $null } | Out-Null
    PB $f 'وصل کن (الان)' 18 214 250 { Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue; & $refresh } | Out-Null
    PB $f 'قطع کن (الان)' 280 214 240 { Stop-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue; & $refresh } | Out-Null

    PL $f 'تنظیمات' 18 266 300 10 $true $muted | Out-Null
    $auto = New-Object Windows.Forms.CheckBox
    $auto.Text = 'با روشن شدنِ ویندوز خودش وصل شود'
    $auto.Location = New-Object Drawing.Point(18, 294)
    $auto.Size = New-Object Drawing.Size(500, 26)
    $auto.ForeColor = $fg
    try { $t = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue; $auto.Checked = ($t -and $t.State -ne 'Disabled') } catch {}
    $auto.Add_Click({ [void](Set-AutoStart $auto.Checked); & $refresh })
    $f.Controls.Add($auto)
    PL $f ('سرور:  ' + $HostName) 18 324 500 9 $false $muted | Out-Null

    PL $f 'حالتِ IP ثابت (اختیاری؛ پیش‌فرض خاموش)' 18 362 500 10 $true $muted | Out-Null
    $cSsh = New-Object Windows.Forms.CheckBox
    $cSsh.Text = 'SSH روی پورتِ'
    $cSsh.Location = New-Object Drawing.Point(18, 392); $cSsh.Size = New-Object Drawing.Size(250, 26); $cSsh.ForeColor = $fg
    $cSsh.Checked = ($st.direct_ssh -gt 0)
    $f.Controls.Add($cSsh)
    $tSsh = New-Object Windows.Forms.TextBox
    $tSsh.Location = New-Object Drawing.Point(280, 392); $tSsh.Size = New-Object Drawing.Size(110, 26)
    $tSsh.Text = $(if ($st.direct_ssh -gt 0) { [string]$st.direct_ssh } else { '2222' })
    $f.Controls.Add($tSsh)
    $cRd = New-Object Windows.Forms.CheckBox
    $cRd.Text = 'RustDesk مستقیم روی پورتِ'
    $cRd.Location = New-Object Drawing.Point(18, 424); $cRd.Size = New-Object Drawing.Size(250, 26); $cRd.ForeColor = $fg
    $cRd.Checked = ($st.direct_rd -gt 0)
    $f.Controls.Add($cRd)
    $tRd = New-Object Windows.Forms.TextBox
    $tRd.Location = New-Object Drawing.Point(280, 424); $tRd.Size = New-Object Drawing.Size(110, 26)
    $tRd.Text = $(if ($st.direct_rd -gt 0) { [string]$st.direct_rd } else { '21118' })
    $f.Controls.Add($tRd)
    PL $f 'فقط از این آدرس‌ها (خالی = همه؛ با ویرگول جدا کنید):' 18 456 500 9 $false $muted | Out-Null
    $tFrom = New-Object Windows.Forms.TextBox
    $tFrom.Location = New-Object Drawing.Point(18, 482); $tFrom.Size = New-Object Drawing.Size(500, 26)
    $tFrom.Text = [string]$st.allow_from
    $f.Controls.Add($tFrom)
    PB $f 'اعمالِ حالتِ IP ثابت' 18 516 500 {
        $ssh = 0; $rd = 0
        if ($cSsh.Checked) { [void][int]::TryParse($tSsh.Text, [ref]$ssh) }
        if ($cRd.Checked) { [void][int]::TryParse($tRd.Text, [ref]$rd) }
        if (($cSsh.Checked -and ($ssh -lt 1 -or $ssh -gt 65535)) -or ($cRd.Checked -and ($rd -lt 1 -or $rd -gt 65535))) {
            [void][Windows.Forms.MessageBox]::Show('شمارهٔ پورت باید بین ۱ تا ۶۵۵۳۵ باشد.', 'PC Remote'); return
        }
        $r = Apply-Direct $ssh $rd $tFrom.Text.Trim()
        [void][Windows.Forms.MessageBox]::Show($(if ($r) { 'انجام شد.' } else { 'انجام نشد؛ پیامِ خطا در لاگِ برنامه است.' }), 'PC Remote')
        & $refresh
    } | Out-Null

    PL $f 'حذف' 18 572 300 10 $true $muted | Out-Null
    $rm = PB $f 'قطعِ کاملِ دسترسی (حذف)' 18 598 500 {
        if ([Windows.Forms.MessageBox]::Show('همهٔ دسترسی از راه دور برداشته شود؟', 'PC Remote', [Windows.Forms.MessageBoxButtons]::YesNo) -eq [Windows.Forms.DialogResult]::Yes) {
            Start-Process $env:PCR_SELF -ArgumentList 'remove'
            $f.Close()
        }
    }
    $rm.BackColor = [Drawing.Color]::FromArgb(74, 30, 30)

    PB $f 'تازه‌سازی وضعیت' 18 646 250 { & $refresh } | Out-Null
    PB $f 'بستن' 280 646 240 { $f.Close() } | Out-Null

    if ($DryRun -or $Silent) { Dry 'would show the control panel here'; $f.Dispose(); return 0 }
    [void]$f.ShowDialog()
    return 0
}

# آیا این اجرا با دسترسیِ Administrator است؟
function Is-Admin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# مسیرِ یک برنامهٔ OpenSSH (ssh.exe, ssh-keygen.exe, sshd.exe) را پیدا می‌کند؛ نبود ⇒ $null.
function Find-Tool($name) {
    foreach ($d in @((Join-Path $env:SystemRoot 'System32\OpenSSH'), (Join-Path $env:ProgramFiles 'OpenSSH'))) {
        $p = Join-Path $d $name
        if (Test-Path -LiteralPath $p) { return $p }
    }
    $c = Get-Command $name -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    return $null
}

# دسترسیِ یک فایل/پوشه را فقط به Administrators و SYSTEM محدود می‌کند (برای کلیدها). در dryrun فقط چاپ.
function Lock-Down($path) {
    # مالک = Administrators؛ DACL فقط Administrators + SYSTEM را دارد (بدونِ ارث‌بری، هیچ‌چیزِ دیگر).
    # OpenSSH ِ ویندوز تونل را با SYSTEM اجرا می‌کند و کلیدِ خصوصی را رد می‌کند («UNPROTECTED PRIVATE KEY FILE / are too open»)
    # اگر حسابِ دیگری در ACL ِ آن باشد. ssh-keygen به کاربری که راه‌اندازی را اجرا می‌کند یک ورودیِ صریحِ (M) روی کلیدِ تازه می‌دهد
    # و /grant:r تنها آن ورودی را نگه می‌دارد؛ اصلاحِ ۱۱/۱۲ مالک را گذاشت ولی آن را نگه داشت و تونل باز هم شکست می‌خورد.
    # پس: اول مالک، بعد /reset (هر ورودیِ صریح می‌رود)، دو حسابِ مجاز را بده، و ارثی‌ها را بردار.
    if ($DryRun) { Dry ('lock down ' + $path + ' (owner Administrators; only Administrators + SYSTEM)'); return }
    $null = & icacls.exe $path /setowner '*S-1-5-32-544'
    $null = & icacls.exe $path /reset
    if (Test-Path -LiteralPath $path -PathType Container) {
        $null = & icacls.exe $path /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F'
    } else {
        $null = & icacls.exe $path /grant:r '*S-1-5-32-544:F' '*S-1-5-18:F'
    }
    $null = & icacls.exe $path /inheritance:r
    $sddl = (Get-Acl -LiteralPath $path).Sddl
    $aces = [regex]::Matches($sddl, '\(A;[^)]*;([^;)]+)\)') | ForEach-Object { $_.Groups[1].Value }
    $bad = @($aces | Where-Object { $_ -ne 'BA' -and $_ -ne 'SY' -and $_ -ne 'S-1-5-32-544' -and $_ -ne 'S-1-5-18' })
    if ($bad.Count -gt 0) { Say ('[!] permissions of ' + $path + ' still list: ' + ($bad -join ', ')) }
}

# یک برنامهٔ کنسولی را اجرا می‌کند و {Code, Out, Err} برمی‌گرداند (ورودیِ اختیاری از فایل). در dryrun فقط چاپ و نتیجهٔ ساختگی.
function Run-Native($exe, $argLine, $stdinFile) {
    # Start-Process + فایل: برای داده‌ٔ دودویی امن است و دردسرِ stderr ِ PowerShell 5.1 را ندارد
    if ($DryRun) { Dry ('run ' + $exe + ' ' + ($argLine -replace '--password "[^"]*"', '--password "***"')); return @{ Code = 0; Out = ''; Err = '' } }
    $out = Join-Path $Root ('run-' + [guid]::NewGuid().ToString('N') + '.out')
    $err = $out + '.err'
    $p = @{ FilePath = $exe; ArgumentList = $argLine; NoNewWindow = $true; Wait = $true; PassThru = $true;
            RedirectStandardOutput = $out; RedirectStandardError = $err }
    if ($stdinFile) { $p.RedirectStandardInput = $stdinFile }
    $proc = Start-Process @p
    $o = ''; $e = ''
    if (Test-Path -LiteralPath $out) { $o = [IO.File]::ReadAllText($out) }
    if (Test-Path -LiteralPath $err) { $e = [IO.File]::ReadAllText($err) }
    Remove-Item -LiteralPath $out, $err -Force -ErrorAction SilentlyContinue
    return @{ Code = $proc.ExitCode; Out = $o; Err = $e }
}

# کلیدِ دعوت (که داخلِ همین فایل است) را فقط تا وقتی درخواست به سرور لازم است روی دیسک می‌گذارد/برمی‌دارد. برمی‌گرداند آیا الان ساخته شد.
function Use-InviteKey($on) {
    # کلیدِ دعوت فقط تا وقتی درخواستی به سرور لازم دارد روی دیسک است؛ Lock-Down = فقط Administrators + SYSTEM
    $ek = Join-Path $Root 'enroll_key'
    if ($on) {
        if (Test-Path -LiteralPath $ek) { return $false }
        W-Bytes $ek ([Convert]::FromBase64String($EnrollKeyB64))
        Lock-Down $ek
        return $true
    }
    Rm-It $ek
}

# آرگومان‌های ssh برای یک درخواستِ ثبت‌نام به سرور (کلیدِ دعوت، known_hosts ِ سنجاق‌شده، کاربرِ pcenroll).
function Ssh-Args($request) {
    return ('-i "{0}" -p {4} -o BatchMode=yes -o ConnectTimeout=20 -o StrictHostKeyChecking=yes -o "UserKnownHostsFile={1}" {5}@{2} {3}' -f `
            (Join-Path $Root 'enroll_key'), (Join-Path $Root 'known_hosts'), $HostName, $request, $SshPort, $EnrollUser)
}

# در dryrun: جوابِ ساختگیِ سرور تا همهٔ مرحله‌ها قابلِ پیمایش باشند.
function Dry-Reply($request) {
    # (فقط برای dryrun)
    switch ($request) {
        'enroll' { return [pscustomobject]@{ ok = $true; name = 'dryrun-pc'; port = 22399; host = $HostName; tunnel_user = 'pcremote';
                   admin_pubkey = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUN';
                   ctl_pubkeys = @('ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUN pc-remote-ctl:dryrun');
                   client_ip = '203.0.113.7'; rd = [pscustomobject]@{ rd_key = $RdKey } } }
        'gui'    { return [pscustomobject]@{ ok = $true; online = $true; id = 'dry' } }
        'direct' { return [pscustomobject]@{ ok = $true; host = '203.0.113.7' } }
        default  { return [pscustomobject]@{ ok = $true; message = 'dry-run' } }
    }
}

# یک درخواستِ JSON (enroll / check / gui / direct) را از راهِ ssh به سرور می‌فرستد و جوابِ JSON را برمی‌گرداند. در dryrun جوابِ ساختگی.
function Ask-Server($request, $body) {
    if ($DryRun) {
        $shown = ($body | ConvertTo-Json -Compress) -replace '"(tunnel_pubkey|rd_password)":"[^"]*"', '"$1":"..."'
        Dry ('ask the server (ssh ' + $EnrollUser + '@' + $HostName + ':' + $SshPort + '): ' + $request + ' ' + $shown)
        return (Dry-Reply $request)
    }
    $ssh = Find-Tool 'ssh.exe'
    if (-not $ssh) { throw 'this Windows has no ssh.exe (OpenSSH client): Settings > Apps > Optional features > add "OpenSSH Client"' }
    $in = Join-Path $Root 'request.json'
    [IO.File]::WriteAllText($in, ($body | ConvertTo-Json -Compress), $Utf8)
    $madeKey = Use-InviteKey $true
    try { $r = Run-Native $ssh (Ssh-Args $request) $in }
    finally { Remove-Item -LiteralPath $in -Force -ErrorAction SilentlyContinue; if ($madeKey) { Use-InviteKey $false } }
    $line = $r.Out -split "`n" | Where-Object { $_.Trim().StartsWith('{') } | Select-Object -Last 1
    if (-not $line) { throw ('the server did not answer: ' + ($r.Err + ' ' + $r.Out).Trim()) }
    return ($line | ConvertFrom-Json)
}

# یک فایلِ دودویی (openssh-zip / rustdesk-exe) را از همان کانالِ SSH می‌گیرد و در $dest می‌ریزد. در dryrun فقط چاپ.
function Fetch-FromServer($request, $dest) {
    # خروجیِ ssh (stdout) مستقیم در فایل ریخته می‌شود
    $ssh = Find-Tool 'ssh.exe'
    if (-not $ssh) { throw 'this Windows has no ssh.exe (OpenSSH client): Settings > Apps > Optional features > add "OpenSSH Client"' }
    if ($DryRun) { Dry ('fetch ' + $request + ' from the server into ' + $dest); return }
    $madeKey = Use-InviteKey $true
    try { $null = Start-Process -FilePath $ssh -ArgumentList (Ssh-Args $request) -NoNewWindow -Wait -RedirectStandardOutput $dest -RedirectStandardError ($dest + '.err') }
    finally { Remove-Item -LiteralPath ($dest + '.err') -Force -ErrorAction SilentlyContinue; if ($madeKey) { Use-InviteKey $false } }
}

# مرحلهٔ ۱/۸: سرور OpenSSH نصب باشد (ویژگیِ ویندوز، یا بستهٔ گرفته‌شده از سرور با SHA-256 ِ سنجیده)؛ سرویس خودکار و روشن شود.
function Ensure-Sshd {
    if (Get-Service sshd -ErrorAction SilentlyContinue) {
        Say '[1/8] OpenSSH server: already installed'
    } elseif ($DryRun) {
        Say '[1/8] OpenSSH server: not installed'
        Dry 'add the Windows feature OpenSSH.Server (or, if Windows cannot, unpack the package fetched from the server into Program Files\OpenSSH)'
        return
    } else {
        Say '[1/8] OpenSSH server: adding the Windows feature (may take a few minutes) ...'
        try { $null = Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' -ErrorAction Stop }
        catch { Say ('    Windows could not add it: ' + $_.Exception.Message) }
        if (-not (Get-Service sshd -ErrorAction SilentlyContinue)) {
            Say '    taking the copy from the server instead ...'
            $zip = Join-Path $Root 'OpenSSH-Win64.zip'
            Fetch-FromServer 'openssh-zip' $zip
            if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $ZipSha.ToUpper()) { throw 'the OpenSSH package from the server is damaged' }
            $tmp = Join-Path $Root 'openssh-unzip'
            Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
            Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
            $dest = Join-Path $env:ProgramFiles 'OpenSSH'
            New-Item -ItemType Directory -Force -Path $dest | Out-Null
            Copy-Item -Path (Join-Path $tmp 'OpenSSH-Win64\*') -Destination $dest -Recurse -Force
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dest 'install-sshd.ps1') | Out-Null
            Remove-Item -LiteralPath $tmp, $zip, ($zip + '.err') -Recurse -Force -ErrorAction SilentlyContinue
        }
        if (-not (Get-Service sshd -ErrorAction SilentlyContinue)) { throw 'the OpenSSH server could not be installed' }
    }
    Svc 'Auto' 'sshd'
    Svc 'Start' 'sshd'
    if ($DryRun) { return }
    for ($i = 0; $i -lt 30 -and -not (Test-Path -LiteralPath $SshdConfig); $i++) { Start-Sleep -Seconds 1 }
    if (-not (Test-Path -LiteralPath $SshdConfig)) { throw "sshd did not write $SshdConfig" }
}

# متنِ تازهٔ sshd_config: بلوکِ ما (فقط 127.0.0.1، فقط کلید) اول می‌آید و ListenAddress های قدیمی کامنت می‌شوند؛ بلوکِ قبلیِ خودمان برداشته می‌شود (تکرارپذیر).
function Configured-Text($lines, $directPort) {
    # بلوکِ ما اول می‌آید (sshd اولین مقدارِ هر کلیدواژه را می‌گیرد)؛ خط‌های ListenAddress ِ قدیمی کامنت می‌شوند.
    # $directPort > 0: حالتِ IP ثابت، یک «ListenAddress 0.0.0.0:PORT» اضافه (فقط-کلید همچنان برقرار است: بدونِ رمز)
    $keep = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($ln in $lines) {
        $t = $ln.Trim()
        if ($t -eq $BlockBegin) { $skip = $true; continue }
        if ($skip) { if ($t -eq $BlockEnd) { $skip = $false }; continue }
        if ($t -match '^(?i)listenaddress\s') { $ln = '#PCR# ' + $ln }
        $keep.Add($ln)
    }
    while ($keep.Count -gt 0 -and -not $keep[$keep.Count - 1].Trim()) { $keep.RemoveAt($keep.Count - 1) }   # با هر اجرا خطِ خالیِ تازه روی هم نمی‌ماند
    $block = @($BlockBegin, 'ListenAddress 127.0.0.1')
    if ($directPort -gt 0) { $block += ('ListenAddress 0.0.0.0:' + $directPort) }
    $block += @('PasswordAuthentication no', 'PubkeyAuthentication yes', 'PermitEmptyPasswords no', 'KbdInteractiveAuthentication no', $BlockEnd)
    return ((@($block) + @($keep)) -join "`n") + "`n"
}

# مرحلهٔ ۲/۸: sshd_config را می‌نویسد و می‌سنجد (sshd -t)، پوستهٔ پیش‌فرض را PowerShell می‌کند، قاعدهٔ پورتِ ۲۲ را غیرفعال می‌کند و sshd را دوباره راه می‌اندازد.
function Configure-Sshd($directPort) {
    if ($directPort -gt 0) { Say ('[2/8] OpenSSH server: 127.0.0.1 + the fixed-IP port ' + $directPort + ', keys only') }
    else { Say '[2/8] OpenSSH server: only on 127.0.0.1 of this computer, keys only' }
    if ($DryRun) {
        Dry ('back up ' + $SshdConfig + ' once (.before-pc-remote)')
        Dry ('rewrite ' + $SshdConfig + ': our block first -> ListenAddress 127.0.0.1' + $(if ($directPort -gt 0) { ', ListenAddress 0.0.0.0:' + $directPort } else { '' }) + ', no passwords')
        Dry 'registry HKLM:\SOFTWARE\OpenSSH DefaultShell = PowerShell'
        Dry 'disable the stock firewall rule OpenSSH-Server-In-TCP (port 22 is not needed)'
        Svc 'Restart' 'sshd'
        return
    }
    if (-not (Test-Path -LiteralPath ($SshdConfig + '.before-pc-remote'))) {
        Copy-Item -LiteralPath $SshdConfig -Destination ($SshdConfig + '.before-pc-remote')
    }
    [IO.File]::WriteAllText($SshdConfig, (Configured-Text ([IO.File]::ReadAllLines($SshdConfig)) $directPort), $Utf8)
    $sshd = Find-Tool 'sshd.exe'
    if ($sshd) {
        $r = Run-Native $sshd ('-t -f "{0}"' -f $SshdConfig) $null
        if ($r.Code -ne 0) { throw ('sshd_config check failed: ' + $r.Err + $r.Out) }
    }
    New-Item -Path 'HKLM:\SOFTWARE\OpenSSH' -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -PropertyType String -Force `
        -Value (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') | Out-Null
    # چیزی بیرونِ این کامپیوتر گوش نمی‌دهد (مگر حالتِ IP ثابت که قاعدهٔ خودش را دارد)، پس قاعدهٔ پیش‌فرضِ پورتِ ۲۲ لازم نیست
    Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue | Disable-NetFirewallRule -ErrorAction SilentlyContinue
    Restart-Service sshd -Force
}

# متنِ tunnel.cmd: حلقه‌ای که ssh -N -R را دائم بالا نگه می‌دارد (لاگِ چرخشی، ۱۶ ثانیه صبر بینِ تلاش‌ها).
function Tunnel-Cmd($ssh, $info) {
    # به‌جای `timeout` از `ping` استفاده شده: timeout.exe کنسول می‌خواهد و کارِ SYSTEM کنسول ندارد
    $lines = @(
        '@echo off',
        'rem PC Remote tunnel - written by PC-Remote-Setup.bat; run by the task \PCRemote\PC Remote tunnel (SYSTEM)',
        'setlocal',
        'set "D=%~dp0"',
        ':loop',
        'if exist "%D%tunnel.log" for %%A in ("%D%tunnel.log") do if %%~zA GTR 1000000 move /y "%D%tunnel.log" "%D%tunnel.prev.log" >nul',
        ('echo [%date% %time%] connecting to {0}>>"%D%tunnel.log"' -f $info.host),
        ('"{0}" -N -T -p {4} -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o ConnectTimeout=20 -o BatchMode=yes -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=%D%known_hosts" -i "%D%tunnel_key" -R 127.0.0.1:{1}:127.0.0.1:22 {2}@{3} >>"%D%tunnel.log" 2>&1' -f $ssh, $info.port, $info.tunnel_user, $info.host, $SshPort),
        'ping -n 16 127.0.0.1 >nul',
        'goto loop'
    )
    return ($lines -join "`r`n") + "`r`n"
}

# ---------------------------------------------------------------- RustDesk (تصویرِ گرافیکی) ------------------------------------
# رمزِ دائمیِ تصادفیِ RustDesk (۱۶ نویسه، بدونِ نویسه‌های شبیه هم) با مولدِ امنِ ویندوز.
function New-RdPassword {
    # فقط همین کامپیوتر و سرور آن را می‌بینند
    $chars = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'
    $bytes = New-Object byte[] 16
    $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
    $rng.GetBytes($bytes)
    $rng.Dispose()
    return (-join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] }))
}

# متنِ RustDesk2.toml: فقط سرورِ ما (ID/relay/key)، دسترسیِ بی‌حضور فقط با رمزِ دائمی، بدونِ کشفِ شبکهٔ محلی؛ دسترسیِ مستقیمِ IP فقط اگر خواسته شده.
function Rd-Toml($directRdPort) {
    # RustDesk2.toml: فقط سرورِ ما (سرورِ ID، relay، کلید)، دسترسیِ بی‌حضور فقط با رمزِ دائمی، بدونِ کشفِ شبکهٔ محلی؛
    # دسترسیِ مستقیمِ IP (حالتِ IP ثابت) فقط وقتی خواسته شود. کلیدها همان‌هایی‌اند که خودِ کلاینت می‌نویسد (با کلاینتِ قابل‌حمل سنجیده شد).
    $dir = $(if ($directRdPort -gt 0) { 'Y' } else { 'N' })
    $lines = @(
        ("rendezvous_server = '{0}:{1}'" -f $RdHost, $RdPort), 'nat_type = 1', 'serial = 0', '', '[options]',
        ("custom-rendezvous-server = '{0}:{1}'" -f $RdHost, $RdPort),
        ("relay-server = '{0}:{1}'" -f $RdHost, $RdRelay),
        ("key = '{0}'" -f $RdKey), ("api-server = '{0}'" -f $RdApi),
        "approve-mode = 'password'", "verification-method = 'use-permanent-password'", "enable-lan-discovery = 'N'",
        ("direct-server = '{0}'" -f $dir))
    if ($directRdPort -gt 0) { $lines += ("direct-access-port = '{0}'" -f $directRdPort) }
    return (($lines -join "`n") + "`n")
}

# پوشه‌هایی که RustDesk در آن‌ها RustDesk2.toml را می‌خواند: حساب‌های سرویس (پیش از ورودِ کاربر) و کاربرِ این کامپیوتر.
function Rd-ConfigDirs($winUser) {
    # (حساب‌های سرویس پیش از ورودِ هر کاربر مهم‌اند؛ کاربرِ این کامپیوتر هم برای وقتی که پنجرهٔ RustDesk باز می‌شود)
    $d = @('C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\RustDesk\config',
           (Join-Path $env:SystemRoot 'System32\config\systemprofile\AppData\Roaming\RustDesk\config'))
    $uhome = Join-Path (Split-Path $env:PUBLIC) $winUser
    if ($winUser -and (Test-Path -LiteralPath $uhome)) { $d += (Join-Path $uhome 'AppData\Roaming\RustDesk\config') }
    return $d
}

# RustDesk2.toml را در همهٔ پوشه‌های لازم می‌نویسد (نسخهٔ قبلی یک بار به .before-pc-remote پشتیبان می‌شود).
function Write-RdConfig($winUser, $directRdPort) {
    $text = Rd-Toml $directRdPort
    foreach ($dir in (Rd-ConfigDirs $winUser)) {
        Mk-Dir $dir
        $f = Join-Path $dir 'RustDesk2.toml'
        if ((Test-Path -LiteralPath $f) -and -not (Test-Path -LiteralPath ($f + '.before-pc-remote')) -and -not $DryRun) {
            Copy-Item -LiteralPath $f -Destination ($f + '.before-pc-remote') -Force
        }
        W-Text $f $text $Utf8
    }
}

# رشتهٔ «rustdesk.exe --config ...»: JSON ِ {host,key,api,relay} ← base64 ← وارونه (علاوه بر فایل، برای اطمینان).
function Rd-ConfigString {
    # (کمربند و بند‌ِ کنارِ فایل؛ قالب را خودِ RustDesk تعیین کرده)
    $j = ('{{"host":"{0}:{1}","key":"{2}","api":"{4}","relay":"{0}:{3}"}}' -f $RdHost, $RdPort, $RdKey, $RdRelay, $RdApi)
    $b = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($j)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    $a = $b.ToCharArray(); [Array]::Reverse($a)
    return (-join $a)
}

# اگر RustDesk نیست، نسخهٔ سنجاق‌شده را از سرورِ خودمان (کانالِ SSH، SHA-256 ِ سنجیده) می‌گیرد و بی‌صدا نصب می‌کند. برمی‌گرداند آیا الان نصب شد.
function Ensure-RustDesk {
    # اگر از قبل نصب باشد دست نمی‌زند (نگه داشته می‌شود)
    if (Test-Path -LiteralPath $RdPath) { Say '    RustDesk: already installed (kept)'; return $false }
    Say ('    RustDesk ' + $RdVer + ': fetching the installer from the server ...')
    $exe = Join-Path $Root $RdExe
    Fetch-FromServer 'rustdesk-exe' $exe
    if (-not $DryRun) {
        if (-not (Test-Path -LiteralPath $exe) -or (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -ne $RdSha.ToUpper()) { throw 'the RustDesk installer from the server is missing or damaged' }
    }
    Say '    RustDesk: installing (silent) ...'
    $r = Run-Native $exe '--silent-install' $null
    if ($DryRun) { Dry ('wait until ' + $RdPath + ' and the service ' + $RdService + ' exist'); return $true }
    for ($i = 0; $i -lt 60 -and -not (Test-Path -LiteralPath $RdPath); $i++) { Start-Sleep -Seconds 2 }
    if (-not (Test-Path -LiteralPath $RdPath)) { throw ('RustDesk did not install (' + $r.Err + ')') }
    for ($i = 0; $i -lt 15 -and -not (Get-Service $RdService -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Seconds 2 }
    if (-not (Get-Service $RdService -ErrorAction SilentlyContinue)) { $null = Run-Native $RdPath '--install-service' $null; Start-Sleep -Seconds 5 }
    Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
    return $true
}

# شناسه‌ای که RustDesk به این کامپیوتر داده (rustdesk.exe --get-id)؛ تا بالا آمدنِ سرویس چند بار تلاش می‌کند. نشد ⇒ $null.
function Get-RdId {
    # (به سرویس/سرور نیاز دارد؛ برای همین تکرار می‌کند)
    if ($DryRun) { Dry ($RdPath + ' --get-id (retries up to 60 s)'); return '123456789' }
    for ($i = 0; $i -lt 30; $i++) {
        $r = Run-Native $RdPath '--get-id' $null
        $id = ([string]$r.Out).Trim()
        if ($id -match '^[0-9]{6,12}$') { return $id }
        Start-Sleep -Seconds 2
    }
    return $null
}

# مرحلهٔ ۷/۸: نصب، اشاره به سرورِ ما، رمزِ دائمی، حالتِ سرویس، و گزارشِ شناسه+رمز به سرور. برمی‌گرداند آیا سرور آن را آنلاین دید.
function Setup-RustDesk($winUser, $hostKeyLine, $compName) {
    # [7/8]: نصب، اشاره به سرور و کلیدِ ما، رمزِ دائمیِ بی‌حضور، حالتِ سرویس، گزارشِ شناسه + رمز به سرور
    Say '[7/8] RustDesk: the graphical remote, connected only to our own server'
    if (-not $RdKey) { Say '    (the server had no RustDesk key when this file was made: skipping the graphical part)'; return $false }
    $set = Get-Settings
    $installedNow = Ensure-RustDesk
    Svc 'Stop' $RdService
    Write-RdConfig $winUser $set.direct_rd
    Svc 'Auto' $RdService
    Svc 'Start' $RdService
    if (-not $DryRun) { Start-Sleep -Seconds 4 }
    $null = Run-Native $RdPath ('--config "{0}"' -f (Rd-ConfigString)) $null      # همان تنظیمات دوباره، با فرمانِ خودِ RustDesk (اگر زائد باشد بی‌ضرر است)
    $ri = Rd-Info
    $pw = $(if ($ri -and $ri.password) { [string]$ri.password } else { New-RdPassword })
    # `--password` با سرویسِ در حالِ اجرا از راهِ IPC حرف می‌زند و فقط آن‌وقت «Done!» می‌گوید؛ درست بعد از نصب شاید چند بار لازم شود
    $pwDone = $false
    for ($i = 0; $i -lt 10 -and -not $pwDone; $i++) {
        $r = Run-Native $RdPath ('--password "{0}"' -f $pw) $null
        $pwDone = ($DryRun -or ([string]$r.Out) -match 'Done')
        if (-not $pwDone) { Start-Sleep -Seconds 3 }
    }
    if (-not $pwDone) { throw 'RustDesk did not accept the permanent password (is its service running?)' }
    $id = Get-RdId
    if (-not $id) { throw 'RustDesk gave no ID (is its service running?)' }
    $installedByUs = $(if ($ri -and $null -ne $ri.installed_by_us) { [bool]$ri.installed_by_us } else { [bool]$installedNow })
    W-Text (Join-Path $Root 'rd.json') (@{ id = $id; password = $pw; version = $RdVer; installed_by_us = $installedByUs } | ConvertTo-Json -Compress) $Utf8
    Say ('    this computer''s RustDesk ID: ' + $id)
    $online = $false
    for ($i = 0; $i -lt 18 -and -not $online; $i++) {
        $r = Ask-Server 'gui' @{ name = $compName; host_key = $hostKeyLine; rd_id = $id; rd_password = $pw; rd_version = $RdVer }
        if (-not $r.ok) { throw ('the server refused the RustDesk registration: ' + $r.message) }
        $online = [bool]$r.online
        if (-not $online -and -not $DryRun) { Start-Sleep -Seconds 5 }
        if ($DryRun) { break }
    }
    if ($online) { Say '    OK - our server sees this computer''s RustDesk (online)' }
    else { Say '    [!] registered with the server, but the server does not see it online yet (give it a minute; check the internet / firewall for ports 21115-21117)' }
    return $online
}

# ---------------------------------------------------------------- حالتِ IP ثابت ----------------------------------------------
# حالتِ IP ثابت را روشن/خاموش می‌کند: sshd روی پورتِ دلخواه هم گوش دهد (فقط کلید) + قاعدهٔ فایروال فقط برای همان پورت؛ RustDesk مستقیم؛ و خبر به سرور.
function Apply-Direct($dSsh, $dRd, $dFrom) {
    # حالتِ IP ثابت را روشن/خاموش می‌کند: sshd روی $dSsh هم گوش می‌دهد (فقط کلید) + قاعدهٔ فایروال فقط برای همان پورت (و فقط از
    # $dFrom اگر داده شود)؛ دسترسیِ مستقیمِ RustDesk روی $dRd. ۰ = خاموش. به سرور خبر می‌دهد تا `pc NAME` مستقیم برود.
    try {
        Save-Settings @{ direct_ssh = [int]$dSsh; direct_rd = [int]$dRd; allow_from = [string]$dFrom }
        Configure-Sshd ([int]$dSsh)
        if ($dSsh -gt 0) { Fw-Rule $FwSsh 'PC Remote - direct SSH (keys only)' $dSsh $dFrom } else { Fw-Remove $FwSsh }
        if ($dRd -gt 0) { Fw-Rule $FwRd 'PC Remote - RustDesk direct IP' $dRd $dFrom } else { Fw-Remove $FwRd }
        if ((Test-Path -LiteralPath $RdPath) -or $DryRun) {
            $ni = Node-Info
            Svc 'Stop' $RdService
            Write-RdConfig $(if ($ni) { [string]$ni.user } else { $env:USERNAME }) ([int]$dRd)
            Svc 'Start' $RdService
        }
        $ni = Node-Info
        if ($ni -or $DryRun) {
            $hk = (Get-Content -LiteralPath (Join-Path $SshData 'ssh_host_ed25519_key.pub') -Raw -ErrorAction SilentlyContinue)
            $hkl = $(if ($hk) { ($hk.Trim() -split ' ')[0..1] -join ' ' } else { 'ssh-ed25519 AAAA' })
            try {
                $r = Ask-Server 'direct' @{ name = $(if ($ni) { $ni.name } else { 'dryrun-pc' }); host_key = $hkl; ssh_port = [int]$dSsh; rd_port = [int]$dRd }
                if (-not $r.ok) { throw ('the server refused: ' + $r.message) }
                Say ('The server will reach this computer directly at ' + $r.host + $(if ($dSsh -gt 0) { ':' + $dSsh } else { ' (fixed-IP mode is off)' }))
            } catch {
                # بخشِ محلی انجام شد؛ فقط خبر دادن به سرور شکست خورد (معمولاً: دعوتِ داخلِ این فایل منقضی شده)
                Say ('[!] could not tell the server: ' + $_.Exception.Message)
                Say ('    this computer is set up; on the server run:  pc add-direct ' + $(if ($ni) { $ni.name } else { 'NAME' }) + ' auto ' + $dSsh)
            }
        }
        return $true
    } catch { Say ('[!] fixed-IP mode: ' + $_.Exception.Message); return $false }
}

# ---------------------------------------------------------------- جریان‌های اصلی -------------------------------------------------
# جریانِ اصلیِ راه‌اندازی/تعمیر (مراحلِ ۱ تا ۸): sshd، کلیدِ تونل، ثبت در سرور، کلیدهای مدیر، کارِ تونل، RustDesk، IP ثابت، راهنما. برمی‌گرداند کدِ خروج.
function Setup {
    $ni0 = Node-Info
    $winUser = $(if ($Opt['user']) { $Opt['user'] } elseif ($env:USERNAME -like '*$' -and $ni0) { [string]$ni0.user } else { $env:USERNAME })
    Say ('This computer: ' + $env:COMPUTERNAME + ' (user ' + $winUser + ') -> server ' + $HostName)
    Mk-Dir $Root
    Lock-Down $Root
    $ek = Join-Path $Root 'enroll_key'
    W-Bytes $ek ([Convert]::FromBase64String($EnrollKeyB64))
    Lock-Down $ek
    W-Text (Join-Path $Root 'known_hosts') ($KnownHosts + "`n") $Utf8
    Lock-Down (Join-Path $Root 'known_hosts')

    $set = Get-Settings
    if ($Opt['ssh']) { $set.direct_ssh = [int]$Opt['ssh'] }
    if ($Opt['rd']) { $set.direct_rd = [int]$Opt['rd'] }
    if ($Opt['from']) { $set.allow_from = $Opt['from'] }
    Ensure-Sshd
    Configure-Sshd ([int]$set.direct_ssh)

    Say '[3/8] tunnel key'
    $tk = Join-Path $Root 'tunnel_key'
    if ($DryRun) { Dry ('ssh-keygen -t ed25519 ' + $tk + ' (kept if it already exists)') }
    elseif (-not ((Test-Path -LiteralPath $tk) -and (Test-Path -LiteralPath ($tk + '.pub')))) {
        Remove-Item -LiteralPath $tk, ($tk + '.pub') -Force -ErrorAction SilentlyContinue
        $kg = Find-Tool 'ssh-keygen.exe'
        if (-not $kg) { throw 'ssh-keygen.exe not found' }
        $r = Run-Native $kg ('-q -t ed25519 -N "" -C pc-remote@{0} -f "{1}"' -f $env:COMPUTERNAME, $tk) $null
        if ($r.Code -ne 0) { throw ('ssh-keygen failed: ' + $r.Err) }
    }
    Lock-Down $tk
    if ($DryRun) { $hostKey = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUN'; $tunnelPub = 'ssh-ed25519 AAAA-dry-run' }
    else {
        $hostKey = (Get-Content -LiteralPath (Join-Path $SshData 'ssh_host_ed25519_key.pub') -Raw).Trim()
        $tunnelPub = (Get-Content -LiteralPath ($tk + '.pub') -Raw).Trim()
    }
    $hostKeyLine = ($hostKey -split ' ')[0..1] -join ' '

    Say '[4/8] registering with the server'
    $info = Ask-Server 'enroll' @{ computer = $env:COMPUTERNAME; user = $winUser; windows = [Environment]::OSVersion.VersionString;
                                   tunnel_pubkey = $tunnelPub; host_key = $hostKey }
    if (-not $info.ok) { throw ('the server refused: ' + $info.message) }
    W-Text (Join-Path $Root 'node.json') (@{ name = $info.name; port = $info.port; user = $winUser; at = (Get-Date).ToString('s') } | ConvertTo-Json -Compress) $Utf8

    Say '[5/8] the administrator keys (the server''s, and the owner''s controller)'
    $old = @()
    if (Test-Path -LiteralPath $AdminKeys) { $old = [IO.File]::ReadAllLines($AdminKeys) | Where-Object { $_.Trim() -and ($_ -notmatch $KeyMark) -and ($_ -notmatch $CtlMark) } }
    $parts = $info.admin_pubkey.Split(' ')
    $new = @(('{0} {1} {2}' -f $parts[0], $parts[1], $KeyMark))
    foreach ($c in @($info.ctl_pubkeys)) { if ($c) { $new += $c } }
    W-Text $AdminKeys (((@($old) + $new) -join "`n") + "`n") $Utf8
    Lock-Down $AdminKeys

    Say '[6/8] the tunnel (a SYSTEM task from Windows start-up, restarted if it stops)'
    $ssh = Find-Tool 'ssh.exe'
    W-Text (Join-Path $Root 'tunnel.cmd') (Tunnel-Cmd $ssh $info) ([Text.Encoding]::ASCII)
    Lock-Down (Join-Path $Root 'tunnel.cmd')
    if ($DryRun) {
        Dry ('stop the old task, then register the SYSTEM task ' + $TaskPath + $TaskName + ' (at start-up + every 5 minutes) running ' + (Join-Path $Root 'tunnel.cmd') + ' and start it')
    } else {
        Stop-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
        $action = New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot 'System32\cmd.exe') -Argument ('/d /c "{0}"' -f (Join-Path $Root 'tunnel.cmd'))
        $t1 = New-ScheduledTaskTrigger -AtStartup
        $t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Minutes 5)
        $principal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
                    -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
        Register-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Action $action -Trigger $t1, $t2 -Principal $principal `
            -Settings $settings -Description 'PC Remote: keeps the encrypted tunnel to the server open (PC-Remote-Setup.bat)' -Force | Out-Null
        Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName
    }

    Say ''
    Say 'Checking that the server can log in through the tunnel ...'
    $tunnelOk = $false
    if ($DryRun) { Dry 'wait up to 60 s for the server''s «check» to succeed'; $tunnelOk = $true }
    else {
        for ($i = 0; $i -lt 12 -and -not $tunnelOk; $i++) {
            Start-Sleep -Seconds 5
            try { $st = Ask-Server 'check' @{ name = $info.name } } catch { $st = @{ ok = $false; message = $_.Exception.Message } }
            if ($st.ok) { $tunnelOk = $true }
            elseif ($i -eq 3 -or $i -eq 8) { Say ('  still waiting: ' + $st.message) }
        }
    }
    $result = 'ok'
    if ($tunnelOk) {
        Say ('OK - the server reaches this computer as "' + $info.name + '".')
    } else {
        Say ('[!] The tunnel did not come up. Its log: ' + (Join-Path $Root 'tunnel.log'))
        if (Test-Path -LiteralPath (Join-Path $Root 'tunnel.log')) { Get-Content -LiteralPath (Join-Path $Root 'tunnel.log') -Tail 8 | ForEach-Object { Say ('    ' + $_) } }
        $result = 'partial (the tunnel did not come up)'
    }

    # بخشِ گرافیکی مستقل است: شکستش هرگز دسترسیِ خطِ فرمانِ بالا را خراب نمی‌کند
    $rdOk = $false
    try { $rdOk = Setup-RustDesk $winUser $hostKeyLine $info.name } catch { Say ('[!] RustDesk: ' + $_.Exception.Message); $result = 'partial (RustDesk: ' + $_.Exception.Message + ')' }
    if ($tunnelOk -and -not $rdOk -and $result -eq 'ok') { $result = 'partial (RustDesk is not online yet)' }

    Say '[8/8] fixed-IP mode'
    if ($set.direct_ssh -gt 0 -or $set.direct_rd -gt 0) { if (-not (Apply-Direct $set.direct_ssh $set.direct_rd $set.allow_from)) { $result = 'partial (fixed-IP mode failed)' } }
    else { Say '    off (the default): the computer is reached only through the tunnel and RustDesk''s relay'; Save-Settings $set }

    if ($tunnelOk -and (Test-Path -LiteralPath $ek)) { Rm-It $ek }
    [void](Write-GuideFile $(if ($tunnelOk) { 'ok' } else { 'error' }) $info.name $(if ($tunnelOk) { $null } else { 'The tunnel did not come up yet. Check this computer''s internet, then use «connect now» / run this file again. Log: ' + (Join-Path $Root 'tunnel.log') }))
    $dir = Build-Folder
    Say ('The control panel and guide are in the "PC Remote" folder on the desktop:  ' + $dir)
    Say 'Undo at any time:  PC-Remote-Setup.bat remove'
    Say ('PCR-RESULT: ' + $result)
    if (-not $Silent -and -not $DryRun) { Show-Panel | Out-Null }
    if ($tunnelOk) { return 0 } else { return 2 }
}

# برداشتنِ کاملِ همهٔ آنچه این برنامه ساخته (تونل، کار، کلیدها، قاعده‌های فایروال، پیکربندیِ RustDesk؛ RustDesk فقط اگر خودش نصب کرده). برمی‌گرداند کدِ خروج.
function Remove-All {
    Say 'Removing PC Remote ...'
    if ($DryRun) {
        Dry ('stop + unregister the task ' + $TaskPath + $TaskName); Dry 'end the tunnel ssh process'; Dry ('delete the PC Remote lines from ' + $AdminKeys)
        Fw-Remove $FwSsh; Fw-Remove $FwRd
        Dry 'RustDesk: put the old RustDesk2.toml back (if there was one); uninstall RustDesk only if this tool installed it'
        Svc 'Stop' 'sshd'; Svc 'Manual' 'sshd'; Rm-It $Root
        Say 'PCR-RESULT: ok'
        return 0
    }
    Stop-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Get-CimInstance Win32_Process -Filter "Name='ssh.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'PCRemote' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $AdminKeys) {
        $rest = [IO.File]::ReadAllLines($AdminKeys) | Where-Object { $_.Trim() -and ($_ -notmatch $KeyMark) -and ($_ -notmatch $CtlMark) }
        [IO.File]::WriteAllText($AdminKeys, ((@($rest) -join "`n") + "`n"), $Utf8)
    }
    Fw-Remove $FwSsh; Fw-Remove $FwRd
    $ri = Rd-Info
    $ni = Node-Info
    foreach ($dir in (Rd-ConfigDirs $(if ($ni) { [string]$ni.user } else { '' }))) {
        $f = Join-Path $dir 'RustDesk2.toml'
        if (Test-Path -LiteralPath ($f + '.before-pc-remote')) { Move-Item -LiteralPath ($f + '.before-pc-remote') -Destination $f -Force }
        elseif (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    }
    if ($ri -and $ri.installed_by_us) {
        Stop-Service $RdService -Force -ErrorAction SilentlyContinue
        $u = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\RustDesk' -ErrorAction SilentlyContinue).UninstallString
        if ($u) { try { Start-Process cmd.exe -ArgumentList ('/c ' + $u) -Wait } catch {} }
        elseif (Test-Path -LiteralPath $RdPath) { try { Start-Process $RdPath -ArgumentList '--uninstall' -Wait } catch {} }
    } else { Stop-Service $RdService -Force -ErrorAction SilentlyContinue; Start-Service $RdService -ErrorAction SilentlyContinue }
    Stop-Service sshd -Force -ErrorAction SilentlyContinue
    Set-Service sshd -StartupType Manual -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue
    Say 'Done: the tunnel, the task, the administrator keys and the firewall rules are gone; RustDesk is back to how it was (uninstalled if this tool installed it); the OpenSSH server is stopped (start-up: manual).'
    Say 'PCR-RESULT: ok'
    return 0
}

# --- نقطهٔ ورود: اگر Administrator نیستیم (و dryrun نیست) همین فایل را با دسترسیِ مدیر دوباره اجرا می‌کند و کدِ ۳ می‌دهد (بخشِ .bat آن را «تمام» می‌داند)
if (-not $DryRun -and -not (Is-Admin)) {
    Say 'Asking Windows for Administrator rights ...'
    $a = "$env:PCR_ARGS".Trim()
    if ($a) { Start-Process -FilePath $env:PCR_SELF -ArgumentList $a -Verb RunAs } else { Start-Process -FilePath $env:PCR_SELF -Verb RunAs }
    exit 3
}
# هر خطا ⇒ استثنا ⇒ پیامِ خطا + «PCR-RESULT: fail ...» + صفحهٔ راهنمای خطا؛ کدِ خروج ۱
$ErrorActionPreference = 'Stop'
if ($DryRun) { Say '*** DRY RUN: nothing below is changed, every action is only printed ***' }
try {
    # فقط آخرین مقدار: هر چیزی که یک cmdlet داخلِ تابع به pipeline نوشته نباید کدِ خروج شود
    if ($Cmd -eq 'remove') { $code = Remove-All | Select-Object -Last 1 }
    elseif ($Cmd -eq 'setup') { $code = Setup | Select-Object -Last 1 }
    elseif ($Cmd -eq 'panel') { $code = Show-Panel | Select-Object -Last 1 }
    elseif ($Cmd -eq 'guide') { Open-Guide 'local' $null $null; $code = 0 }
    elseif ($Cmd -eq 'direct') {
        $s0 = Get-Settings
        if ($DirectOff) { $ps = 0; $pr = 0; $pf = '' }
        else { $ps = $(if ($Opt['ssh']) { [int]$Opt['ssh'] } else { $s0.direct_ssh }); $pr = $(if ($Opt['rd']) { [int]$Opt['rd'] } else { $s0.direct_rd }); $pf = $(if ($Opt['from']) { $Opt['from'] } else { $s0.allow_from }) }
        $code = $(if (Apply-Direct $ps $pr $pf) { 0 } else { 1 })
    }
    elseif (Test-Path -LiteralPath (Join-Path $Root 'node.json')) { $code = Show-Panel | Select-Object -Last 1 }  # قبلاً راه‌اندازی شده: پنجرهٔ کنترل را باز کن
    else { $code = Setup | Select-Object -Last 1 }
} catch {
    Say ''
    Say ('[!] ' + $_.Exception.Message)
    Say ('PCR-RESULT: fail ' + $_.Exception.Message)
    try { Open-Guide 'error' $null $_.Exception.Message } catch {}
    $code = 1
}
exit $code
