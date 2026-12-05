@echo off
rem ======================================================================================================
rem  PC Remote (v2.2) - lets the server's administrator work on THIS computer like on a server. ONE double-click does everything:
rem    * checks the computer first (Windows, PowerShell, disk, clock, internet, the server, antivirus, proxy/VPN, other SSH/RustDesk installs)
rem    * installs what is missing (OpenSSH: Windows feature, else the copy from the server) and RustDesk (the copy from the server)
rem    * command line (PowerShell over SSH) + files - through an encrypted reverse tunnel (works with a changing IP)
rem    * the graphical desktop (RustDesk, connected ONLY to the owner's own server @@RD_HOST@@)
rem    * detects by itself whether this computer's public IP is reachable from outside (fixed IP) and offers the direct mode then
rem    * a self-repair agent (a SYSTEM task every 5 minutes + at start-up) that restarts what broke, reports to the server and updates itself from it
rem    * NOTE: the OpenSSH default shell is switched to PowerShell (so remote commands are PowerShell, not cmd.exe); "remove" puts the old value back
rem    * every problem is explained in Persian with a code (PCR-Exxx), what to do, what to install, and a "fix it" button
rem  Run it once (double-click; Windows asks "Yes" for Administrator rights). Valid until @@EXPIRES@@.
rem  Nothing is opened to the internet or to the local network unless this computer's IP is reachable AND you agree: this computer keeps
rem  an encrypted tunnel to the server (@@HOST@@), and its SSH server listens only on 127.0.0.1 of this computer, keys only.
rem  Undo everything:  PC-Remote-Setup.bat remove       Test without changing anything:  PC-Remote-Setup.bat dryrun
rem  Options:  setup silent user=NAME | direct ssh=2222 rd=21118 from=1.2.3.4,5.6.7.8 [ctl=off] | direct off | direct=auto | repair | health | diag | panel | guide | remove | selfcheck
rem  (fixed-IP mode: the firewall opens for the server; the owner's own computers - known to the server as controllers - are added automatically unless from=... or ctl=off is given)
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
echo %PCR_ARGS% | findstr /i /c:"silent" /c:"dryrun" /c:"selfcheck" >nul && exit /b %PCR_RC%
echo.
pause
exit /b 0
#<PS1>
# ======================================================================================================
# بخشِ PowerShell ِ PC-Remote-Setup (از اینجا به بعد فقط PowerShell می‌خواند؛ بخشِ بالا فقط یک پوستهٔ .bat است).
# کارش: دسترسیِ مدیرِ سرور به همین کامپیوتر؛ خطِ فرمان (SSH روی تونلِ رمزشده)، تصویرِ گرافیکی (RustDesk که فقط به سرورِ مالک وصل
# است)، «حالتِ IP ثابت» (فقط اگر IP از بیرون در دسترس باشد و کاربر بخواهد) و «عاملِ» تعمیرِ خودکار.
# ورودی: PCR_SELF (مسیرِ همین فایل) و PCR_ARGS (setup / remove / panel / guide / direct ... / repair / health / diag / dryrun / silent).
# خروجی: کدِ خروج + خطِ «PCR-RESULT: ...». اثرِ جانبی (جز در dryrun): سرویس‌ها، دو کارِ زمان‌بندی‌شده (تونل، سلامت‌سنج)، قاعدهٔ فایروال،
# کلیدها و پوشهٔ ProgramData\PCRemote (لاگِ چرخشی هم آنجاست)، RustDesk.
# هر تغییر از توابعِ آگاه از dryrun می‌گذرد (W-Text, W-Bytes, Mk-Dir, Rm-It, Svc, Fw-Rule ...) تا «dryrun» فقط چاپ کند.
# آزمون (فقط dryrun / PCR_TEST=1): PCR_INJECT=PCR-E005,E009 یک خطا را «تزریق» می‌کند؛ PCR_MOCK_NET=ok شبکه را واقعی نمی‌سنجد؛
#   PCR_MOCK_PROBE=reachable|blocked؛ PCR_HOME / PCR_LOG_DIR / PCR_SHOT_DIR پوشهٔ داده، لاگ و عکسِ پنجره‌ها را عوض می‌کنند.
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
$AgentVersion = '@@AGENT_VERSION@@'
# api-server: خالی بگذاریم RustDesk نشانیِ «حدسی» http://سرورِ-ما:21114 را می‌سازد و بعد از هر اتصال sysinfo/audit به آن می‌فرستد (پورت بسته است:
# فقط خطای تکراری + تلاشِ بیهودهٔ TCP-proxy از راهِ hbbs). کلاینتِ ۱٫۵٫۳ برای نشانیِ «عمومی» (*.rustdesk.com) نبض/sysinfo/audit را اصلاً نمی‌فرستد
# (src/common.rs: heartbeat_url / get_audit_server وقتی is_public) و تلاشِ TCP-proxy هم فقط برای نشانیِ غیرعمومی است؛ پس همان پیش‌فرضِ خودِ RustDesk
# را می‌گذاریم: چیزی گزارش نمی‌شود و به جایی هم وصل نمی‌شود (ورود به حسابِ RustDesk را هم کسی در این کامپیوترها نمی‌زند).
$RdApi = 'https://admin.rustdesk.com'
$Root = $(if ($env:PCR_HOME) { $env:PCR_HOME } else { Join-Path $env:ProgramData 'PCRemote' })
$TaskPath = '\PCRemote\'
$TaskName = 'PC Remote tunnel'
$HealthTaskName = 'PC Remote health'
$AgentFile = Join-Path $Root 'agent.ps1'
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
$FwProbe = 'PCRemote-Probe'
$Utf8 = New-Object Text.UTF8Encoding $false
$Area = 'setup'
$script:TmpDir = $Root

# ---- خطِ فرمان: «setup silent user=NAME»، «direct ssh=2222 rd=21118»، «health»، «dryrun» ... (PCR_ARGS را بخشِ .bat یا agent.ps1 می‌دهد)
$Tokens = @("$env:PCR_ARGS".Trim() -split '\s+' | Where-Object { $_ })
$DryRun = ($Tokens -contains 'dryrun')
$Silent = ($Tokens -contains 'silent')
$NoGui = (($Tokens -contains 'nogui') -or ($env:PCR_NOGUI -eq '1'))        # «nogui»: هیچ پنجره/مرورگر/UAC ِ گرافیکی باز نمی‌شود (آزمونِ بی‌مزاحمت)؛ هر چه پنجره می‌خواست فقط چاپ می‌شود
$Opt = @{}
foreach ($t in $Tokens) { if ($t -match '^([a-z-]+)=(.*)$') { $Opt[$Matches[1]] = $Matches[2] } }
$Cmd = $Tokens | Where-Object { $_ -notmatch '=' -and $_ -ne 'dryrun' -and $_ -ne 'silent' -and $_ -ne 'nogui' -and $_ -ne 'off' } | Select-Object -First 1
$DirectOff = ($Tokens -contains 'off')
if ($Cmd -eq 'health') { $Silent = $true }

@@COMMON_PS@@

# راهنما/رابط: یک صفحهٔ HTML ِ فارسی (کنسول فارسی را خراب نشان می‌دهد، صفحه نه). جاگذارهای @@..@@ ِ آن را Write-GuideFile پر می‌کند.
$GuideTemplate = @'
<!doctype html><html lang="fa" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>راهنمای PC Remote</title>
<style>
:root{color-scheme:dark light}
body{margin:0;background:#0f1115;color:#e7e9ee;font-family:Tahoma,"Segoe UI",sans-serif;line-height:2;padding:26px}
.wrap{max-width:780px;margin:0 auto}
h1{font-size:21px;margin:0 0 4px}
.sub{color:#9aa0a6;font-size:13px;margin-bottom:18px}
.badge{display:inline-block;padding:6px 16px;border-radius:999px;font-weight:bold;font-size:14px}
.ok{background:#15351f;color:#56d98a}.local{background:#13314c;color:#67a8f5}.err{background:#3a1717;color:#f98a8a}
.card{background:#171a21;border:1px solid #262b35;border-radius:14px;padding:14px 18px;margin:13px 0}
.k{color:#9aa0a6;font-size:13px;margin-bottom:3px}
.v{font-size:19px;font-weight:bold;direction:ltr;text-align:right;unicode-bidi:plaintext}
code{background:#0b0d11;border:1px solid #262b35;border-radius:6px;padding:2px 7px;direction:ltr;unicode-bidi:plaintext}
ol,ul{margin:4px 0 0;padding-inline-start:20px}
table.codes{border-collapse:collapse;margin-top:8px;font-size:13px;width:100%}table.codes td{border-top:1px solid #262b35;padding:5px 8px;vertical-align:top}table.codes td:first-child{direction:ltr;white-space:nowrap;color:#9aa0a6}
li.good{color:#56d98a;list-style:'✔ '}li.bad{color:#f98a8a;list-style:'✘ '}li.note{color:#9aa0a6;list-style:'ℹ '}
.errbox{margin-top:10px;background:#2a1414;border:1px solid #5a2626;border-radius:10px;padding:10px 14px;color:#f2d0d0}
.errbox b.code{direction:ltr;unicode-bidi:plaintext;display:inline-block;color:#ffb4b4}
.errbox .tech{direction:ltr;text-align:left;font-size:12px;white-space:pre-wrap;color:#f2b8b8}
.foot{color:#7b818a;font-size:12px;margin-top:20px}
</style></head><body><div class="wrap">
<h1>راهنمای دسترسی از راه دور — PC Remote</h1>
<div class="sub">این کامپیوتر از راهِ یک تونلِ رمزشده به سرور وصل می‌شود تا مدیر مثلِ یک سرور (VPS) به آن دسترسی داشته باشد؛ هم خطِ فرمان، هم تصویرِ گرافیکی. یک «عاملِ» تعمیرِ خودکار هم هر ۵ دقیقه همه‌چیز را می‌سنجد و خرابی را درست می‌کند.</div>
<div><span class="badge @@BC@@">@@BADGE@@</span> &nbsp; @@BADGEDESC@@</div>
<div class="card"><div class="k">نتیجهٔ بررسی‌های نهایی</div><ul>@@SUMMARY@@</ul></div>
<div class="card"><div class="k">نامِ این کامپیوتر روی سرور (شناسه برای اتصال)</div><div class="v">@@NAME@@</div></div>
<div class="card"><div class="k">چطور وصل شوم؟</div>
<div>روی سرور: <code>pc @@NAME@@</code> (خطِ فرمان با دسترسیِ Administrator)، <code>pc @@NAME@@ gui</code> (شناسه و رمزِ تصویر)، <code>pc @@NAME@@ put</code> / <code>get</code> (فایل)، <code>pc doctor @@NAME@@</code> (عیب‌یابیِ فارسی). روی رایانهٔ مالک: برنامهٔ «PC-Remote-Controller» (دکمهٔ تصویر / خط فرمان / انتقالِ فایل / عیب‌یابی).</div></div>
<div class="card"><div class="k">تصویرِ گرافیکی (RustDesk)</div>
<div>وضعیت: <b>@@RDSTATE@@</b> · شناسه: <span class="v" style="font-size:16px">@@RDID@@</span><br>
رمزِ دائمیِ دسترسیِ بی‌حضور روی همین کامپیوتر ساخته شد و فقط نزدِ مدیر است: در سرور (<code>pc @@NAME@@ gui</code>) و روی همین کامپیوتر در فایلِ <code>@@RDFILE@@</code> (فقط برای Administrator ها)؛ برای همین اینجا نوشته نمی‌شود. RustDesk فقط به سرورِ خودِ مالک وصل می‌شود (نه سرورِ عمومیِ RustDesk). اگر کسی وصل شود، پنجرهٔ RustDesk آن را نشان می‌دهد.</div></div>
<div class="card"><div class="k">نوعِ IP و حالتِ IP ثابت (اختیاری، پیش‌فرض خاموش)</div>
<div>@@IPNOTE@@<br>@@DIRECT@@</div></div>
<div class="card"><div class="k">پوستهٔ پیش‌فرضِ SSH روی این کامپیوتر و نوشتنِ فرمان‌های راه‌دور</div>
<div>@@SHELLNOTE@@<br>
<b>چطور فرمان بنویسم؟</b> هر چه با <code>pc @@NAME@@ run '...'</code> یا از دکمهٔ «فرمانِ تکی» می‌فرستید <b>PowerShell</b> است، نه cmd: <code>pc @@NAME@@ run 'Get-ChildItem C:\Users'</code>، <code>pc @@NAME@@ run 'Get-Service sshd'</code>. در PowerShell ِ ۵٫۱ به‌جای <code>&amp;&amp;</code> از <code>;</code> استفاده کنید. دستورهای cmd را این‌طور بدهید: <code>pc @@NAME@@ run 'cmd /c "dir C:\"'</code>. مسیرِ دارای فاصله را در نقل‌قول بگذارید. در <code>pc @@NAME@@ put/get</code> مسیرِ ویندوز را با اسلشِ رو به جلو بنویسید (<code>C:/Users/...</code>).</div></div>
<div class="card"><div class="k">رمز و امنیت</div>
<div>اتصالِ خطِ فرمان فقط با «کلیدِ رمزنگاری» است، نه رمزِ عبور — پس چیزی برای به‌خاطر سپردن نیست. اگر «حالتِ IP ثابت» خاموش باشد هیچ دری به اینترنت یا شبکهٔ محلی باز نمی‌شود؛ فقط همین کامپیوتر به سرور وصل می‌شود. سرویسِ داخلیِ SSH: <b>@@SSHD@@</b> · تونل: <b>@@TASK@@</b> · تعمیرِ خودکار: <b>@@AGENT@@</b>.</div></div>
@@ERR@@
<div class="card"><div class="k">فهرستِ کاملِ کدهای خطا</div>
<div>هر پیامِ خطا یک کد (<code>PCR-Exxx</code>) دارد. فهرستِ کامل با «چه شد / علت / چه کنید»: روی سرور <code>pc errors</code>؛ در مخزن: <code>docs/ERRORS-fa.md</code> (<code>github.com/maniUZqqz/Remote-d</code>)؛ و همین‌جا (آفلاین هم کار می‌کند):
<details><summary>نمایشِ همهٔ کدهای این کامپیوتر (@@CODECOUNT@@ کد)</summary><table class="codes">@@CODETABLE@@</table></details></div></div>
<div class="card"><div class="k">اگر وصل نشد (عیب‌یابی)</div>
<ol><li>اینترنتِ این کامپیوتر روشن باشد.</li><li>یکی دو دقیقه صبر کنید؛ تونل خودش دوباره تلاش می‌کند و عاملِ تعمیر هر ۵ دقیقه آنچه خراب شده را درست می‌کند.</li><li>اگر باز نشد، «PC Remote.bat» را باز کنید و «بررسی و تعمیر (همین الان)» را بزنید، یا همین فایل را دوباره اجرا کنید.</li><li>روی سرور: <code>pc doctor @@NAME@@</code> علت و راه‌حل را به فارسی می‌گوید؛ لاگ‌ها: <code>@@LOG@@</code> (و نسخه‌ای هم روی سرور).</li></ol></div>
<div class="card"><div class="k">قطعِ کاملِ دسترسی</div>
<div>فایلِ <code>PC-Remote-Setup.bat</code> را با گزینهٔ <code>remove</code> اجرا کنید (خطِ فرمان: <code>PC-Remote-Setup.bat remove</code>). همه‌چیز — تونل، عاملِ تعمیر، کلید، سرویس، قاعدهٔ فایروال و RustDesk ِ نصب‌شده توسطِ همین برنامه — برداشته می‌شود.</div></div>
<div class="foot">این صفحه هنگامِ اجرای فایل ساخته شد · @@WHEN@@ · یک نسخه هم روی دسکتاپِ عمومی هست.</div>
</div></body></html>
'@

# ---------------------------------------------------------------- کمکی‌های آگاه از dryrun (هر تغییر از این‌ها می‌گذرد) -----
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

# آیا متنِ این خطا یعنی «سرویسِ فایروالِ ویندوز (MpsSvc) خاموش/غیرفعال است»؟ (ویندوز در آن حالت هنگامِ ساختنِ قاعده می‌گوید «There are no more endpoints
# available from the endpoint mapper» = PCR-E090 ِ دیده‌شده در نصبِ واقعی.) خالص.
function Test-FirewallOffError($msg) {
    return ([string]$msg -match 'no more endpoints available from the endpoint mapper|0x800706D9|Windows Firewall service is not running')
}

# قاعدهٔ فایروالِ ورودیِ TCP فقط برای «یک» پورت می‌سازد؛ اختیاری فقط از نشانی‌های داده‌شده (فهرستِ ویرگولی). در dryrun فقط چاپ.
# سرویسِ فایروال خاموش باشد ⇒ استثنایی با متنِ «the Windows Firewall service is not running (...)» (PCR-E051) به‌جای خطای ناشناخته.
function Fw-Rule($name, $display, $port, $from) {
    # قاعدهٔ ورودیِ TCP برای «یک» پورت؛ $from (ویرگولی) اگر داده شود فقط از همان نشانی‌ها
    Inject-Throw 'PCR-E051' 'New-NetFirewallRule : There are no more endpoints available from the endpoint mapper.'
    if ($DryRun) { Dry ('firewall rule ' + $name + ': inbound TCP ' + $port + $(if ($from) { ' only from ' + $from } else { ' from anywhere' })); return }
    try {
        Remove-NetFirewallRule -Name $name -ErrorAction SilentlyContinue
        $p = @{ Name = $name; DisplayName = $display; Direction = 'Inbound'; Protocol = 'TCP'; LocalPort = $port; Action = 'Allow'; Profile = 'Any' }
        if ($from) { $p.RemoteAddress = @($from -split ',') }
        New-NetFirewallRule @p | Out-Null
    } catch {
        if (Test-FirewallOffError $_.Exception.Message) { throw ('the Windows Firewall service is not running (' + ([string]$_.Exception.Message).Trim() + ')') }
        throw
    }
}

# یک قاعدهٔ فایروال را برمی‌دارد (در dryrun فقط چاپ). هرگز استثنا نمی‌دهد (سرویسِ فایروال خاموش باشد هم؛ آن‌وقت قاعده‌ای هم نیست که برداشته شود).
function Fw-Remove($name) {
    if ($DryRun) { Dry ('remove firewall rule ' + $name); return }
    try { Remove-NetFirewallRule -Name $name -ErrorAction SilentlyContinue } catch { Log 'WARN' ('could not remove firewall rule ' + $name + ': ' + $_.Exception.Message) }
}

# قاعدهٔ موقتِ آزمونِ دسترسی را می‌سازد. سرویسِ فایروال خاموش باشد (PCR-E051) خطای فارسیِ مشخص گزارش می‌شود ولی ادامه می‌دهیم: فایروال خاموش است
# پس چیزی جلوی آزمون را نمی‌گیرد. برمی‌گرداند آیا قاعده ساخته شد؛ هر خطای دیگر دوباره پرتاب می‌شود.
function Open-ProbeRule($port, $from) {
    try { Fw-Rule $FwProbe 'PC Remote - temporary reachability test' $port $from; return $true }
    catch {
        $m = $_.Exception.Message
        if (-not (Test-FirewallOffError $m)) { throw }
        [void](Report-Error 'PCR-E051' $m 'IP type detection')
        Say '    the Windows Firewall service is off: nothing blocks the test, so it continues without the temporary rule'
        return $false
    }
}

# حالتِ IP ثابت بدونِ فایروالِ روشن ممکن نیست (دسترسی باید فقط به سرور محدود شود): اگر سرویسِ فایروال خاموش است پیش از هر تغییری استثنای PCR-E051 می‌دهد.
function Require-Firewall {
    Inject-Throw 'PCR-E051' 'New-NetFirewallRule : There are no more endpoints available from the endpoint mapper.'
    if ($DryRun) { return }
    $fw = Get-Service MpsSvc -ErrorAction SilentlyContinue
    if ($fw -and $fw.Status -ne 'Running') { throw 'the Windows Firewall service is not running: fixed-IP mode needs it (the direct port is limited to the server by a firewall rule), so it was not turned on' }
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

# انتخاب‌هایی که با اجرای دوباره می‌مانند (settings.json) ← {direct_ssh, direct_rd, allow_from, allow_ctl, allow_extra, autostart_off, ip_probe, rd_override}.
# allow_ctl: آیا نشانیِ رایانه‌های مالک (کنترلرها) هم خودکار به فهرستِ مجازِ فایروالِ مسیرِ مستقیم می‌آید؛ allow_extra: همان نشانی‌هایی که سرور گفته (ویرگولی).
function Get-Settings {
    # پیش‌فرض: IP ثابت خاموش (۰)، شروعِ خودکار روشن
    $s = @{ direct_ssh = 0; direct_rd = 0; allow_from = ''; allow_ctl = $false; allow_extra = ''; autostart_off = $false; ip_probe = $null; rd_override = $null }
    $p = Join-Path $Root 'settings.json'
    if (Test-Path -LiteralPath $p) {
        try {
            $j = Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json
            $s.direct_ssh = [int]$j.direct_ssh; $s.direct_rd = [int]$j.direct_rd; $s.allow_from = [string]$j.allow_from
            $s.allow_ctl = $(if ($null -ne $j.allow_ctl) { [bool]$j.allow_ctl } else { ([string]$j.allow_from).Trim() -eq [string]$HostName }); $s.allow_extra = [string]$j.allow_extra
            $s.autostart_off = [bool]$j.autostart_off; $s.ip_probe = $j.ip_probe; $s.rd_override = $j.rd_override
        } catch {}
    }
    return $s
}

# آیا فهرستِ مجازِ مسیرِ مستقیم «پیش‌فرض» است (فقط نشانیِ سرور)؟ فقط آن‌وقت نشانیِ رایانه‌های مالک هم خودکار افزوده می‌شود؛ فهرستِ صریحِ کاربر (from=...) همان‌طور
# می‌ماند، و «از هر آدرس» (خالی) چیزی برای افزودن ندارد. گزینهٔ ctl=off آن را کاملاً خاموش می‌کند.
function Direct-Allow-Ctl($from) {
    if ($Opt['ctl'] -eq 'off') { return $false }
    $f = ([string]$from).Trim()
    if (-not $f) { return $false }
    return ($f -eq [string]$HostName)
}

# فهرستِ نشانی‌های مجازِ فایروالِ مسیرِ مستقیم (ویرگولی): allow_from + (اگر allow_ctl) allow_extra. خالی = از هر آدرس. ورودی: همان hashtable ِ Get-Settings.
function Direct-From($s) {
    $list = @(([string]$s.allow_from) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not $list.Count) { return '' }
    if ($s.allow_ctl -and $s.allow_extra) { foreach ($ip in (([string]$s.allow_extra) -split ',')) { $ip = $ip.Trim(); if ($ip -and ($list -notcontains $ip)) { $list += $ip } } }
    return ($list -join ',')
}

# آیا این متن یک نشانیِ IP ِ «درست» است؟ (IPv4 چهاربخشی با هر بخش ≤ ۲۵۵، یا IPv6)؛ هرچه از سرور بیاید پیش از رسیدن به فایروال با این سنجیده می‌شود.
function Test-IpText($t) {
    $t = ([string]$t).Trim()
    if ($t -match '^(\d{1,3}\.){3}\d{1,3}$') { return (@($t -split '\.' | Where-Object { [int]$_ -gt 255 }).Count -eq 0) }
    $o = $null
    return (($t -match '^[0-9a-fA-F:]{3,45}$') -and ($t.Split(':').Count -ge 3) -and [Net.IPAddress]::TryParse($t, [ref]$o))
}

# انتخاب‌ها را در settings.json می‌نویسد. ورودی: همان hashtable ِ Get-Settings.
function Save-Settings($s) {
    W-Text (Join-Path $Root 'settings.json') ($s | ConvertTo-Json -Compress -Depth 5) $Utf8
}

# سرورِ RustDesk که باید استفاده شود: همان که در فایل بود، یا (اگر سرور بعداً کلیدش را عوض کرد و گزارشِ سلامت آن را داد) مقدارِ تازه.
function Rd-Server {
    $o = (Get-Settings).rd_override
    if ($o -and $o.key) { return @{ host = [string]$o.host; port = [int]$o.port; relay = [int]$o.relay; key = [string]$o.key } }
    return @{ host = $RdHost; port = $RdPort; relay = $RdRelay; key = $RdKey }
}

# سلامتِ محلی: sshd روشن است؟ کارِ زمان‌بندی‌شدهٔ تونل هست؟ سرویسِ RustDesk روشن است؟ سلامت‌سنج هست؟ ← hashtable ِ بولی.
function Local-Health {
    $svc = Get-Service sshd -ErrorAction SilentlyContinue
    $task = $null; $htask = $null
    try { $task = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue } catch {}
    try { $htask = Get-ScheduledTask -TaskPath $TaskPath -TaskName $HealthTaskName -ErrorAction SilentlyContinue } catch {}
    $rd = Get-Service $RdService -ErrorAction SilentlyContinue
    return @{ sshd = ($svc -and $svc.Status -eq 'Running'); tunnel = [bool]$task; rustdesk = ($rd -and $rd.Status -eq 'Running'); agent = [bool]$htask }
}

# آیا چیزِ دیگری با نامِ مشابهِ یک سرورِ SSH روی این کامپیوتر نصب است؟ (برای هشدارِ PCR-E013) ← نامِ سرویس یا ''.
function Find-OtherSshServer {
    foreach ($n in @('BvSshServer', 'OpenSSHd', 'cygsshd', 'CopSSH', 'freesshd', 'sshd-cygwin', 'MobaSSH')) {
        if (Get-Service $n -ErrorAction SilentlyContinue) { return $n }
    }
    $w = Get-CimInstance Win32_Service -Filter "Name='sshd'" -ErrorAction SilentlyContinue
    if ($w -and $w.PathName -and ($w.PathName -notmatch 'OpenSSH')) { return ('sshd -> ' + $w.PathName) }
    return ''
}

# یک خط برای راهنما: حالتِ IP ثابت همین الان چیست (خاموش، یا روشن با پورت‌ها و نشانی‌های مجاز).
function Direct-Text {
    # (متن‌ها فارسی‌اند چون در راهنمای HTML می‌آیند)
    $s = Get-Settings
    if (-not $s.direct_ssh -and -not $s.direct_rd) { return 'حالتِ IP ثابت: خاموش. (تنها راهِ ورود، تونلِ رمزشده به سرور است؛ برای روشن کردن: PC-Remote-Setup.bat direct ssh=2222 rd=21118)' }
    $t = @()
    if ($s.direct_ssh) { $t += ('SSH روی پورتِ ' + $s.direct_ssh + ' (فقط با کلید)') }
    if ($s.direct_rd) { $t += ('RustDesk مستقیم روی پورتِ ' + $s.direct_rd) }
    $f = $(if ($s.allow_from) { ' · فقط از: ' + (Direct-From $s) + $(if ($s.allow_ctl) { ' (سرور + رایانه‌های مالک که سرور می‌شناسد؛ خودکار به‌روز می‌شود)' } else { '' }) } else { ' · از هر آدرس' })
    return ('حالتِ IP ثابت روشن: ' + ($t -join ' و ') + $f)
}

# ---------------------------------------------------------------- پیش‌بررسی‌ها (pre-flight) -----------------------------------
$script:Pre = New-Object System.Collections.Generic.List[object]       # نتیجهٔ بررسی‌های این دور
$script:PublicIp = ''                                                   # IP ِ عمومی که سرور دیده (از ping)
$script:ClockSkew = $null                                               # اختلافِ ساعتِ این کامپیوتر با سرور (ثانیه)

# نتیجهٔ یک بررسی را ثبت می‌کند و چاپ می‌کند: ok ⇒ یک خط؛ warn/fail ⇒ خطای فارسیِ کامل (Report-Error). ورودی: شناسه، سطح (ok|warn|fail)، کد، شرح.
function Pre-Result($id, $level, $code, $detail) {
    $r = [pscustomobject]@{ id = $id; level = $level; code = $code; detail = $detail }
    $script:Pre.Add($r)
    if ($level -eq 'ok') { Say ('[pre] ' + $id + ': OK   ' + $detail) }
    else { Say ('[pre] ' + $id + ': ' + $level.ToUpper() + '  ' + $code); [void](Report-Error $code $detail ('pre-flight: ' + $id)) }
    return $r
}

# بررسیِ ویندوز: ۶۴ بیتی (وگرنه PCR-E002 و توقف)، و نسخهٔ ≥ ۱۸۰۹ برای ویژگیِ OpenSSH (وگرنه PCR-E001 هشدار).
function Pre-Os {
    $os = $null
    try { $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop } catch { }
    $build = $(if ($os) { [int]$os.BuildNumber } else { [Environment]::OSVersion.Version.Build })
    $cap = $(if ($os) { [string]$os.Caption } else { [Environment]::OSVersion.VersionString })
    if ((Test-Inject 'PCR-E002') -or -not [Environment]::Is64BitOperatingSystem) { return (Pre-Result 'windows' 'fail' 'PCR-E002' ($cap + ' (32-bit)')) }
    if ((Test-Inject 'PCR-E001') -or $build -lt 17763) { return (Pre-Result 'windows' 'warn' 'PCR-E001' ($cap + ' build ' + $build)) }
    return (Pre-Result 'windows' 'ok' '' ($cap + ' build ' + $build + ', 64-bit'))
}

# بررسیِ نسخهٔ PowerShell: کمتر از ۵٫۱ ⇒ PCR-E003 (توقف).
function Pre-Ps {
    $v = $PSVersionTable.PSVersion
    if ((Test-Inject 'PCR-E003') -or ($v.Major -lt 5) -or ($v.Major -eq 5 -and $v.Minor -lt 1)) { return (Pre-Result 'powershell' 'fail' 'PCR-E003' ('PowerShell ' + $v)) }
    return (Pre-Result 'powershell' 'ok' '' ('PowerShell ' + $v))
}

# بررسیِ دسترسیِ مدیر (در dryrun سنجیده نمی‌شود): نبود ⇒ PCR-E004 (توقف).
function Pre-Admin {
    if ($DryRun -and -not (Test-Inject 'PCR-E004')) { return (Pre-Result 'administrator' 'ok' '' 'not checked in dry-run') }
    if ((Test-Inject 'PCR-E004') -or -not (Is-Admin)) { return (Pre-Result 'administrator' 'fail' 'PCR-E004' 'this run has no Administrator rights') }
    return (Pre-Result 'administrator' 'ok' '' 'Administrator')
}

# بررسیِ جای خالیِ دیسکِ ویندوز: کمتر از ۵۰۰ مگابایت ⇒ PCR-E005 (توقف).
function Pre-Disk {
    $free = $null
    try { $free = [int]((Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop).Free / 1MB) } catch { }
    if ((Test-Inject 'PCR-E005') -or ($null -ne $free -and $free -lt 500)) { return (Pre-Result 'disk' 'fail' 'PCR-E005' ('free: ' + $free + ' MB on ' + $env:SystemDrive)) }
    return (Pre-Result 'disk' 'ok' '' ('free: ' + $free + ' MB on ' + $env:SystemDrive))
}

# بررسیِ شبکه: اینترنت، DNS، رسیدن به SSH ِ سرور، و پورت‌های RustDesk ِ سرور (TCP). PCR_MOCK_NET=ok (آزمون) شبکه را واقعی نمی‌سنجد.
function Pre-Net {
    $mock = (Mock-Value 'NET' '') -eq 'ok'
    $inet = $true; $srv = $true; $dns = $true; $rdOk = $true
    if (-not $mock) {
        $inet = (Test-Tcp '1.1.1.1' 443 3000) -or (Test-Tcp '8.8.8.8' 53 3000) -or (Test-Tcp '9.9.9.9' 443 3000)
        $srv = Test-Tcp $HostName $SshPort 6000
        if ($inet) { $dns = Test-Dns 'github.com' }
        if ($srv) { foreach ($p in @(21115, 21116, 21117)) { if (-not (Test-Tcp $RdHost $p 4000)) { $rdOk = $false } } }
    }
    if (Test-Inject 'PCR-E007') { $inet = $false; $srv = $false }
    if (Test-Inject 'PCR-E009') { $srv = $false }
    if (Test-Inject 'PCR-E008') { $dns = $false }
    if (Test-Inject 'PCR-E010') { $rdOk = $false }
    if (-not $inet -and -not $srv) { [void](Pre-Result 'internet' 'fail' 'PCR-E007' 'neither the server nor 1.1.1.1 / 8.8.8.8 answered'); return }
    [void](Pre-Result 'internet' 'ok' '' 'the internet answers')
    if (-not $dns) { [void](Pre-Result 'dns' 'warn' 'PCR-E008' 'github.com does not resolve') } else { [void](Pre-Result 'dns' 'ok' '' 'names resolve') }
    if (-not $srv) { [void](Pre-Result 'server-ssh' 'fail' 'PCR-E009' ('no TCP answer from ' + $HostName + ':' + $SshPort)); return }
    [void](Pre-Result 'server-ssh' 'ok' '' ($HostName + ':' + $SshPort + ' answers'))
    if (-not $rdOk) { [void](Pre-Result 'rustdesk-ports' 'warn' 'PCR-E010' ('TCP 21115-21117 on ' + $RdHost + ' are not all reachable')) } else { [void](Pre-Result 'rustdesk-ports' 'ok' '' 'TCP 21115-21117 answer (UDP 21116 cannot be tested from here)') }
}

# بررسیِ سرور با «ping» (سبک): دعوتِ داخلِ فایل معتبر است؟ سرور جواب می‌دهد؟ ساعت چقدر فرق دارد؟ IP ِ عمومیِ ما چیست؟
# خطا ⇒ کدِ خطا از روی پیام (PCR-E021 منقضی، E023 کلید رد شد، E025 کلیدِ سرور عوض شد، E009 ...).
function Pre-Server {
    try {
        $r = Ask-Server 'ping' @{} 'auto'
        if (-not $r.ok) { [void](Pre-Result 'server' 'fail' (Err-Match ([string]$r.message) 'PCR-E021') ([string]$r.message)); return }
        $script:PublicIp = [string]$r.client_ip
        $skew = [int]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$r.server_time)
        if (Test-Inject 'PCR-E006') { $skew = 900 }
        $script:ClockSkew = $skew
        [void](Pre-Result 'server' 'ok' '' ('invitation accepted; this computer is seen as ' + $script:PublicIp))
        if ([Math]::Abs($skew) -gt 300) { [void](Pre-Result 'clock' 'warn' 'PCR-E006' ('the clock differs from the server by ' + $skew + ' s')) } else { [void](Pre-Result 'clock' 'ok' '' ('clock differs by ' + $skew + ' s')) }
    } catch {
        $m = $_.Exception.Message
        [void](Pre-Result 'server' 'fail' (Err-Match $m 'PCR-E009') $m)
    }
}

# بررسیِ آنتی‌ویروس: Windows Defender چیزی مربوط به PCRemote / RustDesk / OpenSSH را در دو روزِ گذشته گرفته؟ (PCR-E011 هشدار)؛ نامِ آنتی‌ویروس‌ها فقط اطلاع.
function Pre-Av {
    $hits = @()
    try { $hits = @(Get-MpThreatDetection -ErrorAction Stop | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddDays(-2) -and (($_.Resources -join ' ') -match 'PCRemote|rustdesk|OpenSSH|\\ssh\.exe|sshd') }) } catch { }
    $av = ''
    try { $av = (@(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop | ForEach-Object { $_.displayName }) -join ', ') } catch { }
    if ((Test-Inject 'PCR-E011') -or $hits.Count -gt 0) { [void](Pre-Result 'antivirus' 'warn' 'PCR-E011' ('Defender detections: ' + $hits.Count + '; products: ' + $av)); return }
    [void](Pre-Result 'antivirus' 'ok' '' ('no blocks seen; products: ' + $(if ($av) { $av } else { '(unknown)' })))
}

# بررسیِ پروکسی/VPN: پروکسیِ سیستم یا کارتِ شبکهٔ VPN فعال ⇒ PCR-E012 (هشدار).
function Pre-Proxy {
    $proxy = ''
    try { $ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop; if ($ie.ProxyEnable -eq 1) { $proxy = [string]$ie.ProxyServer } } catch { }
    $vpn = @()
    try { $vpn = @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' -and ($_.InterfaceDescription -match 'TAP-|TUN|WireGuard|OpenVPN|Wintun|VPN|Fortinet|AnyConnect|Hamachi|ZeroTier|NordLynx') } | ForEach-Object { $_.Name }) } catch { }
    if ((Test-Inject 'PCR-E012') -or $proxy -or $vpn.Count -gt 0) { [void](Pre-Result 'proxy-vpn' 'warn' 'PCR-E012' ('proxy: ' + $(if ($proxy) { $proxy } else { 'none' }) + '; VPN adapters: ' + ($vpn -join ', '))); return }
    [void](Pre-Result 'proxy-vpn' 'ok' '' 'no proxy, no VPN adapter')
}

# بررسیِ نصب‌های موجود/تداخل: سرورِ SSH ِ دیگر (PCR-E013)، برنامه‌ای که پورتِ ۲۲ را گرفته (PCR-E014)، فایروالِ ویندوز خاموش (PCR-E050)، و RustDesk ِ از پیش نصب (فقط اطلاع).
function Pre-Existing {
    $other = ''; try { $other = Find-OtherSshServer } catch { }
    if ((Test-Inject 'PCR-E013') -or $other) { [void](Pre-Result 'other-ssh-server' 'warn' 'PCR-E013' ('found: ' + $other)) } else { [void](Pre-Result 'other-ssh-server' 'ok' '' 'no other SSH server') }
    $owner = ''
    try {
        $c = Get-NetTCPConnection -LocalPort 22 -State Listen -ErrorAction Stop | Select-Object -First 1
        if ($c) { $pr = Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue; if ($pr -and $pr.ProcessName -notmatch '^sshd') { $owner = $pr.ProcessName + ' (pid ' + $pr.Id + ')' } }
    } catch { }
    if ((Test-Inject 'PCR-E014') -or $owner) { [void](Pre-Result 'port-22' 'warn' 'PCR-E014' ('port 22 is held by ' + $owner)) } else { [void](Pre-Result 'port-22' 'ok' '' 'port 22 is free or ours') }
    $fw = Get-Service MpsSvc -ErrorAction SilentlyContinue
    if ((Test-Inject 'PCR-E050') -or ($fw -and $fw.Status -ne 'Running')) { [void](Pre-Result 'firewall' 'warn' 'PCR-E050' 'the Windows Firewall service is not running') } else { [void](Pre-Result 'firewall' 'ok' '' 'Windows Firewall service is running') }
    if (Test-Path -LiteralPath $RdPath) { Say '[pre] rustdesk: already installed - kept; only its server settings are pointed at ours (the old RustDesk2.toml is backed up once)' }
}

# همهٔ پیش‌بررسی‌ها را پشتِ هم اجرا می‌کند. اگر چیزی «fail» شد: برای هر کدام پیشنهادِ «درستش کن / دوباره» (Decide-Action) و دورِ بعد (تا ۳ دور).
# برمی‌گرداند $true اگر می‌شود ادامه داد (هشدارها مانع نیستند).
function Run-Preflight {
    Say '[0/9] checking this computer before installing anything ...'
    for ($round = 1; $round -le 3; $round++) {
        $script:Pre.Clear(); $script:Errors.Clear()
        [void](Pre-Os); [void](Pre-Ps); [void](Pre-Admin); [void](Pre-Disk); Pre-Net; Pre-Server; Pre-Av; Pre-Proxy; Pre-Existing
        foreach ($w in @($script:Pre | Where-Object { $_.level -eq 'warn' })) {          # هشدارِ دارای تعمیرِ «خودکار» (ساعت، DNS) بی‌پرسش درست می‌شود
            $o = $script:Errors | Where-Object { $_.code -eq $w.code } | Select-Object -First 1
            if ($o -and $o.auto -and $o.fix) { [void](Apply-Fix $o) }
        }
        $fails = @($script:Pre | Where-Object { $_.level -eq 'fail' })
        if ($fails.Count -eq 0) { return $true }
        $again = $false
        foreach ($f in $fails) {
            $o = $script:Errors | Where-Object { $_.code -eq $f.code } | Select-Object -First 1
            if (-not $o) { continue }
            $act = Decide-Action $o $true
            if ($act -eq 'fix') { [void](Apply-Fix $o); $again = $true }
            elseif ($act -eq 'retry') { $again = $true }
        }
        if (-not $again) { return $false }
    }
    return $false
}

# ---------------------------------------------------------------- گفتگو با سرور ---------------------------------------------
# آیا کانالِ «کامپیوتر» (کلیدِ تونل + node.json) آماده است؟ (بعد از ثبت، بی‌نیاز از دعوت)
function Node-Channel-Ready {
    return ((Test-Path -LiteralPath (Join-Path $Root 'tunnel_key')) -and [bool](Node-Info))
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

# کلیدِ دعوت (که داخلِ همین فایل است) را فقط تا وقتی درخواست به سرور لازم است روی دیسک می‌گذارد/برمی‌دارد. برمی‌گرداند آیا الان ساخته شد.
function Use-InviteKey($on) {
    # کلیدِ دعوت فقط تا وقتی درخواستی به سرور لازم دارد روی دیسک است؛ Lock-Down = فقط Administrators + SYSTEM
    $ek = Join-Path $Root 'enroll_key'
    if ($on) {
        if (Test-Path -LiteralPath $ek) { return $false }
        if (-not $EnrollKeyB64) { throw 'this setup file has expired (it holds no invitation any more) - ask for a new one' }
        W-Bytes $ek ([Convert]::FromBase64String($EnrollKeyB64))
        Lock-Down $ek
        return $true
    }
    Rm-It $ek
}

# آرگومان‌های ssh برای یک درخواست به سرور: کانالِ دعوت (enroll_key) یا کانالِ کامپیوتر (tunnel_key)، known_hosts ِ سنجاق‌شده، کاربرِ pcenroll.
function Ssh-Args($request, $channel) {
    $key = $(if ($channel -eq 'node') { Join-Path $Root 'tunnel_key' } else { Join-Path $Root 'enroll_key' })
    return ('-i "{0}" -p {4} -o BatchMode=yes -o ConnectTimeout=20 -o ServerAliveInterval=15 -o ServerAliveCountMax=8 -o StrictHostKeyChecking=yes -o "UserKnownHostsFile={1}" {5}@{2} {3}' -f `
            $key, (Join-Path $Root 'known_hosts'), $HostName, $request, $SshPort, $EnrollUser)
}

# در dryrun: جوابِ ساختگیِ سرور تا همهٔ مرحله‌ها قابلِ پیمایش باشند (probe بر پایهٔ PCR_MOCK_PROBE).
function Dry-Reply($request) {
    # (فقط برای dryrun)
    switch ($request) {
        'enroll' { return [pscustomobject]@{ ok = $true; name = 'dryrun-pc'; port = 22399; host = $HostName; tunnel_user = 'pcremote';
                   admin_pubkey = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUN';
                   ctl_pubkeys = @('ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUN pc-remote-ctl:dryrun');
                   client_ip = '203.0.113.7'; rd = [pscustomobject]@{ rd_key = $RdKey };
                   replaced = [bool](Test-Inject 'PCR-E042'); replaced_key = $true; old_key_lines = 1; previous = '2026-11-13 09:00:00' } }
        'diag'   { return [pscustomobject]@{ ok = $true; stored = 'diag-dryrun.json' } }
        'gui'    { return [pscustomobject]@{ ok = $true; online = $true; id = 'dry' } }
        'direct' { return [pscustomobject]@{ ok = $true; host = '203.0.113.7' } }
        'ping'   { return [pscustomobject]@{ ok = $true; server_time = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); client_ip = (Mock-Value 'PUBLIC_IP' '203.0.113.7'); agent_latest = $AgentVersion } }
        'check'  {
            # آزمون: PCR_MOCK_CHECK = ok (پیش‌فرض) | down (تونل بالا نیست) | login-auth | login-timeout (تونل بالا ولی ورودِ مدیر شکست خورد)
            switch (Mock-Value 'CHECK' 'ok') {
                'down'          { return [pscustomobject]@{ ok = $false; message = 'the tunnel is not up yet' } }
                'login-auth'    { return [pscustomobject]@{ ok = $false; message = 'login through the tunnel failed: admin@127.0.0.1: Permission denied (publickey).' } }
                'login-timeout' { return [pscustomobject]@{ ok = $false; message = 'login through the tunnel failed: ssh: connect to host 127.0.0.1 port 22302: Connection timed out' } }
                default         { return [pscustomobject]@{ ok = $true; message = 'SSH-2.0-dry'; server_time = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() } }
            }
        }
        'probe'  { return [pscustomobject]@{ ok = $true; reachable = ((Mock-Value 'PROBE' 'blocked') -eq 'reachable'); ip = '203.0.113.7'; port = 2222 } }
        'health' { return [pscustomobject]@{ ok = $true; server_time = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); tunnel_up = $true; rd_online = $true;
                   ctl_pubkeys = @('ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUN pc-remote-ctl:dryrun'); client_ip = '203.0.113.7';
                   direct_allow = @('198.51.100.7', 'not-an-ip', '999.1.1.1'); agent_latest = (Mock-Value 'AGENT_LATEST' $AgentVersion); agent_sha256 = ('0' * 64) } }
        default  { return [pscustomobject]@{ ok = $true; message = 'dry-run' } }
    }
}

# یک درخواستِ JSON (enroll / ping / check / gui / direct / probe / health / diag) را از راهِ ssh به سرور می‌فرستد و جوابِ JSON را برمی‌گرداند.
# $channel: invite (کلیدِ دعوت) | node (کلیدِ تونلِ خودِ کامپیوتر؛ بعد از ثبت) | auto. تا ۳ بار با backoff دوباره می‌کند مگر خطا «بی‌فایده برای تکرار»
# باشد (کلید رد شد / کلیدِ سرور عوض شد / دعوت منقضی). ok=false از طرفِ سرور خطا نیست؛ فراخوان خودش می‌سنجد. در dryrun جوابِ ساختگی.
function Ask-Server($request, $body, $channel) {
    if (-not $channel) { $channel = 'invite' }
    if ($channel -eq 'auto') { $channel = $(if (Node-Channel-Ready) { 'node' } else { 'invite' }) }
    Inject-Throw 'PCR-E009' ('ssh: connect to host ' + $HostName + ' port ' + $SshPort + ': Connection timed out')
    Inject-Throw 'PCR-E025' 'WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!'
    Inject-Throw 'PCR-E023' 'pcenroll@server: Permission denied (publickey).'
    if ((Test-Inject 'PCR-E021') -and $channel -eq 'invite') { return [pscustomobject]@{ ok = $false; message = 'this setup file has expired - ask for a new one' } }
    if ((Test-Inject 'PCR-E022') -and $request -eq 'enroll') { return [pscustomobject]@{ ok = $false; message = "a computer named 'x' is already registered (with another host key)" } }
    if ($DryRun) {
        $shown = ($body | ConvertTo-Json -Compress -Depth 6) -replace '"(tunnel_pubkey|rd_password|log)":"[^"]*"', '"$1":"..."'
        if ($shown.Length -gt 200) { $shown = $shown.Substring(0, 200) + '...' }
        Dry ('ask the server (' + $channel + ' channel, ssh ' + $EnrollUser + '@' + $HostName + ':' + $SshPort + '): ' + $request + ' ' + $shown)
        return (Dry-Reply $request)
    }
    $ssh = Find-Tool 'ssh.exe'
    if (-not $ssh) { throw 'ssh.exe was not found on this Windows (OpenSSH client): Settings > Apps > Optional features > add "OpenSSH Client"' }
    $json = ($body | ConvertTo-Json -Compress -Depth 6)
    return (Invoke-Retry ('ask the server (' + $request + ')') {
        $in = Join-Path $Root 'request.json'
        [IO.File]::WriteAllText($in, $json, $Utf8)
        $madeKey = $false
        if ($channel -eq 'invite') { $madeKey = Use-InviteKey $true }
        try { $r = Run-Native $ssh (Ssh-Args $request $channel) $in 120 }
        finally { Remove-Item -LiteralPath $in -Force -ErrorAction SilentlyContinue; if ($madeKey) { Use-InviteKey $false } }
        $line = $r.Out -split "`n" | Where-Object { $_.Trim().StartsWith('{') } | Select-Object -Last 1
        if (-not $line) { throw ('the server did not answer: ' + ($r.Err + ' ' + $r.Out).Trim()) }
        return ($line | ConvertFrom-Json)
    } 3 2 'HOST IDENTIFICATION|Permission denied|UNPROTECTED PRIVATE KEY|has expired')
}

# یک فایلِ دودویی (openssh-zip / rustdesk-exe / agent-ps1 / setup-bat) را از همان کانالِ SSH می‌گیرد و در $dest می‌ریزد (تا ۳ بار با backoff؛ خالی/کوچک = شکست؛ هر تلاش
# حداکثر $timeoutSec ثانیه، پیش‌فرض ۶۰۰). در dryrun فقط چاپ.
function Fetch-FromServer($request, $dest, $channel, $timeoutSec) {
    # خروجیِ ssh (stdout) مستقیم در فایل ریخته می‌شود
    if (-not $timeoutSec) { $timeoutSec = 600 }
    if (-not $channel) { $channel = 'auto' }
    if ($channel -eq 'auto') { $channel = $(if (Node-Channel-Ready) { 'node' } else { 'invite' }) }
    $ssh = Find-Tool 'ssh.exe'
    if (-not $ssh -and -not $DryRun) { throw 'ssh.exe was not found on this Windows (OpenSSH client): Settings > Apps > Optional features > add "OpenSSH Client"' }
    if ($DryRun) { Dry ('fetch ' + $request + ' from the server (' + $channel + ' channel) into ' + $dest); return }
    Invoke-Retry ('fetch ' + $request) {
        $madeKey = $false
        if ($channel -eq 'invite') { $madeKey = Use-InviteKey $true }
        try {
            # مهلت (v2.2): روی خطِ پرتلفات یک ssh ِ گیرکرده تا ۱۵ دقیقه (مهلتِ کارِ سلامت‌سنج) کلِ عامل را معطل می‌کرد؛ حالا پس از $timeoutSec ثانیه بسته و دوباره تلاش می‌شود
            $fp = Start-Process -FilePath $ssh -ArgumentList (Ssh-Args $request $channel) -NoNewWindow -PassThru -RedirectStandardOutput $dest -RedirectStandardError ($dest + '.err')
            $null = $fp.Handle
            if (-not $fp.WaitForExit([int]$timeoutSec * 1000)) { try { $fp.Kill() } catch { }; throw ('the server did not finish sending ' + $request + ' within ' + $timeoutSec + ' s (the line is slow or lossy)') }
        }
        finally { if ($madeKey) { Use-InviteKey $false } }
        $err = ''; if (Test-Path -LiteralPath ($dest + '.err')) { $err = [IO.File]::ReadAllText($dest + '.err') }
        Remove-Item -LiteralPath ($dest + '.err') -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $dest) -or (Get-Item -LiteralPath $dest).Length -lt 1000) { throw ('the server did not send the file ' + $request + ': ' + $err.Trim()) }
    } 3 3 'HOST IDENTIFICATION|Permission denied|UNPROTECTED PRIVATE KEY|has expired' | Out-Null
}

# ---------------------------------------------------------------- مرحله‌ها: OpenSSH و تونل ----------------------------------------
# مرحلهٔ ۱: سرور OpenSSH نصب باشد (ویژگیِ ویندوز، و اگر نشد بستهٔ گرفته‌شده از سرور با SHA-256 ِ سنجیده)؛ سرویس خودکار و روشن شود.
function Ensure-Sshd {
    Inject-Throw 'UNKNOWN' 'unexpected failure 0x80004005 in a place nobody planned for'
    Inject-Throw 'PCR-E015' 'ssh.exe was not found on this Windows (OpenSSH client)'
    Inject-Throw 'PCR-E016' 'the OpenSSH server could not be installed'
    Inject-Throw 'PCR-E017' 'the OpenSSH package from the server is damaged'
    Inject-Throw 'PCR-E019' 'sshd did not write C:\ProgramData\ssh\sshd_config'
    if (Get-Service sshd -ErrorAction SilentlyContinue) {
        Say '[1/9] OpenSSH server: already installed'
    } elseif ($DryRun) {
        Say '[1/9] OpenSSH server: not installed'
        Dry 'add the Windows feature OpenSSH.Server (or, if Windows cannot, unpack the package fetched from the server into Program Files\OpenSSH)'
        return
    } else {
        Say '[1/9] OpenSSH server: adding the Windows feature (may take a few minutes) ...'
        try { $null = Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' -ErrorAction Stop }
        catch { Say ('    Windows could not add it: ' + $_.Exception.Message) }
        if (-not (Get-Service sshd -ErrorAction SilentlyContinue)) {
            Say '    taking the copy from the server instead ...'
            $zip = Join-Path $Root 'OpenSSH-Win64.zip'
            Fetch-FromServer 'openssh-zip' $zip
            if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $ZipSha.ToUpper()) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue; throw 'the OpenSSH package from the server is damaged' }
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

# آنچه Configure-Sshd عوض می‌کند و «remove» باید برگرداند را — فقط بارِ اول — در ssh-prior.json می‌نویسد: مقدارِ قبلیِ HKLM:\SOFTWARE\OpenSSH\DefaultShell (بود یا نه، و چه بود) و آیا
# قاعدهٔ پیش‌فرضِ OpenSSH-Server-In-TCP روشن بود. (نصبِ قدیمیِ ۲.۱ که این فایل را نساخته بود: همان مقدارِ فعلی ثبت می‌شود؛ remove آن را همان‌طور می‌گذارد.)
function Save-SshPrior {
    $f = Join-Path $Root 'ssh-prior.json'
    if ($DryRun) { Dry ('remember the current OpenSSH DefaultShell and the state of the rule OpenSSH-Server-In-TCP in ' + $f + ' (first time only), so that "remove" can put them back'); return }
    if (Test-Path -LiteralPath $f) { return }
    $had = $false; $val = ''
    try { $v = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -ErrorAction Stop).DefaultShell; $had = $true; $val = [string]$v } catch { }
    $fwEn = $null
    try { $r = Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction Stop; $fwEn = ([string]$r.Enabled -eq 'True') } catch { }
    W-Text $f (@{ had_default_shell = $had; default_shell = $val; openssh_rule_was_enabled = $fwEn; at = (Get-Date).ToString('s') } | ConvertTo-Json -Compress) $Utf8
}

# مرحلهٔ ۲: sshd_config را می‌نویسد و می‌سنجد (sshd -t)، پوستهٔ پیش‌فرض را PowerShell می‌کند (در ssh-prior.json یادداشت می‌شود و در خلاصه/راهنما گفته می‌شود)،
# قاعدهٔ پورتِ ۲۲ را غیرفعال می‌کند و sshd را دوباره راه می‌اندازد.
function Configure-Sshd($directPort) {
    Inject-Throw 'PCR-E018' 'sshd_config check failed: /ProgramData/ssh/sshd_config line 3: Bad configuration option'
    if ($directPort -gt 0) { Say ('[2/9] OpenSSH server: 127.0.0.1 + the fixed-IP port ' + $directPort + ', keys only') }
    else { Say '[2/9] OpenSSH server: only on 127.0.0.1 of this computer, keys only' }
    if ($DryRun) {
        Dry ('back up ' + $SshdConfig + ' once (.before-pc-remote)')
        Dry ('rewrite ' + $SshdConfig + ': our block first -> ListenAddress 127.0.0.1' + $(if ($directPort -gt 0) { ', ListenAddress 0.0.0.0:' + $directPort } else { '' }) + ', no passwords')
        Save-SshPrior
        Dry 'registry HKLM:\SOFTWARE\OpenSSH DefaultShell = PowerShell (so remote commands are PowerShell, not cmd.exe)'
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
        $r = Run-Native $sshd ('-t -f "{0}"' -f $SshdConfig) $null 30
        if ($r.Code -ne 0) { throw ('sshd_config check failed: ' + $r.Err + $r.Out) }
    }
    Save-SshPrior
    New-Item -Path 'HKLM:\SOFTWARE\OpenSSH' -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -PropertyType String -Force `
        -Value (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') | Out-Null
    # چیزی بیرونِ این کامپیوتر گوش نمی‌دهد (مگر حالتِ IP ثابت که قاعدهٔ خودش را دارد)، پس قاعدهٔ پیش‌فرضِ پورتِ ۲۲ لازم نیست
    try { Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue | Disable-NetFirewallRule -ErrorAction SilentlyContinue } catch { Log 'WARN' ('could not disable the stock OpenSSH firewall rule: ' + $_.Exception.Message) }
    Restart-Service sshd -Force
}

# عکسِ Configured-Text: بلوکِ ما را برمی‌دارد و ListenAddress های «#PCR# »دار را به حالتِ اول برمی‌گرداند؛ بقیهٔ خطوط (ویرایش‌های خودِ مالک) دست‌نخورده می‌ماند.
# برای «remove» تا sshd_config ِ این کامپیوتر به حالتِ پیش از PC Remote برگردد. خالص: ورودی آرایهٔ خطوط، خروجی متن.
function Unconfigured-Text($lines) {
    $keep = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($ln in $lines) {
        $t = $ln.Trim()
        if ($t -eq $BlockBegin) { $skip = $true; continue }
        if ($skip) { if ($t -eq $BlockEnd) { $skip = $false }; continue }
        if ($ln.StartsWith('#PCR# ')) { $ln = $ln.Substring(6) }
        $keep.Add($ln)
    }
    return ((@($keep)) -join "`n") + "`n"
}

# نسخهٔ قالبِ tunnel.cmd (در خطِ «rem» ِ دوم نوشته می‌شود؛ عاملِ تازه اگر tunnel.cmd ِ روی کامپیوتر این نسخه را نداشت آن را بازنویسی می‌کند).
$TunnelCmdVersion = '2.2'

# متنِ tunnel.cmd: حلقه‌ای که ssh -N -R را دائم بالا نگه می‌دارد (لاگِ چرخشی، ۱۶ ثانیه صبر بینِ تلاش‌ها).
# v2.2: خطِ خانگیِ پرتلفات (≈۳۵٪ گمشدنِ بسته) نشست را با «Timeout, server ... not responding» می‌کشت؛ پس ServerAliveInterval=20 × CountMax=15 (۵ دقیقه) + TCPKeepAlive.
# ورودی: مسیرِ ssh.exe و {host, port, tunnel_user}. خروجی: متنِ فایل (CRLF).
function Tunnel-Cmd($ssh, $info) {
    # به‌جای `timeout` از `ping` استفاده شده: timeout.exe کنسول می‌خواهد و کارِ SYSTEM کنسول ندارد
    $lines = @(
        '@echo off',
        ('rem PC Remote tunnel (script v{0}) - written by PC-Remote-Setup.bat; run by the task \PCRemote\PC Remote tunnel (SYSTEM)' -f $TunnelCmdVersion),
        'setlocal',
        'set "D=%~dp0"',
        ':loop',
        'if exist "%D%tunnel.log" for %%A in ("%D%tunnel.log") do if %%~zA GTR 1000000 move /y "%D%tunnel.log" "%D%tunnel.prev.log" >nul',
        ('echo [%date% %time%] connecting to {0}>>"%D%tunnel.log"' -f $info.host),
        ('"{0}" -N -T -p {4} -o ExitOnForwardFailure=yes -o ServerAliveInterval=20 -o ServerAliveCountMax=15 -o TCPKeepAlive=yes -o ConnectTimeout=20 -o BatchMode=yes -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=%D%known_hosts" -i "%D%tunnel_key" -R 127.0.0.1:{1}:127.0.0.1:22 {2}@{3} >>"%D%tunnel.log" 2>&1' -f $ssh, $info.port, $info.tunnel_user, $info.host, $SshPort),
        'ping -n 16 127.0.0.1 >nul',
        'goto loop'
    )
    return ($lines -join "`r`n") + "`r`n"
}

# کارِ زمان‌بندی‌شدهٔ تونل (SYSTEM؛ هنگامِ روشن شدنِ ویندوز + هر ۵ دقیقه، یک نمونه) را می‌سازد/جایگزین می‌کند و شروع می‌کند.
# ورودی: نامِ ثبت و پورت و ... از node.json (اگر $info داده نشد). در dryrun فقط چاپ.
function Register-TunnelTask {
    Inject-Throw 'PCR-E027' 'Register-ScheduledTask : The scheduled task could not be registered (Task Scheduler service)'
    if ($DryRun) {
        Dry ('stop the old task, then register the SYSTEM task ' + $TaskPath + $TaskName + ' (at start-up + every 5 minutes) running ' + (Join-Path $Root 'tunnel.cmd') + ' and start it')
        return
    }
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

# آیا این خطِ فرمانِ یک ssh.exe همان تونلِ «PC Remote» است؟ فقط وقتی: کلیدِ تونلِ ما (مسیرِ دقیقِ tunnel_key) با `-i` داده شده و یک `-R` دارد.
# (v2.2: قبلاً هر ssh.exe ای که «PCRemote» در خطِ فرمانش بود کشته می‌شد؛ تونلِ پشتیبانِ خودِ مالک و نشست‌های دستیِ او هم می‌مُردند.) خالص و بی‌اثر.
function Test-TunnelCmdline($cmd, $keyPath) {
    $c = [string]$cmd
    if (-not $c -or -not $keyPath) { return $false }
    $k = [regex]::Escape([string]$keyPath)
    return (($c -match ('(?i)(^|\s)-i\s+"?' + $k + '"?(\s|$)')) -and ($c -match '(^|\s)-R\s'))
}

# پردازه‌های ssh.exe ِ «خودِ تونلِ PC Remote» (Win32_Process با کلیدِ تونلِ ما). هیچ ssh.exe ِ دیگری برنمی‌گردد. خطا ⇒ آرایهٔ خالی.
function Get-TunnelProcs {
    $key = Join-Path $Root 'tunnel_key'
    try { $all = @(Get-CimInstance Win32_Process -Filter "Name='ssh.exe'" -ErrorAction Stop) } catch { return @() }
    return @($all | Where-Object { Test-TunnelCmdline $_.CommandLine $key })
}

# مشخصاتِ پردازه‌های تونل: [{pid, age (ثانیه از شروع)، established (آیا یک اتصالِ TCP برقرار دارد؛ $null = نامعلوم)}].
function Get-TunnelProcInfo {
    $out = @()
    if ($DryRun -or $env:PCR_TEST -eq '1') {         # آزمون: PCR_MOCK_PROCS = «تعداد:سن‌به‌ثانیه:برقرار(true|false)» مثلِ 1:600:true؛ بدونِ آن در dryrun هیچ پردازه‌ای نیست
        $m = [string](Mock-Value 'PROCS' '')
        if ($m -match '^(\d+):(\d+):(true|false)$') { for ($i = 0; $i -lt [int]$Matches[1]; $i++) { $out += [pscustomobject]@{ pid = (1000 + $i); age = [int]$Matches[2]; established = ($Matches[3] -eq 'true') } } }
        return $out
    }
    foreach ($p in (Get-TunnelProcs)) {
        $age = $null; try { $age = [int]((Get-Date) - $p.CreationDate).TotalSeconds } catch { }
        $est = $null; try { $est = (@(Get-NetTCPConnection -OwningProcess $p.ProcessId -State Established -ErrorAction SilentlyContinue).Count -gt 0) } catch { }
        $out += [pscustomobject]@{ pid = [int]$p.ProcessId; age = $age; established = $est }
    }
    return $out
}

# فقط پردازه‌های ssh ِ تونلِ خودِ PC Remote را می‌بندد (برمی‌گرداند چند تا). حلقهٔ tunnel.cmd بعد از ۱۶ ثانیه خودش دوباره وصل می‌کند.
function Stop-TunnelProcs {
    $n = 0
    foreach ($p in (Get-TunnelProcs)) { try { Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop; $n++ } catch { } }
    return $n
}

# تونل را از نو راه می‌اندازد: فقط ssh ِ خودِ تونلِ PC Remote بسته می‌شود (نه هیچ ssh ِ دیگری) و کارِ زمان‌بندی‌شده دوباره شروع می‌شود.
function Restart-Tunnel {
    if ($DryRun) { Dry 'end ONLY the ssh process(es) of the PC Remote tunnel (their command line holds our tunnel key; no other ssh.exe) and start the task again'; return }
    [void](Stop-TunnelProcs)
    Start-Sleep -Seconds 2
    Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
}

# فایلِ وضعیتِ تونل (tunnel-state.json): {stuck_runs, restarts, last_restart, last_ok} برای «صبر با backoff»؛ نبود/خراب ⇒ صفرها.
function Tunnel-State-Load {
    $s = @{ stuck_runs = 0; restarts = 0; last_restart = 0; last_ok = 0 }
    $f = Join-Path $Root 'tunnel-state.json'
    if (Test-Path -LiteralPath $f) {
        try { $j = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($k in @($s.Keys)) { if ($null -ne $j.$k) { $s[$k] = [long]$j.$k } } } catch { }
    }
    return $s
}

# وضعِ تونل را می‌نویسد (در dryrun فقط چاپ).
function Tunnel-State-Save($st) {
    W-Text (Join-Path $Root 'tunnel-state.json') ($st | ConvertTo-Json -Compress) $Utf8
}

# فاصلهٔ لازم (ثانیه) پیش از دوباره‌راه‌اندازیِ بعدیِ تونل: بعد از ۰ بار ⇒ ۰؛ بعد از ۱، ۲، ۳ و ۴+ بار ⇒ ۶۰۰، ۱۲۰۰، ۲۴۰۰، ۳۶۰۰ (حداکثر ۶۰ دقیقه). با هر «سالم»ی صفر می‌شود.
function Tunnel-Backoff-Sec($restarts) {
    if ([int]$restarts -le 0) { return 0 }
    return [int][Math]::Min(3600, 600 * [Math]::Pow(2, [int]$restarts - 1))
}

# خطوطِ tunnel.log از «آخرین» خطِ «connecting to» به بعد (v2.2): خطوطِ قدیمیِ نشست‌های پیشین هرگز شمرده نمی‌شوند. اگر نشانه‌ای نبود همهٔ خطوط. خالص.
function Tunnel-LogSegment($lines) {
    $arr = @($lines | ForEach-Object { [string]$_ })
    $idx = -1
    for ($i = 0; $i -lt $arr.Count; $i++) { if ($arr[$i] -match 'connecting to ') { $idx = $i } }
    if ($idx -lt 0) { return $arr }
    if ($idx + 1 -ge $arr.Count) { return @() }
    return @($arr[($idx + 1)..($arr.Count - 1)])
}

# حالتِ نشستِ فعلیِ تونل از روی خطوطِ آن (خروجیِ Tunnel-LogSegment): @{state; code; text}.
#   quiet = هیچ خطی (ssh ِ -N سالم هیچ چیز نمی‌نویسد)، error = رد شدنِ کلید/کلیدِ سرور/دسترسیِ کلید (E023/E025/E028)، port-held = E024،
#   ended = نشست تمام شد/وصل نشد (Timeout, server ... not responding، Connection closed/timed out ...؛ حلقه خودش دوباره وصل می‌کند). خالص.
function Tunnel-LogState($segment) {
    $text = ((@($segment) | Where-Object { $_ -and ([string]$_).Trim() }) -join "`n")
    if (-not $text) { return @{ state = 'quiet'; code = ''; text = '' } }
    $code = Err-Match $text ''
    if ($code -in @('PCR-E023', 'PCR-E025', 'PCR-E028')) { return @{ state = 'error'; code = $code; text = $text } }
    if ($code -eq 'PCR-E024') { return @{ state = 'port-held'; code = $code; text = $text } }
    if (($code -eq 'PCR-E009') -or ($text -match 'Timeout, server .* not responding|client_loop|packet_write_wait|Broken pipe|Killed by signal|Network is unreachable|Could not resolve hostname')) { return @{ state = 'ended'; code = 'PCR-E009'; text = $text } }
    return @{ state = 'quiet'; code = ''; text = $text }
}

# چرا تونل بالا نیامده؟ ← @{code; detail; state}: فقط خطوطِ tunnel.log **بعد از آخرین «connecting»** خوانده می‌شود (v2.2: خطوطِ کهنه PCR-E024 ِ دروغ می‌دادند و تونلِ سالم
# هر ۵ دقیقه دوباره راه‌اندازی می‌شد). در آزمون با تزریقِ E023/E024/E025/E028 همان کد را با پیامِ نمونه می‌دهد.
function Tunnel-Diagnose {
    $samples = @{ 'PCR-E023' = 'pcremote@server: Permission denied (publickey).'; 'PCR-E024' = 'Error: remote port forwarding failed for listen port 22301';
                  'PCR-E025' = 'WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!'; 'PCR-E028' = 'Load key: UNPROTECTED PRIVATE KEY FILE! Permissions are too open' }
    foreach ($c in $samples.Keys) { if (Test-Inject $c) { return @{ code = $c; detail = $samples[$c]; state = $(if ($c -eq 'PCR-E024') { 'port-held' } else { 'error' }) } } }
    $seg = Tunnel-LogSegment ((Tail-File (Join-Path $Root 'tunnel.log') 80) -split "`n")
    $st = Tunnel-LogState $seg
    return @{ code = $st.code; detail = $st.text; state = $st.state }
}

# تصمیمِ عامل دربارهٔ تونل (خالص؛ آزمونِ واحد دارد). ورودی $in: server_ok (ping به سرور جواب داد)، check_ok، check_msg، procs (تعدادِ ssh ِ خودمان)،
# proc_age (ثانیه از شروعِ جوان‌ترین)، established ($true/$false/$null)، log_state و log_code (Tunnel-LogState)، now (epoch). $st: stuck_runs، restarts، last_restart.
# خروجی: @{kind; action; code; note; state}.
#   kind: healthy | line-down (خط/سرور در دسترس نیست: چیزی برای تعمیر نیست) | login (تونل بالاست ولی ورودِ مدیر نه) | no-process | error (کلید/دسترسی؛ تعمیرِ خودش) |
#         port-held | session-ended | connecting | stuck (ssh هست و جوان نیست و اتصال دارد ولی سرور نمی‌رسد)
#   action: none | start-task | restart-own (فقط ssh ِ خودمان؛ با backoff) | fix-code
# «تونلِ سالمِ جاری هرگز دوباره راه‌اندازی نمی‌شود»: restart-own فقط برای kind=stuck، بعد از دو بررسیِ پیاپی، و با فاصلهٔ ۱۰/۲۰/۴۰/۶۰ دقیقه.
function Tunnel-Plan($in, $st) {
    $new = @{ stuck_runs = [long]$st.stuck_runs; restarts = [long]$st.restarts; last_restart = [long]$st.last_restart; last_ok = [long]$st.last_ok }
    $r = @{ kind = ''; action = 'none'; code = ''; note = ''; state = $new }
    if ($in.check_ok) { $new.stuck_runs = 0; $new.restarts = 0; $new.last_ok = [long]$in.now; $r.kind = 'healthy'; return $r }
    if (-not $in.server_ok) {
        $new.stuck_runs = 0; $r.kind = 'line-down'; $r.code = 'PCR-E009'
        $r.note = 'the line to the server is down (no answer from the server at all): nothing to repair on this computer; the tunnel reconnects by itself when the line is back'
        if ([int]$in.procs -eq 0) { $r.action = 'start-task' }
        return $r
    }
    if ([string]$in.check_msg -match 'login through the tunnel failed') { $new.stuck_runs = 0; $r.kind = 'login'; $r.code = 'PCR-E026'; $r.note = [string]$in.check_msg; return $r }
    if ([int]$in.procs -eq 0) { $new.stuck_runs = 0; $r.kind = 'no-process'; $r.action = 'start-task'; $r.code = 'PCR-E029'; $r.note = 'the tunnel process is not running: the task is started'; return $r }
    if ($in.log_state -eq 'error') { $new.stuck_runs = 0; $r.kind = 'error'; $r.action = 'fix-code'; $r.code = [string]$in.log_code; $r.note = 'the tunnel log shows ' + $in.log_code; return $r }
    if ($in.log_state -eq 'port-held') { $new.stuck_runs = 0; $r.kind = 'port-held'; $r.code = 'PCR-E024'; $r.note = 'the server still holds the previous session of this computer; it is cleared by the server and the tunnel retries by itself'; return $r }
    if ($in.log_state -eq 'ended') { $new.stuck_runs = 0; $r.kind = 'session-ended'; $r.code = 'PCR-E029'; $r.note = 'the tunnel session ended (lossy line); the loop reconnects by itself within about 16 seconds'; return $r }
    if (($null -ne $in.proc_age -and [int]$in.proc_age -lt 180) -or ($in.established -eq $false)) { $new.stuck_runs = 0; $r.kind = 'connecting'; $r.code = 'PCR-E029'; $r.note = 'the tunnel process is still connecting'; return $r }
    $new.stuck_runs++
    $r.kind = 'stuck'; $r.code = 'PCR-E029'
    $r.note = 'the tunnel process is running but the server cannot reach this computer through it (check ' + $new.stuck_runs + ')'
    if ($new.stuck_runs -ge 2) {
        $need = Tunnel-Backoff-Sec $new.restarts
        $since = [long]$in.now - [long]$new.last_restart
        if ($since -ge $need) {
            $r.action = 'restart-own'; $new.restarts++; $new.last_restart = [long]$in.now; $new.stuck_runs = 0
            $r.note += '; restarting only our own ssh process (restart #' + $new.restarts + '; next one not before ' + [int](Tunnel-Backoff-Sec $new.restarts) + ' s)'
        } else { $r.note += '; waiting: the next restart is allowed in ' + [int]($need - $since) + ' s (backoff)' }
    }
    return $r
}

# مرحلهٔ ۶ب: منتظر می‌ماند تا سرور بتواند از راهِ تونل وارد شود (`check`؛ اول با کانالِ کامپیوتر، اگر سرور قدیمی بود با دعوت). تا $secs ثانیه.
# موفق ⇒ $true؛ نشد ⇒ استثنایی با کدِ درست (از روی لاگِ تونل) تا Run-Step خطای فارسی نشان دهد.
function Wait-TunnelUp($name, $secs) {
    if ($DryRun) {
        Dry 'wait up to 60 s for the server''s «check» to succeed'; Inject-Throw 'PCR-E026' 'login through the tunnel failed: Permission denied'
        Inject-Throw 'PCR-E029' 'the tunnel process is running but the server cannot reach this computer through it (dry-run injection)'
        $d = Tunnel-Diagnose; if ((Test-Inject 'PCR-E023') -or (Test-Inject 'PCR-E024') -or (Test-Inject 'PCR-E025') -or (Test-Inject 'PCR-E028')) { throw $d.detail }; return $true
    }
    $st = $null
    for ($i = 0; $i -lt [Math]::Ceiling($secs / 5); $i++) {
        Start-Sleep -Seconds 5
        try { $st = Ask-Server 'check' @{ name = $name } 'node' } catch { try { $st = Ask-Server 'check' @{ name = $name } 'invite' } catch { $st = [pscustomobject]@{ ok = $false; message = $_.Exception.Message } } }
        if ($st.ok) { return $true }
        if ($i -eq 3 -or $i -eq 8) { Say ('  still waiting: ' + $st.message) }
    }
    if (([string]$st.message) -match 'login through the tunnel failed') { throw ('login through the tunnel failed: ' + $st.message) }
    $d = Tunnel-Diagnose
    if ($d.state -in @('error', 'port-held')) { throw ($d.detail + ' (' + $st.message + ')') }
    if ($d.state -eq 'ended') { throw ('the tunnel session ended before it came up (the line to the server is unstable): ' + $d.detail + ' (' + $st.message + ')  ' + 'the tunnel process is running but the server cannot reach this computer through it yet') }
    throw ('the tunnel process is running but the server cannot reach this computer through it (' + $st.message + ')')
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
    $srv = Rd-Server
    $lines = @(
        ("rendezvous_server = '{0}:{1}'" -f $srv.host, $srv.port), 'nat_type = 1', 'serial = 0', '', '[options]',
        ("custom-rendezvous-server = '{0}:{1}'" -f $srv.host, $srv.port),
        ("relay-server = '{0}:{1}'" -f $srv.host, $srv.relay),
        ("key = '{0}'" -f $srv.key), ("api-server = '{0}'" -f $RdApi),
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

# آیا RustDesk2.toml ِ پوشه‌های سرویس به سرورِ ما اشاره می‌کند (نشانی + کلید)؟ (برای سنجشِ «انحراف» در عاملِ تعمیر)
function Rd-Config-Ok {
    $srv = Rd-Server
    foreach ($dir in (Rd-ConfigDirs '')) {
        $f = Join-Path $dir 'RustDesk2.toml'
        if (-not (Test-Path -LiteralPath $f)) { return $false }
        $t = [IO.File]::ReadAllText($f)
        if ($t -notmatch [regex]::Escape(("custom-rendezvous-server = '{0}:{1}'" -f $srv.host, $srv.port)) -or $t -notmatch [regex]::Escape(("key = '{0}'" -f $srv.key))) { return $false }
    }
    return $true
}

# رشتهٔ «rustdesk.exe --config ...»: JSON ِ {host,key,api,relay} ← base64 ← وارونه (علاوه بر فایل، برای اطمینان).
function Rd-ConfigString {
    # (کمربند و بند‌ِ کنارِ فایل؛ قالب را خودِ RustDesk تعیین کرده)
    $srv = Rd-Server
    $j = ('{{"host":"{0}:{1}","key":"{2}","api":"{4}","relay":"{0}:{3}"}}' -f $srv.host, $srv.port, $srv.key, $srv.relay, $RdApi)
    $b = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($j)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    $a = $b.ToCharArray(); [Array]::Reverse($a)
    return (-join $a)
}

# اگر RustDesk نیست، نسخهٔ سنجاق‌شده را از سرورِ خودمان (کانالِ SSH، SHA-256 ِ سنجیده) می‌گیرد و بی‌صدا نصب می‌کند. برمی‌گرداند آیا الان نصب شد.
function Ensure-RustDesk {
    Inject-Throw 'PCR-E030' 'the RustDesk installer from the server is missing'
    Inject-Throw 'PCR-E031' 'the RustDesk installer from the server is damaged'
    Inject-Throw 'PCR-E032' 'RustDesk did not install ()'
    Inject-Throw 'PCR-E011' 'Operation did not complete successfully because the file contains a virus or potentially unwanted software.'
    # اگر از قبل نصب باشد دست نمی‌زند (نگه داشته می‌شود)
    if (Test-Path -LiteralPath $RdPath) { Say '    RustDesk: already installed (kept)'; return $false }
    Say ('    RustDesk ' + $RdVer + ': fetching the installer from the server ...')
    $exe = Join-Path $Root $RdExe
    Fetch-FromServer 'rustdesk-exe' $exe
    if (-not $DryRun) {
        if (-not (Test-Path -LiteralPath $exe)) { throw 'the RustDesk installer from the server is missing' }
        if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -ne $RdSha.ToUpper()) { Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue; throw 'the RustDesk installer from the server is damaged' }
    }
    Say '    RustDesk: installing (silent) ...'
    $r = Run-Native $exe '--silent-install' $null 300
    if ($DryRun) { Dry ('wait until ' + $RdPath + ' and the service ' + $RdService + ' exist'); return $true }
    for ($i = 0; $i -lt 60 -and -not (Test-Path -LiteralPath $RdPath); $i++) { Start-Sleep -Seconds 2 }
    if (-not (Test-Path -LiteralPath $RdPath)) {
        $av = ''
        try { $av = (@(Get-MpThreatDetection -ErrorAction Stop | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddHours(-1) -and (($_.Resources -join ' ') -match 'rustdesk') }).Count) } catch { }
        if ($av -and [int]$av -gt 0) { throw 'Operation did not complete successfully because the file contains a virus or potentially unwanted software.' }
        throw ('RustDesk did not install (' + $r.Err + ')')
    }
    for ($i = 0; $i -lt 15 -and -not (Get-Service $RdService -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Seconds 2 }
    if (-not (Get-Service $RdService -ErrorAction SilentlyContinue)) { $null = Run-Native $RdPath '--install-service' $null 60; Start-Sleep -Seconds 5 }
    Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
    return $true
}

# شناسه‌ای که RustDesk به این کامپیوتر داده (rustdesk.exe --get-id)؛ تا بالا آمدنِ سرویس چند بار تلاش می‌کند. نشد ⇒ $null.
function Get-RdId {
    # (به سرویس/سرور نیاز دارد؛ برای همین تکرار می‌کند)
    if ($DryRun) { Dry ($RdPath + ' --get-id (retries up to 60 s)'); return '123456789' }
    for ($i = 0; $i -lt 30; $i++) {
        $r = Run-Native $RdPath '--get-id' $null 30
        $id = ([string]$r.Out).Trim()
        if ($id -match '^[0-9]{6,12}$') { return $id }
        Start-Sleep -Seconds 2
    }
    return $null
}

# رمزِ دائمی را در RustDesk می‌گذارد (`--password` با سرویسِ در حالِ اجرا از راهِ IPC حرف می‌زند؛ درست بعد از نصب شاید چند بار لازم شود).
# برمی‌گرداند موفقیت. ورودی: رمز.
function Set-RdPassword($pw) {
    for ($i = 0; $i -lt 10; $i++) {
        $r = Run-Native $RdPath ('--password "{0}"' -f $pw) $null 30
        if ($DryRun -or ([string]$r.Out) -match 'Done') { return $true }
        Start-Sleep -Seconds 3
    }
    return $false
}

# شناسه و رمزِ RustDesk را به سرور می‌گوید (gui) تا مدیر آن را ببیند. برمی‌گرداند آیا سرور آن را «آنلاین» دید. $channel: invite | node.
function Register-Rd($name, $hostKeyLine, $id, $pw, $channel) {
    $online = $false
    for ($i = 0; $i -lt 18 -and -not $online; $i++) {
        $r = Ask-Server 'gui' @{ name = $name; host_key = $hostKeyLine; rd_id = $id; rd_password = $pw; rd_version = $RdVer } $channel
        if (-not $r.ok) { throw ('the server refused the RustDesk registration: ' + $r.message) }
        $online = [bool]$r.online
        if (-not $online -and -not $DryRun) { Start-Sleep -Seconds 5 }
        if ($DryRun) { break }
    }
    return $online
}

# مرحلهٔ ۷: نصب، اشاره به سرورِ ما، رمزِ دائمی، حالتِ سرویس، و گزارشِ شناسه+رمز به سرور. برمی‌گرداند آیا سرور آن را آنلاین دید.
function Setup-RustDesk($winUser, $hostKeyLine, $compName) {
    # [7/9]: نصب، اشاره به سرور و کلیدِ ما، رمزِ دائمیِ بی‌حضور، حالتِ سرویس، گزارشِ شناسه + رمز به سرور
    Say '[7/9] RustDesk: the graphical remote, connected only to our own server'
    if (-not $RdKey) { Say '    (the server had no RustDesk key when this file was made: skipping the graphical part)'; $script:Summary['rustdesk-installed'] = 'skipped'; return $false }
    $set = Get-Settings
    $installedNow = Ensure-RustDesk
    Svc 'Stop' $RdService
    Write-RdConfig $winUser $set.direct_rd
    Svc 'Auto' $RdService
    Svc 'Start' $RdService
    if (-not $DryRun) { Start-Sleep -Seconds 4 }
    $null = Run-Native $RdPath ('--config "{0}"' -f (Rd-ConfigString)) $null 30      # همان تنظیمات دوباره، با فرمانِ خودِ RustDesk (اگر زائد باشد بی‌ضرر است)
    $script:Summary['rustdesk-installed'] = 'ok'
    $ri = Rd-Info
    $pw = $(if ($ri -and $ri.password) { [string]$ri.password } else { New-RdPassword })
    Inject-Throw 'PCR-E033' 'RustDesk service did not start'
    Inject-Throw 'PCR-E034' 'RustDesk did not accept the permanent password (is its service running?)'
    Inject-Throw 'PCR-E035' 'RustDesk gave no ID (is its service running?)'
    if (-not (Set-RdPassword $pw)) { throw 'RustDesk did not accept the permanent password (is its service running?)' }
    $script:Summary['rustdesk-password'] = 'ok'
    $id = Get-RdId
    if (-not $id) { throw 'RustDesk gave no ID (is its service running?)' }
    $installedByUs = $(if ($ri -and $null -ne $ri.installed_by_us) { [bool]$ri.installed_by_us } else { [bool]$installedNow })
    W-Text (Join-Path $Root 'rd.json') (@{ id = $id; password = $pw; version = $RdVer; installed_by_us = $installedByUs } | ConvertTo-Json -Compress) $Utf8
    Lock-Down (Join-Path $Root 'rd.json')
    Say ('    this computer''s RustDesk ID: ' + $id)
    $online = Register-Rd $compName $hostKeyLine $id $pw 'auto'
    if (-not $online -and -not $DryRun) {                                    # یک تعمیرِ خودکار: سرویس را دوباره راه بینداز و صبر کن
        Say '    the server does not see it online yet: restarting the RustDesk service once and waiting ...'
        Svc 'Restart' $RdService; Start-Sleep -Seconds 8
        $online = Register-Rd $compName $hostKeyLine $id $pw 'auto'
    }
    if (Test-Inject 'PCR-E036') { $online = $false }
    if ($online) { Say '    OK - our server sees this computer''s RustDesk (online)'; $script:Summary['rustdesk-registered'] = 'ok' }
    else { $script:Summary['rustdesk-registered'] = 'warn'; [void](Report-Error 'PCR-E036' 'registered with the server, but the server does not see it online yet' 'RustDesk registration') }
    return $online
}

# ---------------------------------------------------------------- IP: ثابت یا عوض‌شونده؟ + حالتِ IP ثابت ------------------------
# آیا IP ِ عمومیِ این کامپیوتر از «بیرون» در دسترس است؟ یک شنوندهٔ موقتیِ ≤ ۲۵ ثانیه روی یک پورتِ بالا باز می‌کند (فایروال فقط برای IP ِ سرور)،
# از سرور می‌خواهد (probe) از اینترنت به IP ِ عمومیِ ما و آن پورت وصل شود و nonce را بخواند، و همه‌چیز را برمی‌دارد.
# برمی‌گرداند @{reachable; ip; port}. PCR_MOCK_PROBE=reachable|blocked در dryrun. هیچ پورتِ دائمی باز نمی‌ماند.
function Detect-Ip($port) {
    Say '[8/9] is this computer''s public IP reachable from the internet? (a short test with a temporary listener)'
    if ($DryRun) {
        Dry ('open a temporary listener on TCP ' + $port + ' for at most 25 s (firewall rule ' + $FwProbe + ' only for the server''s address), ask the server to connect to our public IP, then remove both')
        [void](Open-ProbeRule $port '')
        $r = Ask-Server 'probe' @{ port = $port; nonce = 'dryrunnonce01' } 'auto'
        return @{ reachable = [bool]$r.reachable; ip = [string]$r.ip; port = $port }
    }
    $nonce = -join ((1..16) | ForEach-Object { 'abcdefghjkmnpqrstuvwxyz23456789'[(Get-Random -Maximum 31)] })
    $banner = 'SSH-2.0-PCR-PROBE-' + $nonce + "`r`n"
    $ps = $null; $handle = $null
    try {
        $from = $(if ($HostName -match '^[0-9.]+$') { $HostName } else { '' })
        [void](Open-ProbeRule $port $from)
        $ps = [powershell]::Create()
        [void]$ps.AddScript({ param($p, $b)
            $l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Any, [int]$p)
            try {
                $l.Start(); $dead = (Get-Date).AddSeconds(25)
                while ((Get-Date) -lt $dead) {
                    if ($l.Pending()) { $c = $l.AcceptTcpClient(); $bytes = [Text.Encoding]::ASCII.GetBytes($b); $c.GetStream().Write($bytes, 0, $bytes.Length); Start-Sleep -Milliseconds 300; $c.Close(); break }
                    Start-Sleep -Milliseconds 100
                }
            } finally { $l.Stop() }
        }).AddArgument($port).AddArgument($banner)
        $handle = $ps.BeginInvoke()
        Start-Sleep -Milliseconds 700
        $r = Ask-Server 'probe' @{ port = $port; nonce = $nonce } 'auto'
        return @{ reachable = [bool]$r.reachable; ip = [string]$r.ip; port = $port }
    } finally {
        try { if ($ps) { $ps.Stop(); $ps.Dispose() } } catch { }
        Fw-Remove $FwProbe
    }
}

# حالتِ IP ثابت را روشن/خاموش می‌کند: sshd روی پورتِ دلخواه هم گوش دهد (فقط کلید) + قاعدهٔ فایروال فقط برای همان پورت؛ RustDesk مستقیم؛ و خبر به سرور.
function Apply-Direct($dSsh, $dRd, $dFrom) {
    # حالتِ IP ثابت را روشن/خاموش می‌کند: sshd روی $dSsh هم گوش می‌دهد (فقط کلید) + قاعدهٔ فایروال فقط برای همان پورت (و فقط از
    # $dFrom اگر داده شود)؛ دسترسیِ مستقیمِ RustDesk روی $dRd. ۰ = خاموش. به سرور خبر می‌دهد تا `pc NAME` مستقیم برود.
    try {
        Inject-Throw 'PCR-E040' 'New-NetFirewallRule : the firewall rule could not be created'
        if ([int]$dSsh -gt 0 -or [int]$dRd -gt 0) { Require-Firewall }
        $s0 = Get-Settings
        $s0.direct_ssh = [int]$dSsh; $s0.direct_rd = [int]$dRd; $s0.allow_from = [string]$dFrom
        $s0.allow_ctl = (Direct-Allow-Ctl $dFrom); if (-not $s0.allow_ctl) { $s0.allow_extra = '' }          # فهرستِ پیش‌فرض (فقط سرور) بعداً با نشانیِ رایانه‌های مالک گسترش می‌یابد
        Save-Settings $s0
        Configure-Sshd ([int]$dSsh)
        $fromAll = Direct-From $s0
        if ($dSsh -gt 0) { Fw-Rule $FwSsh 'PC Remote - direct SSH (keys only)' $dSsh $fromAll } else { Fw-Remove $FwSsh }
        if ($dRd -gt 0) { Fw-Rule $FwRd 'PC Remote - RustDesk direct IP' $dRd $fromAll } else { Fw-Remove $FwRd }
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
                $r = Ask-Server 'direct' @{ name = $(if ($ni) { $ni.name } else { 'dryrun-pc' }); host_key = $hkl; ssh_port = [int]$dSsh; rd_port = [int]$dRd } 'auto'
                if (-not $r.ok) { throw ('the server refused: ' + $r.message) }
                Say ('The server will reach this computer directly at ' + $r.host + $(if ($dSsh -gt 0) { ':' + $dSsh } else { ' (fixed-IP mode is off)' }))
            } catch {
                # بخشِ محلی انجام شد؛ فقط خبر دادن به سرور شکست خورد (معمولاً: اینترنت)
                Say ('[!] could not tell the server: ' + $_.Exception.Message)
                Say ('    this computer is set up; on the server run:  pc add-direct ' + $(if ($ni) { $ni.name } else { 'NAME' }) + ' auto ' + $dSsh)
            }
        }
        return $true
    } catch {
        [void](Report-Error (Err-Match $_.Exception.Message 'PCR-E040') $_.Exception.Message 'fixed-IP mode')
        return $false
    }
}

# پورتِ آزمونِ دسترسی: ۲۲۲۲ اگر آزاد است، وگرنه یک پورتِ تصادفیِ آزاد بالای ۴۰۰۰۰.
function Pick-ProbePort {
    foreach ($p in @(2222) + @(1..8 | ForEach-Object { Get-Random -Minimum 40000 -Maximum 60000 })) {
        if (-not (Test-Tcp '127.0.0.1' $p 300)) { return $p }
    }
    return 2222
}

# آدرس‌های IPv4 ِ محلیِ این کامپیوتر (بدونِ loopback و link-local).
function Local-Ips {
    try { return @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.)' } | ForEach-Object { [string]$_.IPAddress }) } catch { return @() }
}

# ---------------------------------------------------------------- عامل: تشخیص، گزارش، تعمیرِ خودکار ---------------------------------
# اطلاعاتِ عیب‌یابی (بدونِ هیچ رازی: بدونِ کلید/رمز) برای فرستادن به سرور و دیدن با `pc doctor NAME --log`. هر بخش جدا try شده تا هیچ‌کدام کار را نشکند.
function Collect-Diagnostics {
    $d = [ordered]@{}
    try { $os = Get-CimInstance Win32_OperatingSystem; $d.os = ($os.Caption + ' build ' + $os.BuildNumber + ' ' + $os.OSArchitecture); $d.uptime_h = [int]((Get-Date) - $os.LastBootUpTime).TotalHours } catch { $d.os = [Environment]::OSVersion.VersionString }
    $d.powershell = [string]$PSVersionTable.PSVersion
    $d.agent_version = $AgentVersion
    try { $d.admin = [bool](Is-Admin) } catch { }
    try { $d.disk_free_mb = [int]((Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))).Free / 1MB) } catch { }
    $d.local_time = (Get-Date).ToString('s'); $d.clock_skew_s = $script:ClockSkew; $d.public_ip = $script:PublicIp
    try { $d.local_ips = @(Local-Ips) } catch { }
    try { $ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'; $d.proxy = $(if ($ie.ProxyEnable -eq 1) { [string]$ie.ProxyServer } else { 'none' }) } catch { }
    try { $d.vpn_adapters = @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and ($_.InterfaceDescription -match 'TAP-|TUN|WireGuard|OpenVPN|Wintun|VPN') } | ForEach-Object { $_.Name }) } catch { }
    try { $d.antivirus = (@(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct | ForEach-Object { $_.displayName }) -join ', ') } catch { }
    try { $mp = Get-MpComputerStatus; $d.defender_realtime = [bool]$mp.RealTimeProtectionEnabled } catch { }
    $svcs = [ordered]@{}
    foreach ($n in @('sshd', 'RustDesk', 'W32Time', 'MpsSvc', 'Schedule')) { $s = Get-Service $n -ErrorAction SilentlyContinue; $svcs[$n] = $(if ($s) { [string]$s.Status } else { 'not installed' }) }
    $d.services = $svcs
    $tasks = [ordered]@{}
    foreach ($n in @($TaskName, $HealthTaskName)) { try { $t = Get-ScheduledTask -TaskPath $TaskPath -TaskName $n -ErrorAction Stop; $tasks[$n] = [string]$t.State } catch { $tasks[$n] = 'missing' } }
    $d.tasks = $tasks
    try { $d.sshd_listening_127 = (Test-Tcp '127.0.0.1' 22 800) } catch { }
    try { $d.tunnel_process = (@(Get-TunnelProcs).Count -gt 0) } catch { }
    try { $d.tunnel_state = Tunnel-State-Load } catch { }
    try { $d.default_shell = [string](Get-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -ErrorAction Stop).DefaultShell } catch { $d.default_shell = '(not set)' }
    # RustDesk ِ نصب‌کننده ممکن است قاعدهٔ فایروالِ ورودیِ خودش را بسازد؛ برای سنجیدنِ «هیچ پورتی باز نمی‌شود»
    try { $d.firewall_rustdesk_rules = @(Get-NetFirewallApplicationFilter -ErrorAction Stop | Where-Object { [string]$_.Program -match 'rustdesk' } | ForEach-Object { [string]$_.Program }) } catch { $d.firewall_rustdesk_rules = '(not readable: the firewall service may be off)' }
    $ni = Node-Info; if ($ni) { $d.node = @{ name = [string]$ni.name; port = $ni.port; user = [string]$ni.user } }
    $st = Get-Settings; $d.direct = @{ ssh = $st.direct_ssh; rd = $st.direct_rd; from = $st.allow_from }
    $ri = Rd-Info; if ($ri) { $d.rustdesk = @{ id = [string]$ri.id; version = [string]$ri.version } }
    $d.tunnel_log_tail = (Tail-File (Join-Path $Root 'tunnel.log') 12)
    return $d
}

# لاگ + عیب‌یابی را به سرور می‌فرستد (`pc doctor NAME --log` آن را نشان می‌دهد). $kind: setup | agent | manual. شکست ⇒ PCR-E060 (هشدار؛ بعداً دوباره).
# اگر هنوز ثبت نشده‌ایم از کانالِ دعوت می‌فرستد (شکستِ نصب هم در logs/_enroll سرور دیده شود). برمی‌گرداند موفقیت.
function Send-Diag($kind) {
    try {
        Inject-Throw 'PCR-E060' 'the server did not answer: could not send the diagnostics'
        $logText = $(if ($script:LogFile -and (Test-Path -LiteralPath $script:LogFile)) { Tail-File $script:LogFile 300 } else { Log-Text 300 })
        $body = @{ kind = $kind; computer = $env:COMPUTERNAME; log = $logText; diagnostics = (Collect-Diagnostics); last_error = $script:LastError }
        $r = Ask-Server 'diag' $body 'auto'
        if ($r.ok) { Say ('    the log and diagnostics were sent to the server' + $(if ($r.stored) { ' (' + $r.stored + ')' } else { '' })) }
        return [bool]$r.ok
    } catch {
        [void](Report-Error 'PCR-E060' $_.Exception.Message 'sending the log to the server')
        return $false
    }
}

# فهرستِ کلیدهای کنترلر را که سرور داد در administrators_authorized_keys می‌نشاند (خطوطِ pc-remote-ctl را عوض می‌کند، بقیه را نگه می‌دارد).
# برمی‌گرداند آیا چیزی عوض شد. این همان راهی است که کنترلرِ تازه به کامپیوترِ آفلاین هم می‌رسد (هر ۵ دقیقه / هنگامِ بوت).
function Sync-CtlKeys($lines) {
    $lines = @($lines | Where-Object { $_ })
    $old = @(); if (Test-Path -LiteralPath $AdminKeys) { $old = [IO.File]::ReadAllLines($AdminKeys) }
    $keep = @($old | Where-Object { $_.Trim() -and ($_ -notmatch $CtlMark) })
    $cur = @($old | Where-Object { $_ -match $CtlMark } | Sort-Object)
    if (($cur -join "`n") -eq ((@($lines) | Sort-Object) -join "`n")) { return $false }
    W-Text $AdminKeys (((@($keep) + $lines) -join "`n") + "`n") $Utf8
    Lock-Down $AdminKeys
    return $true
}

# کامپیوترِ «IP ثابت»: قاعدهٔ فایروالِ مسیرِ مستقیم (SSH و RustDesk) به‌طورِ پیش‌فرض فقط نشانیِ سرور را می‌پذیرد، پس رایانهٔ مالک مستقیم وصل نمی‌شد. سرور در پاسخِ health
# نشانیِ آخرِ رایانه‌های مالک (کنترلرهای ثبت‌شده) را می‌دهد؛ این تابع آن‌ها را (فقط اگر فهرستِ مجاز «پیش‌فرض» است؛ Direct-Allow-Ctl) به قاعده‌ها می‌افزاید.
# ورودی: نشانی‌های سرور. برمی‌گرداند آیا قاعده‌ها عوض شد. نشانیِ نامعتبر نادیده گرفته می‌شود؛ حداکثر ۱۰ نشانی.
function Sync-DirectAllow($ips) {
    $s = Get-Settings
    if (-not ($s.direct_ssh -gt 0 -or $s.direct_rd -gt 0) -or -not $s.allow_ctl -or -not ([string]$s.allow_from).Trim()) { return $false }
    $have = @(([string]$s.allow_from) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $extra = @($ips | Where-Object { $_ -and (Test-IpText $_) } | ForEach-Object { ([string]$_).Trim() } | Where-Object { $have -notcontains $_ } | Select-Object -Unique | Select-Object -First 10)
    $cur = @(([string]$s.allow_extra) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ((($extra | Sort-Object) -join ',') -eq (($cur | Sort-Object) -join ',')) { return $false }
    $s.allow_extra = ($extra -join ',')
    Save-Settings $s
    $from = Direct-From $s
    Say ('    fixed-IP firewall: the rules now allow ' + $from)
    if ($s.direct_ssh -gt 0) { Fw-Rule $FwSsh 'PC Remote - direct SSH (keys only)' $s.direct_ssh $from }
    if ($s.direct_rd -gt 0) { Fw-Rule $FwRd 'PC Remote - RustDesk direct IP' $s.direct_rd $from }
    return $true
}

# «2.1.0» ← [version] (بخشِ ناعددی صفر؛ نامعتبر ⇒ 0.0). خالص؛ برای مقایسهٔ نسخهٔ عامل.
function Parse-Version($v) {
    $p = @(([string]$v).Split('.') | ForEach-Object { if ($_ -match '^\d+') { [int]$Matches[0] } else { 0 } })
    while ($p.Count -lt 3) { $p += 0 }
    return (New-Object Version($p[0], $p[1], $p[2]))
}

# آیا نسخهٔ سرور ($latest) از نسخهٔ این عامل جدیدتر است؟ (هرگز پایین‌آوردنِ نسخه نه.) خالص.
function Agent-Update-Needed($latest) {
    if (-not $latest) { return $false }
    return ((Parse-Version $latest) -gt (Parse-Version $AgentVersion))
}

# نسخهٔ تازهٔ عامل را از سرور (کانالِ کامپیوتر، `agent-ps1`) می‌گیرد، SHA-256 را با مقدارِ سرور می‌سنجد، با «selfcheck» (بی‌اثر) می‌آزماید که PowerShell ِ همین کامپیوتر آن را
# می‌خواند، نسخهٔ قبلی را به agent.prev.ps1 پشتیبان می‌کند و agent.ps1 را جایگزین می‌کند (اثر از اجرای بعدیِ ۵ دقیقه‌ای). هر مرحله شکست بخورد agent.ps1 دست‌نخورده می‌ماند و فایلِ
# موقت پاک می‌شود (PCR-E062). فایلِ `no-auto-update` در پوشهٔ برنامه آن را خاموش می‌کند. برمی‌گرداند آیا جایگزین شد.
function Update-Agent($latest, $sha) {
    Inject-Throw 'PCR-E062' 'agent update failed: the new agent did not arrive'
    if ($DryRun) { Dry ('fetch the newer agent ' + $latest + ' from the server (node channel, request agent-ps1), check SHA-256 and "selfcheck", keep agent.prev.ps1, replace ' + $AgentFile); return $true }
    if (Test-Path -LiteralPath (Join-Path $Root 'no-auto-update')) { return $false }
    $new = Join-Path $Root 'agent-pull.ps1'
    Remove-Item -LiteralPath $new -Force -ErrorAction SilentlyContinue
    try {
        Fetch-FromServer 'agent-ps1' $new 'node' 120
        $h = (Get-FileHash -LiteralPath $new -Algorithm SHA256).Hash
        if ($sha -and ($h -ne ([string]$sha).ToUpper())) { throw ('agent update failed: SHA-256 does not match (' + $h + ')') }
        $r = Run-Native (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" selfcheck' -f $new) $null 90
        if (([string]$r.Out) -notmatch ('PCR-SELFCHECK-OK ' + [regex]::Escape([string]$latest))) { throw ('agent update failed: selfcheck did not pass: ' + (([string]$r.Out + ' ' + [string]$r.Err).Trim())) }
        if (Test-Path -LiteralPath $AgentFile) { Copy-Item -LiteralPath $AgentFile -Destination (Join-Path $Root 'agent.prev.ps1') -Force }
        Move-Item -LiteralPath $new -Destination $AgentFile -Force
        Lock-Down $AgentFile
        return $true
    } catch {
        Remove-Item -LiteralPath $new -Force -ErrorAction SilentlyContinue
        throw
    }
}

# نسخهٔ PC-Remote-Setup.bat روی دسکتاپِ عمومی (پوشهٔ «PC Remote»؛ پنل و «بررسی و تعمیر» از آن اجرا می‌شود) را هم با نسخهٔ تازه (بدونِ کلیدِ دعوت) از سرور تازه می‌کند.
# فقط اگر آن پوشه هست؛ فایل پیش از جایگزینی با تجزیه‌گرِ PowerShell سنجیده می‌شود. خطا بی‌صدا ثبت می‌شود (مهم نیست). برمی‌گرداند آیا عوض شد.
function Update-DesktopCopy($latest) {
    $dst = Join-Path $env:PUBLIC 'Desktop\PC Remote\PC-Remote-Setup.bat'
    if ($DryRun) { Dry ('refresh ' + $dst + ' (setup file without the invitation) from the server if it exists'); return $true }
    if (-not (Test-Path -LiteralPath $dst)) { return $false }
    $tmp = Join-Path $Root 'setup-pull.bat'
    try {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        Fetch-FromServer 'setup-bat' $tmp 'node' 120
        $text = [IO.File]::ReadAllText($tmp)
        $i = $text.IndexOf('#<PS1' + '>')
        if ($i -lt 0 -or $text -notmatch ("\`$AgentVersion = '" + [regex]::Escape([string]$latest) + "'")) { throw 'the setup file from the server is not the expected version' }
        $errs = $null; $tok = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($text.Substring($i), [ref]$tok, [ref]$errs)
        if ($errs -and $errs.Count) { throw 'the setup file from the server does not parse' }
        [IO.File]::WriteAllText($dst, $text, $Utf8)
        return $true
    } catch { Log 'WARN' ('could not refresh the desktop copy of the setup file: ' + $_.Exception.Message); return $false }
    finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

# tunnel.cmd ِ روی کامپیوتر (نسخهٔ ۲.۱: ServerAliveCountMax=3 که روی خطِ پرتلفات نشست را می‌کشت) را با قالبِ تازه بازنویسی می‌کند (فقط اگر نسخه‌اش قدیمی است؛ پورت/کاربر/سرور و مسیرِ
# ssh از همان فایل خوانده می‌شود). cmd.exe فایلِ در حالِ اجرا را با «آفست» می‌خواند، پس جایگزینی زیرِ پای حلقه آن را خراب می‌کرد: اول کارِ تونل و فقط ssh ِ خودمان بسته می‌شود، بعد
# فایل نوشته می‌شود، بعد کار دوباره شروع می‌شود. برمی‌گرداند آیا بازنویسی شد. فایلِ ناآشنا (قالبِ دیگر) دست نمی‌خورد.
function Update-TunnelCmd {
    $f = Join-Path $Root 'tunnel.cmd'
    if (-not (Test-Path -LiteralPath $f)) { return $false }
    $cur = [IO.File]::ReadAllText($f)
    if ($cur -match ('script v' + [regex]::Escape($TunnelCmdVersion) + '\b')) { return $false }
    $m = [regex]::Match($cur, '-R 127\.0\.0\.1:(\d+):127\.0\.0\.1:22 (\S+)@(\S+) >>')
    $sm = [regex]::Match($cur, '(?m)^"([^"\r\n]+ssh\.exe)"')
    if (-not $m.Success -or -not $sm.Success) { return $false }
    $info = [pscustomobject]@{ host = $m.Groups[3].Value; port = $m.Groups[1].Value; tunnel_user = $m.Groups[2].Value }
    $new = Tunnel-Cmd $sm.Groups[1].Value $info
    if ($DryRun) { Dry ('rewrite ' + $f + ' (script v' + $TunnelCmdVersion + ': keep-alives that tolerate a lossy line): stop our tunnel task and our own ssh process, write, start the task again'); return $true }
    Stop-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
    [void](Stop-TunnelProcs)
    Start-Sleep -Seconds 1
    [IO.File]::WriteAllText($f, $new, [Text.Encoding]::ASCII)
    Lock-Down $f
    if (-not [bool]((Get-Settings).autostart_off)) { Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue }
    return $true
}

# پیامِ خطای «ورودِ مدیر از راهِ تونل شکست خورد» را به دو نوع تقسیم می‌کند: auth (کلید/دسترسیِ واقعی: Permission denied ...) یا transport (مهلت/reset/بنر؛ یعنی خطِ پرتلفات). خالص.
# فقط auth با «بازنویسیِ sshd» تعمیر می‌شود؛ transport را عامل تعمیر نمی‌کند (راه‌اندازیِ دوبارهٔ sshd نشست‌های زندهٔ مالک را می‌کشت و فایده‌ای نداشت).
function Login-Failure-Kind($msg) {
    if ([string]$msg -match 'Permission denied|publickey|Authentication failed|authentication failure|Too many authentication') { return 'auth' }
    return 'transport'
}

# فایلِ agent.ps1 را می‌سازد: همین برنامه (بخشِ PowerShell)، بدونِ کلیدِ دعوت، با سرآیندِ ورودیِ خطِ فرمان. با BOM ِ UTF-8 (PowerShell 5.1 بی‌BOM را ANSI می‌خواند و
# فارسی خراب می‌شود). فقط Administrators/SYSTEM می‌توانند آن را بنویسند (SYSTEM آن را اجرا می‌کند). در dryrun فقط چاپ.
function Install-Agent {
    if ($DryRun) { Dry ('write ' + $AgentFile + ' (this program without the invitation, UTF-8 with BOM) and lock it down'); return }
    if ($env:PCR_SELF -like '*.ps1') { return }                                # از خودِ agent.ps1 اجرا شده؛ همان را نگه می‌دارد
    $s = [IO.File]::ReadAllText($env:PCR_SELF)
    $i = $s.IndexOf('#<PS1' + '>')
    $body = $(if ($i -ge 0) { $s.Substring($i + 6) } else { $s })
    $body = [regex]::Replace($body, "\`$EnrollKeyB64 = '[^']*'", "`$EnrollKeyB64 = ''")
    $header = "# agent.ps1 - generated by PC-Remote-Setup.bat (PC Remote $AgentVersion): the self-repair agent. Run by the SYSTEM task \PCRemote\PC Remote health.`r`n" +
              "if (`$args.Count -gt 0) { `$env:PCR_ARGS = (`$args -join ' ') }`r`n`$env:PCR_SELF = `$PSCommandPath`r`n"
    [IO.File]::WriteAllText($AgentFile, ($header + $body.Replace("`r`n", "`n").Replace("`n", "`r`n")), (New-Object Text.UTF8Encoding $true))
    Lock-Down $AgentFile
}

# کارِ زمان‌بندی‌شدهٔ «سلامت‌سنج» (SYSTEM؛ ۱ دقیقه بعد از بوت + هر ۵ دقیقه) را می‌سازد: agent.ps1 health silent. در dryrun فقط چاپ.
function Register-HealthTask {
    Inject-Throw 'PCR-E061' 'Register-ScheduledTask : The scheduled task could not be registered (health)'
    if ($DryRun) { Dry ('register the SYSTEM task ' + $TaskPath + $HealthTaskName + ' (1 minute after start-up + every 5 minutes) running: powershell -File ' + $AgentFile + ' health silent'); return }
    $psx = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $action = New-ScheduledTaskAction -Execute $psx -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" health silent' -f $AgentFile)
    $t1 = New-ScheduledTaskTrigger -AtStartup; $t1.Delay = 'PT1M'
    $t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(3) -RepetitionInterval (New-TimeSpan -Minutes 5)
    $principal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
                -ExecutionTimeLimit (New-TimeSpan -Minutes 15) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskPath $TaskPath -TaskName $HealthTaskName -Action $action -Trigger $t1, $t2 -Principal $principal `
        -Settings $settings -Description 'PC Remote: self-repair agent - checks sshd, tunnel, RustDesk, clock and reports to the server' -Force | Out-Null
}

# یک نتیجهٔ بررسیِ سلامت را ثبت می‌کند (در $script:Checks) و چاپ می‌کند. ورودی: نام، ok، کدِ خطا (اگر ok نیست)، شرح. برمی‌گرداند ok.
function Chk($name, $ok, $code, $detail) {
    $script:Checks[$name] = [ordered]@{ ok = [bool]$ok; code = $(if ($ok) { '' } else { [string]$code }); detail = [string]$detail }
    Say ('    [health] ' + $name + ': ' + $(if ($ok) { 'OK' } else { 'FAIL ' + $code }) + '  ' + $detail)
    return [bool]$ok
}

# آیا لاگِ سرویسِ RustDesk «Key mismatch» (کلیدِ سرورِ ما با کلیدِ کلاینت نمی‌خواند) دارد؟ (برای PCR-E037؛ در آزمون با تزریق)
function Rd-LogKeyMismatch {
    if (Test-Inject 'PCR-E037') { return $true }
    try {
        $dir = 'C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\RustDesk\log'
        $lf = Get-ChildItem -LiteralPath $dir -Recurse -Filter '*.log' -ErrorAction Stop | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($lf) { return ((Tail-File $lf.FullName 300) -match 'Key mismatch') }
    } catch { }
    return $false
}

# یک تعمیر را در فهرستِ «کارهای تعمیری این دور» می‌گذارد (برای گزارش).
function Repaired($what) { $script:Repairs.Add([string]$what); Say ('    [repair] ' + $what) }

# سلامت‌سنج و تعمیرِ خودکار (agent): sshd، تونل، RustDesk، ساعت، دیسک و فایروال را می‌سنجد، آنچه می‌شود درست می‌کند (سرویس را روشن می‌کند، تونل/کار را
# از نو می‌سازد، RustDesk را دوباره تنظیم و ثبت می‌کند، ساعت را همگام می‌کند، کلیدهای کنترلر را از سرور می‌گیرد)، و وضع + آخرین خطا را به سرور می‌فرستد
# (`pc list` / `pc doctor`). اگر سرور در دسترس نبود، تعمیرهای محلی انجام می‌شود و خطا برای بار بعد ذخیره می‌ماند. $interactive: پنجرهٔ نتیجه.
# $noDiag: لاگ را خودِ فراخوان می‌فرستد (راه‌اندازی). برمی‌گرداند کدِ خروج: ۰ همه سالم، ۲ مشکل مانده، ۳ ثبت نشده.
function Run-Health($interactive, $noDiag) {
    $script:Checks = [ordered]@{}; $script:Repairs = New-Object System.Collections.Generic.List[string]
    $ni = Node-Info
    if (-not $ni -and $DryRun) { $ni = [pscustomobject]@{ name = 'dryrun-pc'; port = 22399; user = [string]$env:USERNAME } }     # dryrun: یک کامپیوترِ ساختگی
    if (-not $ni) { Say 'this computer is not enrolled yet (no node.json): nothing to check - run the setup file'; return 3 }
    $prev = $null; $sp = Join-Path $Root 'status.json'
    if (Test-Path -LiteralPath $sp) { try { $prev = Get-Content -LiteralPath $sp -Raw -Encoding UTF8 | ConvertFrom-Json } catch { } }
    $set = Get-Settings
    Say ('PC Remote agent ' + $AgentVersion + ' - health check ' + (Get-Date).ToString('s'))

    # ۱) ساعت و فضای دیسک؛ پیش از هر چیز یک «ping» تا بدانیم سرور می‌رسد، ساعتِ ما چقدر فرق دارد و IP ِ عمومیِ ما چیست
    $serverOk = $false
    try {
        $pg = Ask-Server 'ping' @{} 'node'
        if ($pg.ok) {
            $serverOk = $true; $script:PublicIp = [string]$pg.client_ip
            $script:ClockSkew = [int]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$pg.server_time)
            if (Test-Inject 'PCR-E006') { $script:ClockSkew = 900 }
        }
    } catch {
        $m = $_.Exception.Message
        [void](Report-Error (Err-Match $m 'PCR-E009') $m 'agent: reaching the server')
    }
    if ($null -ne $script:ClockSkew -and [Math]::Abs($script:ClockSkew) -gt 300) {
        [void](Chk 'clock' $false 'PCR-E006' ('differs from the server by ' + $script:ClockSkew + ' s'))
        $o = Report-Error 'PCR-E006' ('differs from the server by ' + $script:ClockSkew + ' s') 'agent: clock'
        if ($o.auto -and (Apply-Fix $o)) { Repaired 'the clock was resynchronised'; $script:ClockSkew = $null }
    } else { [void](Chk 'clock' $true '' $(if ($null -ne $script:ClockSkew) { 'differs by ' + $script:ClockSkew + ' s' } else { 'not measured (server unreachable)' })) }
    $free = $null; try { $free = [int]((Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))).Free / 1MB) } catch { }
    if ((Test-Inject 'PCR-E005') -or ($null -ne $free -and $free -lt 200)) { [void](Chk 'disk' $false 'PCR-E005' ('free: ' + $free + ' MB')); [void](Report-Error 'PCR-E005' ('free: ' + $free + ' MB') 'agent: disk') } else { [void](Chk 'disk' $true '' ('free: ' + $free + ' MB')) }

    # ۲) sshd
    $svc = Get-Service sshd -ErrorAction SilentlyContinue
    if ((Test-Inject 'PCR-E019') -or (-not $DryRun -and (-not $svc -or $svc.Status -ne 'Running'))) {
        $o = Report-Error 'PCR-E019' $(if ($svc) { 'sshd is ' + $svc.Status } else { 'sshd is not installed' }) 'agent: sshd'
        if ($svc -or $DryRun) { [void](Apply-Fix $o); $svc = Get-Service sshd -ErrorAction SilentlyContinue; if ($svc -and $svc.Status -eq 'Running') { Repaired 'the sshd service was started' } }
    }
    $svc = Get-Service sshd -ErrorAction SilentlyContinue
    $sshdOk = [bool]($DryRun -and -not (Test-Inject 'PCR-E019')) -or [bool]($svc -and $svc.Status -eq 'Running' -and (Test-Tcp '127.0.0.1' 22 1500))
    [void](Chk 'sshd' $sshdOk 'PCR-E019' $(if ($DryRun) { 'dry-run: not measured' } elseif ($svc) { 'service ' + $svc.Status + ', 127.0.0.1:22 ' + $(if ($sshdOk) { 'answers' } else { 'silent' }) } else { 'not installed' }))

    # ۳) کارِ تونل و فرایندِ ssh ِ «خودِ PC Remote» (فقط ssh.exe هایی که کلیدِ تونلِ ما را دارند؛ هیچ ssh ِ دیگری شمرده یا کشته نمی‌شود)
    $htask = $null; $ttask = $null
    try { $ttask = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue } catch { }
    try { $htask = Get-ScheduledTask -TaskPath $TaskPath -TaskName $HealthTaskName -ErrorAction SilentlyContinue } catch { }
    if ((Test-Inject 'PCR-E027') -or (-not $ttask -and -not $DryRun)) {
        $o = Report-Error 'PCR-E027' 'the tunnel task is missing' 'agent: tunnel task'
        if ((Test-Path -LiteralPath (Join-Path $Root 'tunnel.cmd')) -or $DryRun) { [void](Apply-Fix $o); Repaired 'the tunnel task was created again' }
    }
    $userOff = [bool]$set.autostart_off
    # tunnel.cmd ِ نسخهٔ ۲.۱ ← نسخهٔ ۲.۲ (keep-aliveِ مناسبِ خطِ پرتلفات)؛ فقط یک بار و فقط با بستنِ ssh ِ خودمان
    try { if (Update-TunnelCmd) { Repaired ('tunnel.cmd was rewritten (v' + $TunnelCmdVersion + ': keep-alives that tolerate a lossy line); only our own tunnel process was restarted, once') } } catch { Log 'WARN' ('tunnel.cmd update failed: ' + $_.Exception.Message) }
    $procInfo = @(Get-TunnelProcInfo)
    if ($procInfo.Count -eq 0 -and -not $userOff -and -not $DryRun) {
        Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue; Start-Sleep -Seconds 6; Repaired 'the tunnel task was started'
        $procInfo = @(Get-TunnelProcInfo)
    }
    [void](Chk 'tunnel_process' ($DryRun -or $userOff -or $procInfo.Count -gt 0) 'PCR-E024' $(if ($DryRun) { 'dry-run: not measured' } elseif ($userOff) { 'switched off by the user (auto-start unchecked)' } else { 'PC Remote tunnel processes: ' + $procInfo.Count }))

    # ۴) سرور از راهِ تونل وارد می‌شود؟ (check) + گزارشِ سلامت (health). تصمیمِ «چه کنیم» با Tunnel-Plan (v2.2): فرقِ «خط قطع است» با «تونل گیرکرده»، و دوباره‌راه‌اندازیِ فقط-ssh-ِ-خودمان با backoff.
    $tunnelOk = $false; $replyH = $null; $pendingUpdate = $null
    if ($serverOk -and -not $userOff) {
        try {
            $ck = Ask-Server 'check' @{ name = [string]$ni.name } 'node'
            $tunnelOk = [bool]$ck.ok
            $tst = Tunnel-State-Load
            if ($tunnelOk) {
                [void](Chk 'tunnel' $true '' 'the server reaches this computer through the tunnel'); [void](Chk 'admin_login' $true '' 'the administrator can log in')
                $pl = Tunnel-Plan @{ check_ok = $true; server_ok = $true; now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() } $tst
                Tunnel-State-Save $pl.state
            } else {
                $msg = [string]$ck.message
                $young = $null; $est = $null
                if ($procInfo.Count -gt 0) { $ages = @($procInfo | Where-Object { $null -ne $_.age } | ForEach-Object { [int]$_.age }); if ($ages.Count) { $young = ($ages | Measure-Object -Minimum).Minimum }; $est = [bool]@($procInfo | Where-Object { $_.established -ne $false }).Count }
                $ld = Tunnel-Diagnose
                $pl = Tunnel-Plan @{ check_ok = $false; server_ok = $true; check_msg = $msg; procs = $procInfo.Count; proc_age = $young; established = $est; log_state = $ld.state; log_code = $ld.code; now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() } $tst
                Tunnel-State-Save $pl.state
                if ($pl.kind -eq 'login') {
                    [void](Chk 'tunnel' $true '' 'the tunnel is up'); [void](Chk 'admin_login' $false 'PCR-E026' $msg)
                    if ((Login-Failure-Kind $msg) -eq 'auth') {
                        $o = Report-Error 'PCR-E026' $msg 'agent: administrator login'; if ($o.auto) { [void](Apply-Fix $o); Repaired 'administrator keys and permissions were rewritten' }
                    } else { [void](Report-Error 'PCR-E029' ('the server could not log in through the tunnel just now (line trouble, not a key problem; nothing is repaired): ' + $msg) 'agent: administrator login') }
                } else {
                    [void](Chk 'tunnel' $false $pl.code $pl.note)
                    $o = Report-Error $pl.code ($pl.note + ' | ' + $msg + $(if ($ld.detail -and $pl.kind -ne 'line-down') { ' | log: ' + $ld.detail } else { '' })) 'agent: tunnel'
                    switch ($pl.action) {
                        'start-task'  { if (-not $DryRun) { Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue }; Repaired 'the tunnel task was started' }
                        'restart-own' { Restart-Tunnel; Repaired ('only the PC Remote tunnel process was restarted (it was stuck; restart #' + $pl.state.restarts + ')') }
                        'fix-code'    { if ($o.auto -and (Apply-Fix $o)) { Repaired ('tunnel fix: ' + $o.fix) } }
                    }
                }
            }
        } catch { $m = $_.Exception.Message; [void](Chk 'tunnel' $false (Err-Match $m 'PCR-E023') $m); [void](Report-Error (Err-Match $m 'PCR-E023') $m 'agent: tunnel check') }
    } elseif (-not $serverOk) {
        $pl = Tunnel-Plan @{ check_ok = $false; server_ok = $false; procs = $procInfo.Count; now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() } (Tunnel-State-Load)
        Tunnel-State-Save $pl.state
        [void](Chk 'tunnel' $false 'PCR-E009' $pl.note)          # خط قطع است: هیچ‌چیزی را دوباره راه نمی‌اندازیم (فقط اگر ssh ِ تونل اصلاً نیست کار را شروع می‌کنیم)
        if ($pl.action -eq 'start-task' -and -not $DryRun -and -not $userOff) { Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue; Repaired 'the tunnel task was started (it had no process)' }
    }

    # ۵) RustDesk
    $ri = Rd-Info; $rdId = ''
    if ($ri -and $ri.id) {
        $rdId = [string]$ri.id
        $rs = Get-Service $RdService -ErrorAction SilentlyContinue
        if ((Test-Inject 'PCR-E033') -or ($rs -and $rs.Status -ne 'Running') -or (-not $rs -and (Test-Path -LiteralPath $RdPath))) {
            $o = Report-Error 'PCR-E033' $(if ($rs) { 'the RustDesk service is ' + $rs.Status } else { 'the RustDesk service is missing' }) 'agent: RustDesk service'
            if ($o.auto -and (Apply-Fix $o)) { Repaired 'the RustDesk service was started' }
            $rs = Get-Service $RdService -ErrorAction SilentlyContinue
        }
        $cfgOk = $(if ($DryRun) { $true } else { Rd-Config-Ok })
        if (-not $cfgOk -and $RdKey) { Write-RdConfig ([string]$ni.user) $set.direct_rd; Svc 'Restart' $RdService; Repaired 'RustDesk2.toml was written again (it had drifted)' }
        [void](Chk 'rustdesk_service' ($DryRun -or ($rs -and $rs.Status -eq 'Running')) 'PCR-E033' $(if ($rs) { 'service ' + $rs.Status } else { 'not installed' }))
    } elseif ($RdKey -and -not $DryRun) { [void](Chk 'rustdesk_service' $false 'PCR-E032' 'RustDesk is not set up on this computer (no rd.json)') }
    elseif ($DryRun) { [void](Chk 'rustdesk_service' $true '' 'dry-run: not measured') }

    # ۶) فایروالِ حالتِ IP ثابت
    if ($set.direct_ssh -gt 0 -and -not $DryRun) {
        $fr = Get-NetFirewallRule -Name $FwSsh -ErrorAction SilentlyContinue
        if (-not $fr) { try { Fw-Rule $FwSsh 'PC Remote - direct SSH (keys only)' $set.direct_ssh (Direct-From $set); Repaired 'the fixed-IP firewall rule was created again' } catch { [void](Report-Error 'PCR-E040' $_.Exception.Message 'agent: firewall rule') } }
    }

    # ۷) سلامتِ خودِ عامل: کارِ سلامت‌سنج و فایلِ agent.ps1
    $agentOk = ($htask -and (Test-Path -LiteralPath $AgentFile)) -or $DryRun -or ($env:PCR_SELF -like '*.ps1' -and $htask)
    if (Test-Inject 'PCR-E061') { $agentOk = $false }
    if (-not $agentOk) { $o = Report-Error 'PCR-E061' 'the health task or agent.ps1 is missing' 'agent: self'; if ($o.auto -and $env:PCR_SELF -notlike '*.ps1') { [void](Apply-Fix $o); Repaired 'the health task was created again' } }
    [void](Chk 'agent' [bool]$agentOk 'PCR-E061' 'the health task and agent.ps1')

    # ۸) گزارش به سرور؛ جوابِ سرور: کلیدهای کنترلر (حتی برای کامپیوترِ آفلاین)، وضعِ RustDesk، تنظیماتِ RustDesk
    $allOk = (@($script:Checks.Values | Where-Object { $_.ok -eq $false }).Count -eq 0)
    $leNow = $script:LastError
    if (-not $leNow -and $prev -and $prev.last_error -and $prev.last_error.at) { try { if (((Get-Date) - [datetime]$prev.last_error.at).TotalHours -lt 24) { $leNow = @{ code = [string]$prev.last_error.code; message = [string]$prev.last_error.message; step = [string]$prev.last_error.step; at = [string]$prev.last_error.at } } } catch { } }
    $up = 0; try { $up = [int]((Get-Date) - (Get-CimInstance Win32_OperatingSystem).LastBootUpTime).TotalHours } catch { }
    $ips = @(Local-Ips)
    $nat = $null; if ($script:PublicIp -and $ips.Count -gt 0) { $nat = (-not ($ips -contains $script:PublicIp)) }
    $body = @{ version = $AgentVersion; ok = $allOk; windows = [Environment]::OSVersion.VersionString; checks = $script:Checks; last_error = $leNow; repairs = @($script:Repairs);
               local_ips = $ips; clock_skew_s = $script:ClockSkew; disk_free_mb = $free; behind_nat = $nat; rd_id = $rdId; uptime_h = $up; boot = ($up -lt 1) }
    if ($serverOk) {
        try {
            $replyH = Ask-Server 'health' $body 'node'
            if ($replyH.ok) {
                Say ('    reported to the server (tunnel_up=' + $replyH.tunnel_up + ', rd_online=' + $replyH.rd_online + ')')
                if ((Test-Inject 'PCR-E062') -or (Agent-Update-Needed ([string]$replyH.agent_latest))) { $pendingUpdate = @{ latest = [string]$replyH.agent_latest; sha = [string]$replyH.agent_sha256 } }     # انجامش آخرِ کار است (پایین)
                if (Sync-CtlKeys @($replyH.ctl_pubkeys)) { Repaired 'the owner''s controller keys were updated from the server' }
                if (Sync-DirectAllow @($replyH.direct_allow)) { Repaired ('the fixed-IP firewall now also allows the owner''s computer: ' + (Get-Settings).allow_extra) }
                if ($replyH.rd -and $replyH.rd.key -and $RdKey -and ([string]$replyH.rd.key -ne (Rd-Server).key -or [int]$replyH.rd.port -ne (Rd-Server).port -or [string]$replyH.rd.host -ne (Rd-Server).host)) {
                    $set = Get-Settings; $set.rd_override = @{ host = [string]$replyH.rd.host; port = [int]$replyH.rd.port; relay = [int]$replyH.rd.relay; key = [string]$replyH.rd.key }; Save-Settings $set
                    if ($ri -and (Test-Path -LiteralPath $RdPath)) { Write-RdConfig ([string]$ni.user) $set.direct_rd; Svc 'Restart' $RdService; Repaired 'the RustDesk server settings changed on the server: applied' }
                }
                if ((($ri -and $ri.id) -or $DryRun) -and (($replyH.rd_online -eq $false) -or (Test-Inject 'PCR-E037')) -and (Rd-LogKeyMismatch)) {
                    $o = Report-Error 'PCR-E037' 'RustDesk: Key mismatch (the server key differs from the client''s settings)' 'agent: RustDesk key'
                    if ($o.auto -or $o.fix) { if (Apply-Fix $o) { Repaired 'RustDesk2.toml was rewritten with the server key (Key mismatch)' } }
                }
                if ($ri -and $ri.id -and $replyH.rd_online -eq $false -and (Test-Path -LiteralPath $RdPath)) {
                    Svc 'Restart' $RdService; if (-not $DryRun) { Start-Sleep -Seconds 6 }
                    try { $hkp = Join-Path $SshData 'ssh_host_ed25519_key.pub'; $hk = $(if (Test-Path -LiteralPath $hkp) { (((Get-Content -LiteralPath $hkp -Raw).Trim() -split ' ')[0..1]) -join ' ' } else { '' })
                          [void](Register-Rd ([string]$ni.name) $hk ([string]$ri.id) ([string]$ri.password) 'node'); Repaired 'RustDesk was restarted and registered again (the server did not see it online)' } catch { [void](Report-Error 'PCR-E036' $_.Exception.Message 'agent: RustDesk registration') }
                }
            }
        } catch { [void](Report-Error 'PCR-E060' $_.Exception.Message 'agent: report to the server') }
    }
    # ۸ب) به‌روزرسانیِ خودکارِ عامل (v2.2) — آخرِ همهٔ کارها، تا اگر خطِ پرتلفات گرفتنِ فایل را کند کرد، گزارش و تعمیرهای بالا انجام شده باشند.
    #     فقط agent.ps1: SHA-256 + selfcheck + پشتیبان؛ شکست ⇒ PCR-E062 و فایلِ فعلی می‌ماند. اثرش از اجرای بعدیِ ۵ دقیقه‌ای است.
    if ($pendingUpdate) {
        try {
            if (Update-Agent $pendingUpdate.latest $pendingUpdate.sha) {
                Repaired ('the agent was updated ' + $AgentVersion + ' -> ' + $pendingUpdate.latest + ' (active from the next run); a copy of the old one is agent.prev.ps1')
                [void](Update-DesktopCopy $pendingUpdate.latest)
            }
        } catch { [void](Report-Error 'PCR-E062' $_.Exception.Message 'agent: self-update') }
        if ($script:LastError -and (-not $leNow -or [string]$script:LastError.at -ne [string]$leNow.at)) { $leNow = $script:LastError }
    }
    # ۹) وضع را برای بارِ بعد و برای پنل نگه می‌دارد؛ اگر خطای تازه‌ای هست، لاگ و عیب‌یابی را هم می‌فرستد
    $stat = @{ at = (Get-Date).ToString('s'); ok = $allOk; checks = $script:Checks; last_error = $leNow; repairs = @($script:Repairs); agent_version = $AgentVersion; server_reached = $serverOk }
    $newErr = ($leNow -and (-not $prev -or -not $prev.last_error -or [string]$prev.last_error.at -ne [string]$leNow.at))
    # همان خطا (همان کد) حداکثر ساعتی یک بار لاگ می‌فرستد (روی خطِ پرتلفات هر ۵ دقیقه ۳۰ کیلوبایت لاگ فرستادنِ تکراری بی‌فایده بود)
    $sendIt = $newErr
    if ($newErr -and $prev -and $prev.diag_at -and ([string]$prev.diag_code -eq [string]$leNow.code)) { try { if (((Get-Date) - [datetime]$prev.diag_at).TotalMinutes -lt 60) { $sendIt = $false } } catch { } }
    if ($sendIt) { $stat.diag_at = $stat.at; $stat.diag_code = [string]$leNow.code } elseif ($prev) { $stat.diag_at = [string]$prev.diag_at; $stat.diag_code = [string]$prev.diag_code }
    W-Text $sp ($stat | ConvertTo-Json -Compress -Depth 6) $Utf8
    if ($serverOk -and -not $noDiag -and ($sendIt -or $env:PCR_FORCE_DIAG -eq '1')) { [void](Send-Diag 'agent') }
    Say ('health: ' + $(if ($allOk) { 'everything is fine' } else { 'something is still wrong (see above)' }))
    if ($interactive -and (Can-Ask)) { Show-HealthResult $allOk }
    return $(if ($allOk) { 0 } else { 2 })
}

# پنجرهٔ کوتاهِ نتیجهٔ «بررسی و تعمیر»: هر بررسی ✔/✘، و برای هر خطا متنِ فارسیِ کامل (چه شد/چه کنید) + «درستش کن».
function Show-HealthResult($allOk) {
    $lines = @()
    foreach ($k in $script:Checks.Keys) { $c = $script:Checks[$k]; $lines += ($(if ($c.ok) { '✔ ' } else { '✘ ' }) + $k + $(if ($c.detail) { ' — ' + $c.detail } else { '' })) }
    if ($script:Repairs.Count -gt 0) { $lines += ''; $lines += 'کارهایی که خودکار درست شد:'; foreach ($r in $script:Repairs) { $lines += ('  • ' + $r) } }
    foreach ($e in $script:Errors) { $lines += ''; $lines += (Fa-Lines $e) }
    $f = New-Dark 'PC Remote - بررسی و تعمیر' 700 520
    $t = Add-Lbl $f $(if ($allOk) { 'همه‌چیز سالم است' } else { 'هنوز مشکلی هست' }) 18 14 660
    $t.Font = New-Object Drawing.Font('Tahoma', 13, [Drawing.FontStyle]::Bold); $t.ForeColor = $(if ($allOk) { [Drawing.Color]::FromArgb(86, 217, 138) } else { [Drawing.Color]::FromArgb(249, 138, 138) }); $t.Size = New-Object Drawing.Size(660, 34)
    $b = Add-Box $f ($lines -join "`r`n") 18 54 664 $true 390; $b.ReadOnly = $true
    Add-Btn $f 'بستن' 522 462 160 { $f.Close() } | Out-Null
    $null = Show-Or-Shoot $f 'health-result'
}

# ---------------------------------------------------------------- تعمیرها («درستش کن») -------------------------------------------
# اجرای یک تعمیرِ نام‌دار (شناسه‌ها در windows/errors.json: فیلدِ fix). برمی‌گرداند موفقیت. در dryrun فقط می‌گوید چه می‌کرد.
function Fix-Action($id, $err) {
    switch ($id) {
        'resync-time' {
            if ($DryRun) { Dry 'start the Windows Time service and run: w32tm /resync /force'; return $true }
            Start-Service w32time -ErrorAction SilentlyContinue
            $r = Run-Native 'w32tm.exe' '/resync /force' $null 60
            return ($r.Code -eq 0)
        }
        'flush-dns' {
            if ($DryRun) { Dry 'ipconfig /flushdns'; return $true }
            $r = Run-Native 'ipconfig.exe' '/flushdns' $null 30; return ($r.Code -eq 0)
        }
        'defender-exclude' {
            if ($DryRun) { Dry ('Add-MpPreference -ExclusionPath ' + $Root + ', RustDesk, OpenSSH'); return $true }
            Add-MpPreference -ExclusionPath @($Root, (Join-Path $env:ProgramFiles 'RustDesk'), (Join-Path $env:ProgramFiles 'OpenSSH')) -ErrorAction Stop
            return $true
        }
        'install-openssh' {
            if ($DryRun) { Dry 'install the OpenSSH server again: Windows feature, else the copy from the server'; return $true }
            Ensure-Sshd; return $true
        }
        'restart-sshd' {
            if ($DryRun) { Dry 'rewrite sshd_config (keys only, 127.0.0.1) and restart the sshd service'; return $true }
            Configure-Sshd ([int](Get-Settings).direct_ssh); Svc 'Start' 'sshd'; return $true
        }
        'reconfigure-sshd' {
            if ($DryRun) { Dry 'rewrite sshd_config, the administrator keys + their permissions, restart sshd'; return $true }
            Configure-Sshd ([int](Get-Settings).direct_ssh)
            $nj = Join-Path $Root 'node.json'
            if (Test-Path -LiteralPath $AdminKeys) { Lock-Down $AdminKeys }
            Lock-Down $Root; foreach ($f in @('tunnel_key', 'known_hosts', 'tunnel.cmd')) { if (Test-Path -LiteralPath (Join-Path $Root $f)) { Lock-Down (Join-Path $Root $f) } }
            return $true
        }
        'restart-tunnel' { Restart-Tunnel; return $true }          # فقط ssh ِ خودِ تونلِ PC Remote (Get-TunnelProcs)
        'restart-rustdesk' {
            if ($DryRun) { Dry 'write RustDesk2.toml again, then restart the RustDesk service (install the service if it is missing)'; return $true }
            $ni = Node-Info
            if (Test-Path -LiteralPath $RdPath) {
                if (-not (Get-Service $RdService -ErrorAction SilentlyContinue)) { $null = Run-Native $RdPath '--install-service' $null 60; Start-Sleep -Seconds 4 }
                Write-RdConfig $(if ($ni) { [string]$ni.user } else { '' }) ([int](Get-Settings).direct_rd)
                Svc 'Restart' $RdService; Start-Sleep -Seconds 4
                return [bool](Get-Service $RdService -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Running' })
            }
            return $false
        }
        'lock-keys' {
            if ($DryRun) { Dry 'lock down the key files again (only Administrators + SYSTEM)'; return $true }
            foreach ($f in @('tunnel_key', 'known_hosts', 'tunnel.cmd', 'node.json', 'rd.json', 'agent.ps1')) { if (Test-Path -LiteralPath (Join-Path $Root $f)) { Lock-Down (Join-Path $Root $f) } }
            Restart-Tunnel; return $true
        }
        'recreate-task' {
            if ($DryRun) { Dry 'register the tunnel task and the health task again'; return $true }
            Register-TunnelTask; Install-Agent; Register-HealthTask; return $true
        }
        'start-firewall' {
            if ($DryRun) { Dry 'start the Windows Firewall service (MpsSvc)'; return $true }
            Start-Service MpsSvc -ErrorAction Stop; return $true
        }
        'free-disk' { Open-Url 'ms-settings:storagesense'; return $false }
        'elevate' {
            if ($DryRun -or $NoGui) { Dry 'ask Windows again for Administrator rights (UAC) and run this file again'; return $true }
            $a = "$env:PCR_ARGS".Trim()
            if ($a) { Start-Process -FilePath $env:PCR_SELF -ArgumentList $a -Verb RunAs } else { Start-Process -FilePath $env:PCR_SELF -Verb RunAs }
            exit 3
        }
        'retry' { return $true }
        default { Log 'WARN' ('unknown fix ' + $id); return $false }
    }
}

# ---------------------------------------------------------------- خلاصه، راهنما، پوشه، پنل ----------------------------------------
# متنِ فارسیِ «پوستهٔ پیش‌فرضِ OpenSSH روی PowerShell شد» برای خلاصه و راهنما: مقدارِ قبلی (از ssh-prior.json) و راهِ برگرداندن. (v2.2: این تغییر پیش‌تر بی‌خبر بود.)
function Shell-Note {
    $before = ''
    $pf = Join-Path $Root 'ssh-prior.json'
    if (Test-Path -LiteralPath $pf) {
        try { $j = Get-Content -LiteralPath $pf -Raw -Encoding UTF8 | ConvertFrom-Json; $before = $(if ($j.had_default_shell) { 'قبلاً: ' + [string]$j.default_shell } else { 'قبلاً چیزی تنظیم نشده بود، یعنی cmd.exe' }) } catch { }
    }
    return ('«پوستهٔ پیش‌فرضِ» سرورِ SSH ِ این کامپیوتر روی PowerShell تنظیم شد' + $(if ($before) { ' (' + $before + ')' } else { '' }) + '؛ پس هر فرمانی که از راهِ دور (pc NAME run ...) می‌فرستید باید PowerShell باشد، نه cmd. با «PC-Remote-Setup.bat remove» به حالتِ قبل برمی‌گردد.')
}

# جدولِ HTMLِ همهٔ کدهای خطای «کامپیوتر» (از فهرستِ داخلِ همین فایل): کد، عنوان، چه کنید. برای راهنما (آفلاین).
function Code-TableHtml {
    $rows = ''
    foreach ($k in ($script:ErrCatalog.Keys | Sort-Object)) {
        $e = $script:ErrCatalog[$k]
        if ($e.area -ne 'setup') { continue }
        $rows += '<tr><td>' + (Esc $e.code) + '</td><td><b>' + (Esc $e.title) + '</b><br>' + (Esc $e.todo) + '</td></tr>'
    }
    return $rows
}

# فهرستِ «✔/✘/ℹ» ِ خلاصهٔ نهایی ← آرایه‌ای از @{kind=good|bad|note; text=متنِ فارسی}. از $script:Checks و $script:Summary و خطاها ساخته می‌شود.
function Build-Summary {
    $l = New-Object System.Collections.Generic.List[object]
    # یک سطرِ خلاصه (نوع good|bad|note + متن) به فهرست می‌افزاید.
    function Add-Item($kind, $text) { $l.Add(@{ kind = $kind; text = $text }) }
    $c = $script:Checks
    # آیا بررسیِ سلامتِ $k موفق بوده؟
    function Ok-Of($k) { return ($c -and $c.Contains($k) -and $c[$k].ok) }
    Add-Item $(if (Ok-Of 'sshd') { 'good' } else { 'bad' }) 'سرویسِ OpenSSH (خطِ فرمان و فایل) نصب و روشن است'
    Add-Item $(if (Ok-Of 'tunnel') { 'good' } else { 'bad' }) 'تونلِ رمزشده به سرور برقرار است (سرور به این کامپیوتر می‌رسد)'
    Add-Item $(if (Ok-Of 'admin_login') { 'good' } else { 'bad' }) 'مدیر از راهِ تونل می‌تواند وارد شود (آزموده شد)'
    $ri = Rd-Info
    $rdIns = ($script:Summary['rustdesk-installed'] -eq 'ok')
    if ($script:Summary['rustdesk-installed'] -eq 'skipped') { Add-Item 'note' 'تصویرِ گرافیکی (RustDesk) انجام نشد: سرور هنگامِ ساختنِ فایل کلیدِ RustDesk نداشت' }
    else {
        Add-Item $(if ($rdIns -and (Ok-Of 'rustdesk_service')) { 'good' } else { 'bad' }) 'RustDesk (تصویرِ گرافیکی) نصب و سرویسش روشن است'
        Add-Item $(if ($script:Summary['rustdesk-password'] -eq 'ok') { 'good' } else { 'bad' }) 'رمزِ دائمیِ دسترسیِ بی‌حضور ساخته و تنظیم شد'
        Add-Item $(if ($script:Summary['rustdesk-registered'] -eq 'ok') { 'good' } else { 'bad' }) ('RustDesk در سرورِ ما ثبت شد و آنلاین دیده می‌شود' + $(if ($ri -and $ri.id) { ' (شناسه: ' + $ri.id + ')' } else { '' }))
    }
    Add-Item $(if ($script:Summary['agent'] -eq 'ok' -and (Ok-Of 'agent')) { 'good' } else { 'bad' }) 'تعمیرِ خودکار فعال است (هر ۵ دقیقه و هنگامِ روشن شدنِ ویندوز؛ گزارش به سرور)'
    if ($script:IpNote) { Add-Item 'note' $script:IpNote }
    if ($script:Summary -and $script:Summary['re-enrolled'] -eq 'yes') { Add-Item 'note' 'این کامپیوتر از قبل روی سرور ثبت بود (نصبِ قبلی یا ثبتِ دستی)؛ ثبتش به‌روز شد و خطِ قدیمیِ تونل جایگزین شد (کدِ اطلاعاتی PCR-E042).' }
    Add-Item 'note' (Shell-Note)
    return $l
}

# صفحهٔ HTML ِ راهنما را می‌نویسد (وضعیت، خلاصه، شناسه، RustDesk، IP ثابت، خطاهای فارسی، عیب‌یابی) و مسیرِ نسخه‌ای را برمی‌گرداند که مرورگر باز می‌کند.
function Write-GuideFile($status, $name) {
    if (-not $name) { $ni = Node-Info; if ($ni) { $name = $ni.name } }
    if (-not $name) { $name = '(not registered yet)' }
    $h = Local-Health
    switch ($status) {
        'ok'    { $bc = 'ok';    $bt = 'وصل است';      $bd = 'سرور به این کامپیوتر می‌رسد. کارِ دیگری لازم نیست.' }
        'local' { $bc = 'local'; $bt = 'آمادهٔ اتصال';  $bd = 'تنظیماتِ این کامپیوتر انجام شده؛ وصل‌بودنِ نهایی را سرور می‌داند.' }
        default { $bc = 'err';   $bt = 'هنوز کاملاً وصل نشده'; $bd = 'بخشی از کار انجام نشد؛ خطاهای پایین (با کد) را ببینید. عاملِ تعمیر هم هر ۵ دقیقه دوباره تلاش می‌کند.' }
    }
    $sum = ''
    foreach ($it in (Build-Summary)) { $sum += ('<li class="' + $it.kind + '">' + (Esc $it.text) + '</li>') }
    $err = ''
    foreach ($e in $script:Errors) {
        $err += '<div class="card"><div class="errbox"><b class="code">' + (Esc $e.code) + '</b> ' + (Esc $e.title) + '<br>' +
                '<b>چه شد:</b> ' + (Esc $e.what) + '<br><b>علتِ احتمالی:</b> ' + (Esc $e.cause) + '<br><b>چه کنید:</b> ' + (Esc $e.todo)
        if ($e.install_text) { $err += '<br><b>چه نصب شود:</b> ' + (Esc $e.install_text) + $(if ($e.install_url) { ' — <code>' + (Esc $e.install_url) + '</code>' } else { '' }) }
        if ($e.fix_label) { $err += '<br><b>«درستش کن»:</b> ' + (Esc $e.fix_label) + $(if ($e.auto) { ' (عاملِ تعمیر خودش انجام می‌دهد)' } else { ' (در پنجرهٔ خطا یا «بررسی و تعمیر»)' }) }
        if ($e.detail) { $err += '<div class="tech">' + (Esc ('step: ' + $e.step + "`n" + $e.detail)) + '</div>' }
        $err += '</div></div>'
    }
    $ri = Rd-Info
    $rdid = $(if ($ri -and $ri.id) { [string]$ri.id } else { '—' })
    $rdst = $(if ($h.rustdesk) { 'روشن' } else { 'خاموش یا نصب نشده' })
    $html = $GuideTemplate.
        Replace('@@BC@@', $bc).Replace('@@BADGE@@', $bt).Replace('@@BADGEDESC@@', $bd).Replace('@@SUMMARY@@', $sum).
        Replace('@@NAME@@', (Esc $name)).
        Replace('@@RDID@@', (Esc $rdid)).Replace('@@RDSTATE@@', $rdst).Replace('@@RDFILE@@', (Esc (Join-Path $Root 'rd.json'))).
        Replace('@@IPNOTE@@', (Esc $(if ($script:IpNote) { $script:IpNote } else { 'نوعِ IP هنوز سنجیده نشده.' }))).
        Replace('@@DIRECT@@', (Esc (Direct-Text))).
        Replace('@@SSHD@@', $(if ($h.sshd) { 'روشن' } else { 'خاموش' })).
        Replace('@@TASK@@', $(if ($h.tunnel) { 'فعال' } else { 'نیست' })).
        Replace('@@AGENT@@', $(if ($h.agent) { 'فعال' } else { 'نیست' })).
        Replace('@@LOG@@', (Esc (Join-Path $Root 'logs'))).
        Replace('@@SHELLNOTE@@', (Esc (Shell-Note))).Replace('@@CODETABLE@@', (Code-TableHtml)).Replace('@@CODECOUNT@@', [string]@($script:ErrCatalog.Values | Where-Object { $_.area -eq 'setup' }).Count).
        Replace('@@ERR@@', $err).
        Replace('@@WHEN@@', (Get-Date).ToString('yyyy-MM-dd HH:mm'))
    $guide = Join-Path $Root 'guide.html'
    if ($DryRun) {
        Dry ('write the guide page ' + $guide + ' and the public copy')
        if ($env:PCR_LOG_DIR) { [IO.File]::WriteAllText((Join-Path $env:PCR_LOG_DIR 'guide-preview.html'), $html, $Utf8) }
        return $guide
    }
    try { [IO.File]::WriteAllText($guide, $html, $Utf8) } catch { $guide = $null }
    # پوشهٔ C:\ProgramData\PCRemote فقط برای مدیرهاست و مرورگرِ کاربر guide.html را آنجا باز نمی‌کند (۲۰۲۶-۱۱-۱۱ «باز نمیشد»).
    # نسخهٔ روی دسکتاپِ عمومی را همه می‌خوانند؛ همان را برمی‌گردانیم تا Open-Guide صفحه‌ای نشان دهد که مرورگر بتواند باز کند.
    $public = Join-Path $env:PUBLIC 'Desktop\PC Remote - Guide.html'
    try { [IO.File]::WriteAllText($public, $html, $Utf8); return $public } catch {}
    return $guide
}

# راهنما را می‌سازد و در مرورگر باز می‌کند (در dryrun/silent باز نمی‌کند).
function Open-Guide($status, $name) {
    $g = Write-GuideFile $status $name
    if ($g -and -not $DryRun -and -not $Silent -and -not $NoGui) { try { Start-Process $g } catch {} }
}

# کارِ زمان‌بندی‌شدهٔ تونل را روشن/خاموش می‌کند (با روشن شدنِ ویندوز وصل شود یا نه). انتخابِ کاربر در settings.json می‌ماند تا عاملِ تعمیر آن را برنگرداند.
function Set-AutoStart($on) {
    try {
        $s = Get-Settings; $s.autostart_off = (-not $on); Save-Settings $s
        if ($on) {
            Enable-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction Stop | Out-Null
            Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
        } else {
            Disable-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction Stop | Out-Null
        }
        return $true
    } catch { return $false }
}

# پوشهٔ «PC Remote» را روی دسکتاپِ عمومی می‌سازد (نسخهٔ این فایل «بدونِ کلیدِ دعوت»، PC Remote.bat، راهنما، متنِ راهنما) و مسیرش را برمی‌گرداند.
function Build-Folder {
    $dir = Join-Path $env:PUBLIC 'Desktop\PC Remote'
    if ($DryRun) { Dry ('build the folder ' + $dir + ' (setup copy WITHOUT the invitation key, PC Remote.bat, guide, readme)'); return $dir }
    try {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        # دسکتاپِ عمومی را همه می‌بینند: کلیدِ دعوت از نسخهٔ آن‌جا برداشته می‌شود (برای «بررسی و تعمیر» لازم نیست؛ آن با کانالِ کامپیوتر کار می‌کند)
        $self = $env:PCR_SELF
        if ($self -like '*.ps1') { $self = $null }
        if ($self) {
            $txt = [IO.File]::ReadAllText($self)
            $txt = [regex]::Replace($txt, "\`$EnrollKeyB64 = '[^']*'", "`$EnrollKeyB64 = ''")
            [IO.File]::WriteAllText((Join-Path $dir 'PC-Remote-Setup.bat'), $txt.Replace("`r`n", "`n").Replace("`n", "`r`n"), $Utf8)
        }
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

# پنجرهٔ کنترلِ فارسی (راست‌به‌چپ، تیره): وضعیت، سلامتِ آخرین گزارش، بررسی و تعمیر، ارسالِ لاگ، وصل/قطعِ تونل، شروعِ خودکار، حالتِ IP ثابت، حذفِ کامل.
function Show-Panel {
    Ensure-WinForms
    $ni = Node-Info
    $name = if ($ni) { [string]$ni.name } else { '-' }
    $fg = [Drawing.Color]::FromArgb(230, 232, 238)
    $muted = [Drawing.Color]::FromArgb(154, 160, 166)
    $st = Get-Settings

    $f = New-Object Windows.Forms.Form
    $f.Text = 'PC Remote'
    $f.ClientSize = New-Object Drawing.Size(540, 790)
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
    $hlbl = PL $f '' 18 132 500 10 $false $muted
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
        $sj = $null; $spp = Join-Path $Root 'status.json'
        if (Test-Path -LiteralPath $spp) { try { $sj = Get-Content -LiteralPath $spp -Raw -Encoding UTF8 | ConvertFrom-Json } catch { } }
        $hlbl.Text = 'تعمیرِ خودکار: ' + $(if ($h.agent) { 'فعال' } else { 'غیرفعال' }) + $(if ($sj) { '   ·   آخرین بررسی ' + $sj.at + ' ← ' + $(if ($sj.ok) { 'سالم' } else { 'مشکل دارد' }) } else { '' })
    }
    & $refresh

    PL $f 'کنترل' 18 172 300 10 $true $muted | Out-Null
    PB $f 'بررسی و تعمیر (همین الان)' 18 198 250 { [void](Run-Health $true); & $refresh } | Out-Null
    PB $f 'نمایش راهنما' 280 198 240 { Open-Guide 'local' $name } | Out-Null
    PB $f 'وصل کن (الان)' 18 244 250 { Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue; & $refresh } | Out-Null
    PB $f 'قطع کن (الان)' 280 244 240 { Stop-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue; & $refresh } | Out-Null
    PB $f 'ارسالِ لاگ به سرور' 18 290 250 { $ok = Send-Diag 'manual'; [void][Windows.Forms.MessageBox]::Show($(if ($ok) { 'لاگ و اطلاعاتِ عیب‌یابی به سرور فرستاده شد (روی سرور: pc doctor ' + $name + ' --log).' } else { 'فرستاده نشد؛ اینترنت را بررسی کنید. لاگ روی همین کامپیوتر هست.' }), 'PC Remote') } | Out-Null
    PB $f 'باز کردنِ پوشهٔ لاگ' 280 290 240 { try { Start-Process explorer.exe -ArgumentList ('"' + (Join-Path $Root 'logs') + '"') } catch { } } | Out-Null

    PL $f 'تنظیمات' 18 342 300 10 $true $muted | Out-Null
    $auto = New-Object Windows.Forms.CheckBox
    $auto.Text = 'با روشن شدنِ ویندوز خودش وصل شود'
    $auto.Location = New-Object Drawing.Point(18, 370)
    $auto.Size = New-Object Drawing.Size(500, 26)
    $auto.ForeColor = $fg
    try { $t = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue; $auto.Checked = ($t -and $t.State -ne 'Disabled') } catch {}
    $auto.Add_Click({ [void](Set-AutoStart $auto.Checked); & $refresh })
    $f.Controls.Add($auto)
    PL $f ('سرور:  ' + $HostName) 18 400 500 9 $false $muted | Out-Null

    PL $f 'حالتِ IP ثابت (اختیاری؛ پیش‌فرض خاموش)' 18 438 500 10 $true $muted | Out-Null
    $cSsh = New-Object Windows.Forms.CheckBox
    $cSsh.Text = 'SSH روی پورتِ'
    $cSsh.Location = New-Object Drawing.Point(18, 468); $cSsh.Size = New-Object Drawing.Size(250, 26); $cSsh.ForeColor = $fg
    $cSsh.Checked = ($st.direct_ssh -gt 0)
    $f.Controls.Add($cSsh)
    $tSsh = New-Object Windows.Forms.TextBox
    $tSsh.Location = New-Object Drawing.Point(280, 468); $tSsh.Size = New-Object Drawing.Size(110, 26)
    $tSsh.Text = $(if ($st.direct_ssh -gt 0) { [string]$st.direct_ssh } else { '2222' })
    $f.Controls.Add($tSsh)
    $cRd = New-Object Windows.Forms.CheckBox
    $cRd.Text = 'RustDesk مستقیم روی پورتِ'
    $cRd.Location = New-Object Drawing.Point(18, 500); $cRd.Size = New-Object Drawing.Size(250, 26); $cRd.ForeColor = $fg
    $cRd.Checked = ($st.direct_rd -gt 0)
    $f.Controls.Add($cRd)
    $tRd = New-Object Windows.Forms.TextBox
    $tRd.Location = New-Object Drawing.Point(280, 500); $tRd.Size = New-Object Drawing.Size(110, 26)
    $tRd.Text = $(if ($st.direct_rd -gt 0) { [string]$st.direct_rd } else { '21118' })
    $f.Controls.Add($tRd)
    PL $f 'فقط از این آدرس‌ها (خالی = همه؛ با ویرگول جدا کنید):' 18 532 500 9 $false $muted | Out-Null
    $tFrom = New-Object Windows.Forms.TextBox
    $tFrom.Location = New-Object Drawing.Point(18, 558); $tFrom.Size = New-Object Drawing.Size(500, 26)
    $tFrom.Text = [string]$st.allow_from
    $f.Controls.Add($tFrom)
    PB $f 'اعمالِ حالتِ IP ثابت' 18 592 500 {
        $ssh = 0; $rd = 0
        if ($cSsh.Checked) { [void][int]::TryParse($tSsh.Text, [ref]$ssh) }
        if ($cRd.Checked) { [void][int]::TryParse($tRd.Text, [ref]$rd) }
        if (($cSsh.Checked -and ($ssh -lt 1 -or $ssh -gt 65535)) -or ($cRd.Checked -and ($rd -lt 1 -or $rd -gt 65535))) {
            [void][Windows.Forms.MessageBox]::Show('شمارهٔ پورت باید بین ۱ تا ۶۵۵۳۵ باشد.', 'PC Remote'); return
        }
        $r = Apply-Direct $ssh $rd $tFrom.Text.Trim()
        [void][Windows.Forms.MessageBox]::Show($(if ($r) { 'انجام شد.' } else { 'انجام نشد؛ پیامِ خطا (با کد) در لاگِ برنامه است.' }), 'PC Remote')
        & $refresh
    } | Out-Null

    PL $f 'حذف' 18 648 300 10 $true $muted | Out-Null
    $rm = PB $f 'قطعِ کاملِ دسترسی (حذف)' 18 674 500 {
        if ([Windows.Forms.MessageBox]::Show('همهٔ دسترسی از راه دور برداشته شود؟', 'PC Remote', [Windows.Forms.MessageBoxButtons]::YesNo) -eq [Windows.Forms.DialogResult]::Yes) {
            Start-Process $env:PCR_SELF -ArgumentList 'remove'
            $f.Close()
        }
    }
    $rm.BackColor = [Drawing.Color]::FromArgb(74, 30, 30)

    PB $f 'تازه‌سازی وضعیت' 18 722 250 { & $refresh } | Out-Null
    PB $f 'بستن' 280 722 240 { $f.Close() } | Out-Null

    if ($DryRun -or $Silent -or $NoGui) { Dry 'would show the control panel here'; $f.Dispose(); return 0 }
    if ($env:PCR_SHOT_DIR) { $null = Show-Or-Shoot $f 'panel'; return 0 }
    [void]$f.ShowDialog()
    return 0
}

# پنجرهٔ «خلاصهٔ نهایی» بعد از راه‌اندازی: ✔/✘ برای هر بخش + (برای هر خطا) متنِ فارسیِ کامل؛ دکمه‌های «درستش کن» (تعمیرِ همهٔ خطاهای قابل‌تعمیر و بررسیِ دوباره)،
# «باز کردنِ راهنما» و «بستن». در dryrun/silent فقط خلاصه را چاپ می‌کند.
function Show-Summary($status, $name) {
    $items = Build-Summary
    $lines = @()
    foreach ($it in $items) { $lines += ($(if ($it.kind -eq 'good') { '✔ ' } elseif ($it.kind -eq 'bad') { '✘ ' } else { 'ℹ ' }) + $it.text) }
    $ri = Rd-Info
    $lines += ''
    $lines += ('نامِ این کامپیوتر روی سرور: ' + $name)
    if ($ri -and $ri.id) { $lines += ('شناسهٔ RustDesk: ' + $ri.id + '   ·   رمزِ دائمی: ساخته شد و فقط نزدِ مدیر است (روی سرور: pc ' + $name + ' gui ؛ روی این کامپیوتر: ' + (Join-Path $Root 'rd.json') + ' فقط برای Administrator ها)') }
    $lines += ('چطور وصل شوم: روی سرور  pc ' + $name + '  (خطِ فرمان)،  pc ' + $name + ' gui  (تصویر)،  pc doctor ' + $name + '  (عیب‌یابی)؛ یا برنامهٔ PC-Remote-Controller روی رایانهٔ مالک.')
    $errs = @($script:Errors | Where-Object { $_.severity -ne 'info' })
    foreach ($e in $errs) { $lines += ''; $lines += (Fa-Lines $e) }
    if ($DryRun -or $Silent -or -not (Can-Ask)) {
        foreach ($ln in $lines) { Say ('[summary] ' + $ln) }
        if ($env:PCR_SHOT_DIR -and -not $Silent) { } else { return }
    }
    $good = ($errs.Count -eq 0)
    $f = New-Dark 'PC Remote - نتیجه' 760 600
    $t = Add-Lbl $f $(if ($good) { 'همه‌چیز آماده است' } else { 'راه‌اندازی تمام شد، ولی چند مورد نیاز به توجه دارد' }) 18 14 720
    $t.Font = New-Object Drawing.Font('Tahoma', 13, [Drawing.FontStyle]::Bold); $t.ForeColor = $(if ($good) { [Drawing.Color]::FromArgb(86, 217, 138) } else { [Drawing.Color]::FromArgb(240, 190, 90) }); $t.Size = New-Object Drawing.Size(720, 34)
    $b = Add-Box $f ($lines -join "`r`n") 18 54 724 $true 440; $b.ReadOnly = $true; $b.Font = New-Object Drawing.Font('Tahoma', 10)
    $fixable = @($errs | Where-Object { $_.fix -and $_.fix -ne 'retry' })
    $script:SumFix = $false
    $x = 18
    if ($fixable.Count -gt 0) { $bf = Add-Btn $f 'درستش کن (و دوباره بررسی کن)' $x 512 240 { $script:SumFix = $true; $f.Close() }; $bf.BackColor = [Drawing.Color]::FromArgb(25, 78, 49); $x += 250 }
    Add-Btn $f 'باز کردنِ راهنما' $x 512 200 { Open-Guide 'local' $name } | Out-Null
    Add-Btn $f 'بستن' 582 512 160 { $f.Close() } | Out-Null
    $null = Show-Or-Shoot $f 'summary'
    if ($script:SumFix) {
        foreach ($e in $fixable) { [void](Apply-Fix $e) }
        $script:Errors.Clear()
        [void](Run-Health $true)
    }
}

# ---------------------------------------------------------------- جریان‌های اصلی -------------------------------------------------
# یک مرحله را با «مدیریتِ خطا» اجرا می‌کند: استثنا ⇒ کدِ شناخته‌شده (Err-Match؛ وگرنه $defaultCode) ⇒ خطای فارسی ⇒ پیشنهادِ «درستش کن / دوباره» (تا ۳ بار).
# مرحلهٔ «critical» که شکست بخورد کلِ راه‌اندازی را با استثنای PCR-ABORT می‌ایستاند؛ وگرنه ادامه می‌دهد. وضع در $script:Summary[$id] می‌ماند.
function Run-Step($id, $title, $defaultCode, $critical, [scriptblock]$body) {
    $code = $defaultCode
    for ($try = 1; $try -le 3; $try++) {
        try { & $body; $script:Summary[$id] = 'ok'; return $true }
        catch {
            $msg = $_.Exception.Message
            if ($msg -like 'PCR-ABORT*') { throw }
            $code = Err-Match $msg 'PCR-E090'                      # ناشناخته ⇒ PCR-E090 (مرحله + پیامِ اصلی + مسیرِ لاگ)؛ $defaultCode فقط راهنمای خواننده است
            $o = Report-Error $code $msg $title
            if ($try -ge 3) { break }
            $act = Decide-Action $o $true
            if ($act -eq 'fix') { [void](Apply-Fix $o); continue }
            if ($act -eq 'retry') { continue }
            break
        }
    }
    $script:Summary[$id] = 'fail:' + $code
    if ($critical) { throw ('PCR-ABORT ' + $code) }
    return $false
}

# جریانِ اصلیِ راه‌اندازی/تعمیر: پیش‌بررسی، sshd، کلیدِ تونل، ثبت در سرور، کلیدهای مدیر، کارِ تونل، RustDesk، تشخیصِ IP، عامل، آزمونِ سرتاسری و خلاصه.
# برمی‌گرداند کدِ خروج (۰ همه خوب، ۲ بخشی کار نکرد، ۱ شکستِ جدی).
function Setup {
    $script:Summary = [ordered]@{}
    $script:Checks = [ordered]@{}; $script:Repairs = New-Object System.Collections.Generic.List[string]
    $script:IpNote = ''
    $ni0 = Node-Info
    $winUser = $(if ($Opt['user']) { $Opt['user'] } elseif ($env:USERNAME -like '*$' -and $ni0) { [string]$ni0.user } else { $env:USERNAME })
    Say ('This computer: ' + $env:COMPUTERNAME + ' (user ' + $winUser + ') -> server ' + $HostName)
    Mk-Dir $Root
    Lock-Down $Root
    W-Text (Join-Path $Root 'known_hosts') ($KnownHosts + "`n") $Utf8
    Lock-Down (Join-Path $Root 'known_hosts')
    $abort = ''
    $result = 'ok'
    $info = $null; $hostKeyLine = ''; $compName = ''
    try {
        if (-not (Run-Preflight)) { throw 'PCR-ABORT preflight' }

        $set = Get-Settings
        if ($Opt['ssh']) { $set.direct_ssh = [int]$Opt['ssh'] }
        if ($Opt['rd']) { $set.direct_rd = [int]$Opt['rd'] }
        if ($Opt['from']) { $set.allow_from = $Opt['from'] }
        [void](Run-Step 'openssh' 'OpenSSH server' 'PCR-E016' $true { Ensure-Sshd })
        [void](Run-Step 'sshd-config' 'sshd configuration' 'PCR-E018' $true { Configure-Sshd ([int]$set.direct_ssh) })

        Say '[3/9] tunnel key'
        $script:TunnelPub = ''; $script:HostKey = ''
        [void](Run-Step 'keys' 'tunnel key' 'PCR-E020' $true {
            $tk = Join-Path $Root 'tunnel_key'
            Inject-Throw 'PCR-E020' 'ssh-keygen failed: cannot write the key'
            if ($DryRun) { Dry ('ssh-keygen -t ed25519 ' + $tk + ' (kept if it already exists)') }
            elseif (-not ((Test-Path -LiteralPath $tk) -and (Test-Path -LiteralPath ($tk + '.pub')))) {
                Remove-Item -LiteralPath $tk, ($tk + '.pub') -Force -ErrorAction SilentlyContinue
                $kg = Find-Tool 'ssh-keygen.exe'
                if (-not $kg) { throw 'ssh-keygen.exe not found' }
                $r = Run-Native $kg ('-q -t ed25519 -N "" -C pc-remote@{0} -f "{1}"' -f $env:COMPUTERNAME, $tk) $null 60
                if ($r.Code -ne 0) { throw ('ssh-keygen failed: ' + $r.Err) }
            }
            Lock-Down $tk
            if ($DryRun) { $script:HostKey = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUNDRYRUN'; $script:TunnelPub = 'ssh-ed25519 AAAA-dry-run' }
            else {
                $script:HostKey = (Get-Content -LiteralPath (Join-Path $SshData 'ssh_host_ed25519_key.pub') -Raw).Trim()
                $script:TunnelPub = (Get-Content -LiteralPath ($tk + '.pub') -Raw).Trim()
            }
        })
        $hostKeyLine = ($script:HostKey -split ' ')[0..1] -join ' '

        Say '[4/9] registering with the server'
        [void](Run-Step 'enroll' 'registering with the server' 'PCR-E022' $true {
            $r = Ask-Server 'enroll' @{ computer = $env:COMPUTERNAME; user = $winUser; windows = [Environment]::OSVersion.VersionString; tunnel_pubkey = $script:TunnelPub; host_key = $script:HostKey } 'invite'
            if (-not $r.ok) { throw ('the server refused: ' + $r.message) }
            $script:Info = $r
            W-Text (Join-Path $Root 'node.json') (@{ name = $r.name; port = $r.port; user = $winUser; at = (Get-Date).ToString('s'); host = [string]$r.host; tunnel_user = [string]$r.tunnel_user } | ConvertTo-Json -Compress) $Utf8
            if ($r.replaced) {      # ثبتِ دوباره روی کامپیوترِ ثبت‌شده (نصبِ قبلی / ثبتِ دستی با همان کلیدِ میزبان): خطِ قدیمیِ تونل جایگزین شد؛ به کاربر بگو
                $script:Summary['re-enrolled'] = 'yes'
                [void](Report-Error 'PCR-E042' ('this computer was already registered on the server (first registered ' + [string]$r.previous + '); ' + [int]$r.old_key_lines + ' old tunnel key line(s) replaced by the new key' + $(if ($r.replaced_key) { ' (the key changed)' } else { ' (same key)' })) 'registering with the server')
            }
        })
        $info = $script:Info; $compName = [string]$info.name

        Say '[5/9] the administrator keys (the server''s, and the owner''s controller)'
        [void](Run-Step 'admin-keys' 'administrator keys' 'PCR-E026' $true {
            $old = @()
            if (Test-Path -LiteralPath $AdminKeys) { $old = [IO.File]::ReadAllLines($AdminKeys) | Where-Object { $_.Trim() -and ($_ -notmatch $KeyMark) -and ($_ -notmatch $CtlMark) } }
            $parts = $info.admin_pubkey.Split(' ')
            $new = @(('{0} {1} {2}' -f $parts[0], $parts[1], $KeyMark))
            foreach ($c in @($info.ctl_pubkeys)) { if ($c) { $new += $c } }
            W-Text $AdminKeys (((@($old) + $new) -join "`n") + "`n") $Utf8
            Lock-Down $AdminKeys
        })

        Say '[6/9] the tunnel (a SYSTEM task from Windows start-up, restarted if it stops)'
        [void](Run-Step 'tunnel-task' 'the tunnel task' 'PCR-E027' $true {
            $ssh = Find-Tool 'ssh.exe'
            W-Text (Join-Path $Root 'tunnel.cmd') (Tunnel-Cmd $ssh $info) ([Text.Encoding]::ASCII)
            Lock-Down (Join-Path $Root 'tunnel.cmd')
            Register-TunnelTask
        })
        Say ''
        Say 'Checking that the server can log in through the tunnel ...'
        $tunnelOk = Run-Step 'tunnel-up' 'the tunnel to the server' 'PCR-E026' $false { [void](Wait-TunnelUp $compName 60) }
        if (-not $tunnelOk) { $result = 'partial (the tunnel did not come up)' } else { Say ('OK - the server reaches this computer as "' + $compName + '".') }

        # بخشِ گرافیکی مستقل است: شکستش هرگز دسترسیِ خطِ فرمانِ بالا را خراب نمی‌کند
        $rdOk = Run-Step 'rustdesk' 'RustDesk (graphical)' 'PCR-E032' $false { $script:RdOnline = (Setup-RustDesk $winUser $hostKeyLine $compName) }
        if ($tunnelOk -and (-not $rdOk -or -not $script:RdOnline) -and $result -eq 'ok') { $result = 'partial (RustDesk is not online yet)' }

        # IP ثابت یا عوض‌شونده؟
        [void](Run-Step 'ip-detect' 'IP type detection' 'PCR-E041' $false {
            $pp = $(if ($Opt['ssh']) { [int]$Opt['ssh'] } elseif ($set.direct_ssh -gt 0) { [int]$set.direct_ssh } else { Pick-ProbePort })
            $d = Detect-Ip $pp
            $script:PublicIp = $(if ($d.ip) { $d.ip } else { $script:PublicIp })
            $nat = $null; $ips = @(Local-Ips); if ($script:PublicIp -and $ips.Count -gt 0) { $nat = (-not ($ips -contains $script:PublicIp)) }
            $set.ip_probe = @{ at = (Get-Date).ToString('s'); reachable = [bool]$d.reachable; ip = $script:PublicIp; port = $pp }
            if ($d.reachable) {
                $script:IpNote = 'IP ِ عمومیِ این کامپیوتر (' + $script:PublicIp + ') از اینترنت در دسترس است ← «IP ثابت/مستقیم» ممکن است. تونل و RustDesk هم برقرارند (هر دو راه باز می‌مانند؛ اگر IP عوض شود تونل بی‌مشکل ادامه می‌دهد و مسیرِ مستقیم خودش به‌روز می‌شود).'
                Say ('    reachable from outside: yes (' + $script:PublicIp + ' port ' + $pp + ')')
                $want = ($Opt['direct'] -eq 'auto')
                if (-not $want -and (Can-Ask)) {
                    Ensure-WinForms
                    $ans = [Windows.Forms.MessageBox]::Show('IP این کامپیوتر (' + $script:PublicIp + ') از اینترنت در دسترس است.' + "`n" + 'می‌خواهید علاوه بر تونل، «دسترسیِ مستقیم» هم روشن شود؟ (فقط از سرورِ شما مجاز می‌شود و فقط با کلید.)' + "`n" + 'اگر «نه» بزنید فقط تونل و RustDesk کار می‌کنند و چیزی باز نمی‌شود.', 'PC Remote', [Windows.Forms.MessageBoxButtons]::YesNo, [Windows.Forms.MessageBoxIcon]::Question, [Windows.Forms.MessageBoxDefaultButton]::Button2)
                    $want = ($ans -eq [Windows.Forms.DialogResult]::Yes)
                }
                if ($want) {
                    $from = $(if ($set.allow_from) { [string]$set.allow_from } elseif ($HostName -match '^[0-9.]+$') { $HostName } else { '' })
                    $set.direct_ssh = $pp; $set.direct_rd = $(if ($set.direct_rd -gt 0) { $set.direct_rd } else { 21118 }); $set.allow_from = $from
                } else { Say '    the direct mode stays off (the default); run  PC-Remote-Setup.bat direct=auto  to turn it on' }
            } else {
                $script:IpNote = 'این کامپیوتر از بیرون مستقیم در دسترس نیست' + $(if ($nat) { ' (پشتِ مودم/NAT است' + $(if ($script:PublicIp) { '؛ IP ِ عمومی ' + $script:PublicIp } else { '' }) + ')' } else { '' }) + ' ← از راهِ تونل و رلیِ سرور وصل می‌شود؛ تغییرِ IP هیچ مشکلی نمی‌سازد.'
                Say '    reachable from outside: no -> the tunnel and the relay are used (this is normal behind a router)'
                [void](Report-Error 'PCR-E041' 'the server could not connect to this computer''s public address' 'IP type detection')
            }
            Save-Settings $set
        })

        Say '[8b/9] fixed-IP mode'
        if ($set.direct_ssh -gt 0 -or $set.direct_rd -gt 0) { if (-not (Apply-Direct $set.direct_ssh $set.direct_rd $set.allow_from)) { $result = 'partial (fixed-IP mode failed)' } }
        else { Say '    off (the default): the computer is reached only through the tunnel and RustDesk''s relay'; Save-Settings $set }

        Say '[9/9] the self-repair agent'
        [void](Run-Step 'agent' 'the self-repair agent' 'PCR-E061' $false {
            Install-Agent
            Register-HealthTask
            if (-not $DryRun) { Start-ScheduledTask -TaskPath $TaskPath -TaskName $HealthTaskName -ErrorAction SilentlyContinue }
        })
    } catch {
        $m = $_.Exception.Message
        if ($m -like 'PCR-ABORT*') { $abort = $m.Substring(10).Trim(); $result = 'fail ' + $abort }
        else { $o = Report-Error (Err-Match $m 'PCR-E090') $m 'setup'; $abort = $o.code; $result = 'fail ' + $m }
    }

    # آزمونِ سرتاسری (همان سنجشِ عامل: sshd، تونل، ورودِ مدیر، RustDesk، عامل) + فرستادنِ لاگ و عیب‌یابی به سرور
    if (-not $abort -or $abort -ne 'preflight') {
        Say ''
        Say 'End-to-end self-test ...'
        try { $null = Run-Health $false $true } catch { [void](Report-Error (Err-Match $_.Exception.Message 'PCR-E090') $_.Exception.Message 'self-test') }
    }
    [void](Send-Diag 'setup')
    $okAll = ($abort -eq '') -and ($script:Summary.Values | Where-Object { $_ -like 'fail*' }).Count -eq 0
    $nm = $(if ($compName) { $compName } else { (Node-Info).name })
    [void](Write-GuideFile $(if ($okAll -and $script:Checks['tunnel'].ok) { 'ok' } else { 'error' }) $nm)
    $dir = Build-Folder
    Say ('The control panel and guide are in the "PC Remote" folder on the desktop:  ' + $dir)
    Say 'Undo at any time:  PC-Remote-Setup.bat remove'
    if ($result -eq 'ok' -and $script:Errors.Count -gt 0 -and ($script:Errors | Where-Object { $_.severity -ne 'info' })) { $result = 'partial (see the errors above)' }
    Say ('PCR-RESULT: ' + $result)
    if (-not $Silent -and -not $DryRun) { Open-Guide $(if ($okAll) { 'ok' } else { 'error' }) $nm }
    Show-Summary $(if ($okAll) { 'ok' } else { 'error' }) $nm
    if ($abort) { return 1 }
    if ($result -like 'partial*') { return 2 }
    return 0
}

# برداشتنِ کاملِ همهٔ آنچه این برنامه ساخته (تونل، عامل، کارها، کلیدها، قاعده‌های فایروال، پیکربندیِ RustDesk؛ RustDesk فقط اگر خودش نصب کرده). برمی‌گرداند کدِ خروج.
function Remove-All {
    Say 'Removing PC Remote ...'
    if ($DryRun) {
        Dry ('stop + unregister the tasks ' + $TaskPath + $TaskName + ' and ' + $TaskPath + $HealthTaskName); Dry 'end ONLY the tunnel ssh process of PC Remote (our tunnel key), no other ssh.exe'; Dry ('delete the PC Remote lines from ' + $AdminKeys)
        Dry 'take our block out of sshd_config; put the OpenSSH DefaultShell and the stock OpenSSH firewall rule back as they were (ssh-prior.json)'
        Fw-Remove $FwSsh; Fw-Remove $FwRd; Fw-Remove $FwProbe
        Dry 'RustDesk: put the old RustDesk2.toml back (if there was one); uninstall RustDesk only if this tool installed it'
        Svc 'Stop' 'sshd'; Svc 'Manual' 'sshd'; Rm-It $Root
        Say 'PCR-RESULT: ok'
        return 0
    }
    foreach ($tn in @($TaskName, $HealthTaskName)) {
        Stop-ScheduledTask -TaskPath $TaskPath -TaskName $tn -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskPath $TaskPath -TaskName $tn -Confirm:$false -ErrorAction SilentlyContinue
    }
    [void](Stop-TunnelProcs)            # فقط ssh ِ تونلِ خودِ PC Remote (کلیدِ تونلِ ما)؛ هیچ ssh.exe ِ دیگری (پشتیبانِ مالک، نشست‌های دستی) دست نمی‌خورد
    if (Test-Path -LiteralPath $AdminKeys) {
        $rest = [IO.File]::ReadAllLines($AdminKeys) | Where-Object { $_.Trim() -and ($_ -notmatch $KeyMark) -and ($_ -notmatch $CtlMark) }
        [IO.File]::WriteAllText($AdminKeys, ((@($rest) -join "`n") + "`n"), $Utf8)
    }
    Fw-Remove $FwSsh; Fw-Remove $FwRd; Fw-Remove $FwProbe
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
    # آنچه Configure-Sshd عوض کرده بود برمی‌گردد: بلوکِ ما از sshd_config (ویرایش‌های مالک می‌ماند)، DefaultShell ِ ویندوز، و قاعدهٔ پیش‌فرضِ OpenSSH-Server-In-TCP
    try {
        if (Test-Path -LiteralPath $SshdConfig) { [IO.File]::WriteAllText($SshdConfig, (Unconfigured-Text ([IO.File]::ReadAllLines($SshdConfig))), $Utf8) }
    } catch { Say ('[!] could not take our block out of sshd_config: ' + $_.Exception.Message) }
    $pf = Join-Path $Root 'ssh-prior.json'
    if (Test-Path -LiteralPath $pf) {
        try {
            $j = Get-Content -LiteralPath $pf -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($j.had_default_shell) { New-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -PropertyType String -Force -Value ([string]$j.default_shell) | Out-Null }
            else { Remove-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -ErrorAction SilentlyContinue }
            if ($j.openssh_rule_was_enabled -eq $true) { Enable-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue }
        } catch { Say ('[!] could not restore the OpenSSH default shell / firewall rule: ' + $_.Exception.Message) }
    } else { Say '    (no ssh-prior.json: this install is older than v2.2, so the OpenSSH default shell (PowerShell) is left as it is)' }
    Stop-Service sshd -Force -ErrorAction SilentlyContinue
    Set-Service sshd -StartupType Manual -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue
    Say 'Done: the tunnel, the self-repair agent, the tasks, the administrator keys and the firewall rules are gone; sshd_config and the OpenSSH default shell are back to how they were; RustDesk is back to how it was (uninstalled if this tool installed it); the OpenSSH server is stopped (start-up: manual).'
    Say 'PCR-RESULT: ok'
    return 0
}

# --- نقطهٔ ورود ------------------------------------------------------------------------------------------------------------
# «selfcheck»: فقط می‌گوید این برنامه خوانده و بار شد (نه Administrator، نه لاگ، نه هیچ اثرِ جانبی). به‌روزرسانیِ عامل (Update-Agent و `pc NAME update-agent`) پیش از جایگزینی
# با آن می‌آزماید که PowerShell ِ همان کامپیوتر فایلِ تازه را می‌خواند.
if ($Cmd -eq 'selfcheck') { Write-Output ('PCR-SELFCHECK-OK ' + $AgentVersion); exit 0 }
# اگر Administrator نیستیم (و dryrun نیست؛ در حالتِ nogui هم هرگز پنجرهٔ UAC نشان داده نمی‌شود) همین فایل را با دسترسیِ مدیر دوباره اجرا می‌کند و کدِ ۳ می‌دهد (بخشِ .bat آن را «تمام» می‌داند).
# اگر کاربر در پنجرهٔ ویندوز «No» زد ⇒ خطای فارسیِ PCR-E004 با «درستش کن» (دوباره بپرس).
if (($DryRun -and (Test-Inject 'PCR-E004')) -or (-not $DryRun -and -not (Is-Admin))) {
    Say 'Asking Windows for Administrator rights ...'
    $a = "$env:PCR_ARGS".Trim()
    try {
        if ($DryRun) { throw 'The operation was canceled by the user.' }
        if ($NoGui) { throw 'The operation was canceled by the user. (nogui: no UAC window is shown)' }
        if ($a) { Start-Process -FilePath $env:PCR_SELF -ArgumentList $a -Verb RunAs } else { Start-Process -FilePath $env:PCR_SELF -Verb RunAs }
        exit 3
    } catch {
        $o = Report-Error 'PCR-E004' $_.Exception.Message 'asking for Administrator rights'
        $act = Decide-Action $o $true
        if ($act -eq 'fix') { [void](Apply-Fix $o) }
        if (-not $DryRun) { exit 4 }
    }
}
# لاگِ چرخشی (از اینجا؛ اجرایِ بدونِ دسترسیِ مدیر هیچ‌چیز در ProgramData نمی‌سازد)
Log-Init (Join-Path $Root 'logs') $(if ($Cmd -eq 'health') { 'agent.log' } else { 'setup.log' })
# هر خطا ⇒ استثنا ⇒ پیامِ خطا + «PCR-RESULT: fail ...» + صفحهٔ راهنمای خطا؛ کدِ خروج ۱
$ErrorActionPreference = 'Stop'
if ($DryRun) { Say '*** DRY RUN: nothing below is changed, every action is only printed ***' }
try {
    # فقط آخرین مقدار: هر چیزی که یک cmdlet داخلِ تابع به pipeline نوشته نباید کدِ خروج شود
    if ($Cmd -eq 'remove') { $code = Remove-All | Select-Object -Last 1 }
    elseif ($Cmd -eq 'setup') { $code = Setup | Select-Object -Last 1 }
    elseif ($Cmd -eq 'panel') { $code = Show-Panel | Select-Object -Last 1 }
    elseif ($Cmd -eq 'guide') { Open-Guide 'local' $null; $code = 0 }
    elseif ($Cmd -eq 'health') { $code = Run-Health $false | Select-Object -Last 1 }
    elseif ($Cmd -eq 'repair') { $code = Run-Health $true | Select-Object -Last 1 }
    elseif ($Cmd -eq 'diag') { $code = $(if (Send-Diag 'manual') { 0 } else { 1 }) }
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
    $o = Report-Error (Err-Match $_.Exception.Message 'PCR-E090') $_.Exception.Message 'main'
    Say ('PCR-RESULT: fail ' + $_.Exception.Message)
    try { Open-Guide 'error' $null } catch {}
    try { [void](Send-Diag 'setup') } catch {}
    $code = 1
}
exit $code
