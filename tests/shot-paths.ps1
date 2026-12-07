# tests/shot-paths.ps1 - آزمونِ «هر مسیرِ shot بی‌پنجره است» برای Controller (v2.2.2؛ قانونِ مالک: روی صفحهٔ او هیچ پنجره‌ای نه).
# چرا لازم است: v2.2.1 فقط «مسیرِ خوشِ» عکس را بی‌پنجره کرد؛ `shot` بدونِ نامِ فایل پنجرهٔ اصلی را با ShowDialog باز می‌کرد و شکستِ یک گام (ثبت/ابزار/کلید) در `shot FILE.png`
#   پنجرهٔ خطا (Show-FaDialog) نشان می‌داد. این آزمون هر مسیر را «واقعاً» اجرا می‌کند ولی طوری که اگر کدی پنجره باز کند هرگز روی صفحهٔ کاربر دیده نشود.
# چگونه (بی‌نصب، بی‌شبکه، بی‌مزاحمت):
#   ۱) ایستا (AST، بدونِ اجرا): تنها تابع‌هایی که خودشان Show/ShowDialog/MessageBox دارند همان فهرستِ شناخته‌شده‌اند (هر تابعِ تازه‌ای که پنجره باز کند آزمون را می‌شکند تا کسی بررسی
#      کند به shot می‌رسد یا نه)؛ فرم‌های کوچک فقط از دکمه‌ها صدا زده می‌شوند؛ $ShotMode ⇒ $NoGui؛ Show-Main بدونِ مسیر در حالتِ shot خطاست؛ Show-FaDialog / Show-Or-Shoot با NoGui برمی‌گردند؛
#   ۲) پویا: هر مسیرِ shot در یک فرایندِ جدا و روی یک «دسکتاپِ پنهان» (CreateDesktop) اجرا می‌شود؛ پنجره‌هایی که روی آن دسکتاپ ساخته شوند به کاربر دیده نمی‌شوند و EnumDesktopWindows هر
#      پنجرهٔ دیدنی را (کلاس + عنوان) گزارش می‌دهد. شاهدِ مثبت: یک فرمِ واقعی و یک MessageBox همان‌جا دیده می‌شوند (و MessageBoxِ گیرکرده با مهلت کشته می‌شود)؛ پس «هیچ پنجره‌ای» یعنی واقعاً هیچ.
#      مسیرها: shot بدونِ فایل، فایلِ غیر-png، مسیرِ نوشتنیِ غلط، شکستِ ثبت (دعوتِ خالی)، شکستِ ابزارها (UNKNOWN و PCR-E101)، شکستِ کلید (PCR-E102)، شکستِ پوشهٔ داده (PCR-E113)،
#      و مسیرِ خوش (ثبتِ از پیش‌ساخته + سرورِ ناموجود)؛ هر کدام یک بار هم با PCR_SHOT_DIR (قلابِ قدیمیِ عکسِ پنجره‌ها که Show می‌کرد).
#      خطا باید روی کنسول (کد PCR-E…) و در کدِ خروج بیاید: ۲ = خطای کاربرد، ۱ = شکستِ گام.
# ایمنی: فایلِ آزمایشی (کپی با نشانی 127.0.0.1:1، دعوتِ خالی و نشانیِ دانلودِ نامعتبر) هیچ‌چیز را به بیرون از همین رایانه نمی‌فرستد؛ هیچ ثبتی روی سرورِ واقعی انجام نمی‌شود.
# استفاده:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\shot-paths.ps1 -Work C:\temp\pcr-shotpaths [-Controller فایلِ پرشده] [-Template windows\PC-Remote-Controller.template.bat] [-TimeoutSec 90]
#   (-TimeoutSec: مهلتِ هر اجرا؛ اجرایی که روی یک پنجره گیر کند بعد از آن کشته و «شکست» حساب می‌شود)
# فقط فایل‌های داخلِ -Work ساخته می‌شود (دسکتاپِ پنهان و فرایندهای آن در پایانِ هر اجرا بسته می‌شوند).
param([Parameter(Mandatory = $true)][string]$Work, [string]$Controller = '', [string]$Template = '', [int]$TimeoutSec = 90)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = Split-Path -Parent $here
$ok = 0; $bad = 0
# یک بررسی: نتیجه را چاپ و می‌شمارد.
function T($name, $cond, $info) { if ($cond) { Write-Host ('PASS ' + $name); $script:ok++ } else { Write-Host ('FAIL ' + $name + '  ' + $info); $script:bad++ } }
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$Work = (Resolve-Path -LiteralPath $Work).Path

# ---------------------------------------------------------------- فایلِ آزمایشی ----------------------------------------------------------
# جاگذارهای قالب را با مقدارِ ساختگی پر می‌کند (مثلِ check-windows.ps1): کدِ مشترک + فهرستِ خطاها هم داخلِ فایل می‌روند.
function Fill($text) {
    $common = [IO.File]::ReadAllText((Join-Path $repo 'windows\pcr-common.ps1'))
    $errs = ([IO.File]::ReadAllText((Join-Path $repo 'windows\errors.json')) | ConvertFrom-Json | ConvertTo-Json -Depth 8 -Compress)
    $text = $text.Replace('@@COMMON_PS@@', $common).Replace('@@ERRORS_JSON@@', $errs)
    $map = [ordered]@{
        '@@HOST@@' = '203.0.113.10'; '@@SSH_PORT@@' = '22'; '@@KNOWN_HOSTS@@' = '203.0.113.10 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDUMM';
        '@@ENROLL_KEY_B64@@' = 'ZHVtbXk='; '@@ZIP_SHA256@@' = ('0' * 64); '@@RD_HOST@@' = '203.0.113.10'; '@@RD_PORT@@' = '21116'; '@@RD_RELAY@@' = '21117';
        '@@RD_KEY@@' = 'DUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDU='; '@@RD_EXE@@' = 'rustdesk-0.0.0-x86_64.exe'; '@@RD_SHA256@@' = ('0' * 64);
        '@@RD_VERSION@@' = '0.0.0'; '@@EXPIRES@@' = '2099-01-01 00:00'; '@@ENROLL_USER@@' = 'pcenroll'; '@@CTL_USER@@' = 'pcctl';
        '@@AGENT_VERSION@@' = '2.2.0'; '@@OPENSSH_ZIP_URL@@' = 'https://example.invalid/OpenSSH-Win64.zip'
    }
    foreach ($k in $map.Keys) { $text = $text.Replace($k, $map[$k]) }
    return $text
}
if ($Controller) { $src = [IO.File]::ReadAllText($Controller) }
else {
    if (-not $Template) { $Template = Join-Path $repo 'windows\PC-Remote-Controller.template.bat' }
    $src = Fill ([IO.File]::ReadAllText($Template))
}
# کپیِ آزمایشی: سرور = 127.0.0.1 پورتِ ۱ (بسته)، بدونِ دعوت، نشانیِ دانلودِ نامعتبر ⇒ هیچ‌چیز از این رایانه بیرون نمی‌رود و هیچ کلیدِ واقعی در کپی نیست.
$test = $src
$test = [regex]::Replace($test, "(?m)^\`$HostName = '[^'\r\n]*'", "`$HostName = '127.0.0.1'")
$test = [regex]::Replace($test, "(?m)^\`$SshPort = [^\r\n]*", "`$SshPort = 1")
$test = [regex]::Replace($test, "(?m)^\`$EnrollKeyB64 = '[^'\r\n]*'", "`$EnrollKeyB64 = ''")
$test = [regex]::Replace($test, "(?m)^\`$ZipUrl = '[^'\r\n]*'", "`$ZipUrl = 'https://example.invalid/OpenSSH-Win64.zip'")
$test = $test.Replace("`r`n", "`n").Replace("`n", "`r`n")
$bat = Join-Path $Work 'ctl-under-test.bat'
[IO.File]::WriteAllText($bat, $test, (New-Object Text.UTF8Encoding $false))
T 'the test copy points to 127.0.0.1:1, holds no invitation and no real download address' (($test -match "(?m)^\`$HostName = '127\.0\.0\.1'") -and ($test -match '(?m)^\$SshPort = 1\s*$') -and ($test -match "(?m)^\`$EnrollKeyB64 = ''") -and ($test -match 'example\.invalid')) ''
$ps = $test.Substring($test.IndexOf('#<PS1' + '>'))

# ---------------------------------------------------------------- ۱) ایستا (AST) -------------------------------------------------------------
$errs = $null; $tok = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput($ps, [ref]$tok, [ref]$errs)
T 'the PowerShell part parses' ($errs.Count -eq 0) ($errs | ForEach-Object { $_.Message }) | Out-Null
$funcs = @{}
foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { $funcs[$fn.Name] = $fn }
# آیا گره‌ای داخلِ یک ScriptBlockExpression (مثلاً کنترلگرِ کلیکِ دکمه) است که خودش داخلِ $root باشد؟
function InsideScriptBlock($node, $root) {
    $p = $node.Parent
    while ($p -and $p -ne $root) { if ($p -is [System.Management.Automation.Language.ScriptBlockExpressionAst]) { return $true }; $p = $p.Parent }
    return $false
}
# تابع‌هایی که «بیرون از کنترلگرِ دکمه» Show / ShowDialog / MessageBox دارند.
$showers = @()
foreach ($name in $funcs.Keys) {
    $fn = $funcs[$name]
    $calls = $fn.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and ($n.Member.Extent.Text -in @('Show', 'ShowDialog')) }, $true)
    foreach ($c in $calls) { if (-not (InsideScriptBlock $c $fn)) { $showers += $name; break } }
}
$expected = @('Show-CommandForm', 'Show-FileForm', 'Show-Main', 'Show-Or-Shoot')
T 'only the known functions open a window outside a button handler (a new one must be checked against shot first)' ((@($showers | Sort-Object) -join ',') -eq ($expected -join ',')) ('found: ' + (@($showers | Sort-Object) -join ','))
# Show-FileForm / Show-CommandForm فقط از کنترلگرِ دکمه صدا زده می‌شوند؛ Show-Or-Shoot فقط از Show-FaDialog و Show-Diagnosis.
foreach ($pair in @(@('Show-FileForm', $null), @('Show-CommandForm', $null))) {
    $callers = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq $pair[0] }, $true)
    $allInHandlers = $true
    foreach ($c in $callers) { if (-not (InsideScriptBlock $c $ast)) { $allInHandlers = $false } }
    T ($pair[0] + ' is called only inside button handlers (' + $callers.Count + ' call site)') ($callers.Count -ge 1 -and $allInHandlers) ''
}
$shooters = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Show-Or-Shoot' }, $true) | ForEach-Object { $p = $_.Parent; while ($p -and $p -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $p = $p.Parent }; $(if ($p) { $p.Name } else { '' }) } | Sort-Object -Unique)
T 'Show-Or-Shoot is called only by Show-FaDialog and Show-Diagnosis' ((($shooters) -join ',') -eq 'Show-Diagnosis,Show-FaDialog') ('callers: ' + ($shooters -join ','))
T 'Show-Or-Shoot returns before any Show when $NoGui' ($funcs['Show-Or-Shoot'].Body.Extent.Text -match '(?s)^\{\s*if \(\$NoGui\)[^\r\n]*return ''nogui''') ''
T 'Show-FaDialog returns «close» at once when $NoGui' ($funcs['Show-FaDialog'].Body.Extent.Text -match '(?s)^\{\s*if \(\$NoGui\) \{ return ''close'' \}') ''
T 'Can-Ask is false when $NoGui' ($funcs['Can-Ask'].Body.Extent.Text -match '-not \$NoGui') ''
T 'Decide-Action never asks when $NoGui' ($funcs['Decide-Action'].Body.Extent.Text -match '\$NoGui -or') ''
T '$ShotMode is defined from the command word and switches $NoGui on' (($ps -match '\$ShotMode = \(\$Cmd -eq ''shot''\)') -and ($ps -match '\$NoGui = \([^\r\n]*-or \$ShotMode\)')) ''
T 'Show-Main refuses a missing file in shot mode (exit code 2) before it builds anything' ($funcs['Show-Main'].Body.Extent.Text -match '(?s)^\{\s*if \(\$ShotMode -and -not \$shotPath\)[^\r\n]*return 2') ''
T 'the entry point has the usage check (no file / not .png => exit 2) before the data folder is touched' (($ps.IndexOf('$ShotMode -and -not $DryRun') -gt 0) -and ($ps.IndexOf('$ShotMode -and -not $DryRun') -lt $ps.IndexOf("Guard 'data folder'")) -and ($ps -match "EndsWith\('\.png'\)[^\r\n]*exit 2")) ''
T 'the shot word is routed to Show-Main with the file only (never Show-Main $null)' ($ps -match '\$ShotMode\) \{ \$code = Show-Main \$ShotFile \}') ''

# ---------------------------------------------------------------- ۲) پویا: دسکتاپِ پنهان ------------------------------------------------------
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
public static class PcrHidden {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct STARTUPINFO {
        public int cb; public string lpReserved; public string lpDesktop; public string lpTitle;
        public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
        public short wShowWindow, cbReserved2; public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public int dwProcessId, dwThreadId; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateDesktopW(string name, IntPtr dev, IntPtr mode, int flags, uint access, IntPtr sa);
    [DllImport("user32.dll", SetLastError = true)] static extern bool CloseDesktop(IntPtr h);
    [DllImport("user32.dll")] static extern bool EnumDesktopWindows(IntPtr d, EnumProc p, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder sb, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowTextW(IntPtr h, StringBuilder sb, int n);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcessW(string app, StringBuilder cmd, IntPtr pa, IntPtr ta, bool inh, uint flags, IntPtr env, string cwd, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
    [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
    [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr h, out uint code);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);

    // پنجره‌های دیدنیِ سطحِ بالا روی دسکتاپِ داده‌شده را به صورتِ «کلاس|عنوان» به فهرست می‌افزاید (بدونِ تکرار).
    static void Sample(IntPtr desk, List<string> seen) {
        EnumDesktopWindows(desk, delegate (IntPtr h, IntPtr l) {
            if (IsWindowVisible(h)) {
                StringBuilder c = new StringBuilder(256), t = new StringBuilder(256);
                GetClassNameW(h, c, 256); GetWindowTextW(h, t, 256);
                string s = c.ToString() + "|" + t.ToString();
                if (!seen.Contains(s)) seen.Add(s);
            }
            return true;
        }, IntPtr.Zero);
    }

    // cmdLine را روی یک دسکتاپِ تازهٔ نادیدنی اجرا می‌کند (CREATE_NO_WINDOW) و تا پایانِ آن (یا timeoutMs) هر ۴۰ میلی‌ثانیه پنجره‌های دیدنیِ آن دسکتاپ را می‌شمارد.
    // خروجی: فهرستِ پنجره‌های دیده‌شده؛ exitCode و timedOut از پارامترها. بعد از مهلت، کلِ درختِ فرایند با taskkill کشته می‌شود. خطا در ساختنِ دسکتاپ/فرایند ⇒ استثنا.
    public static List<string> Run(string cmdLine, string cwd, int timeoutMs, out int exitCode, out bool timedOut) {
        List<string> seen = new List<string>();
        exitCode = -1; timedOut = false;
        string name = "PcrShotTest" + Guid.NewGuid().ToString("N");
        IntPtr desk = CreateDesktopW(name, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000u, IntPtr.Zero);
        if (desk == IntPtr.Zero) throw new Exception("CreateDesktop failed: " + Marshal.GetLastWin32Error());
        try {
            STARTUPINFO si = new STARTUPINFO(); si.cb = Marshal.SizeOf(typeof(STARTUPINFO)); si.lpDesktop = name;
            PROCESS_INFORMATION pi;
            if (!CreateProcessW(null, new StringBuilder(cmdLine), IntPtr.Zero, IntPtr.Zero, false, 0x08000000u, IntPtr.Zero, cwd, ref si, out pi))
                throw new Exception("CreateProcess failed: " + Marshal.GetLastWin32Error());
            int waited = 0;
            while (WaitForSingleObject(pi.hProcess, 40) != 0) {
                Sample(desk, seen);
                waited += 40;
                if (waited >= timeoutMs) {
                    timedOut = true;
                    System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("taskkill.exe", "/T /F /PID " + pi.dwProcessId) { CreateNoWindow = true, UseShellExecute = false }).WaitForExit(15000);
                    break;
                }
            }
            Sample(desk, seen);
            uint code; GetExitCodeProcess(pi.hProcess, out code); exitCode = unchecked((int)code);
            CloseHandle(pi.hProcess); CloseHandle(pi.hThread);
            // فرزندانی که بعد از پایانِ cmd مانده باشند (نباید) تا بستنِ دسکتاپ زنده‌اند؛ CloseDesktop آن‌ها را نمی‌کشد، پس برای اطمینان یک بار دیگر نمونه می‌گیریم.
            Thread.Sleep(200); Sample(desk, seen);
        } finally { CloseDesktop(desk); }
        return seen;
    }
}
'@

# یک اجرا روی دسکتاپِ پنهان: $cmdLineInner داخلِ «cmd /d /s /c "..."» می‌رود و خروجی در فایل. برمی‌گرداند @{Exit; TimedOut; Windows; Out}.
function Run-Hidden($inner, $name, $timeoutSec, $envVars) {
    $out = Join-Path $Work ($name + '.out.txt')
    Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
    $saved = @{}
    foreach ($k in @('PCR_CTL_HOME', 'PCR_LOG_DIR', 'PCR_INJECT', 'PCR_TEST', 'PCR_NO_SLEEP', 'PCR_SHOT_DIR', 'PCR_NOGUI', 'PCR_MOCK_NET')) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $null) }
    foreach ($k in $envVars.Keys) { [Environment]::SetEnvironmentVariable($k, [string]$envVars[$k]) }
    try {
        $cmd = 'cmd.exe /d /s /c "' + $inner + ' > "' + $out + '" 2>&1"'
        $code = 0; $to = $false
        $w = [PcrHidden]::Run($cmd, $Work, ($timeoutSec * 1000), [ref]$code, [ref]$to)
    } finally { foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) } }
    $text = ''
    if (Test-Path -LiteralPath $out) { $text = [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8) }
    return @{ Exit = $code; TimedOut = $to; Windows = @($w); Out = $text }
}

# --- شاهدِ مثبت: پایشگر باید پنجرهٔ واقعی (فرم) و MessageBox را روی دسکتاپِ پنهان ببیند، و MessageBoxِ گیرکرده با مهلت کشته شود
$probeForm = "Add-Type -AssemblyName System.Windows.Forms; `$f = New-Object Windows.Forms.Form; `$f.Text = 'pcr-probe-form'; `$t = New-Object Windows.Forms.Timer; `$t.Interval = 1500; `$t.Add_Tick({ `$f.Close() }); `$t.Start(); [void]`$f.ShowDialog()"
$r = Run-Hidden ('powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "' + $probeForm + '"') 'probe-form' 60 @{}
T 'positive control: a real form shown on the hidden desktop IS seen by the monitor (so «no window» means no window)' (($r.Windows | Where-Object { $_ -like '*pcr-probe-form*' }).Count -ge 1 -and -not $r.TimedOut) ('seen: ' + ($r.Windows -join ' ; ') + ' exit ' + $r.Exit)
$probeBox = "Add-Type -AssemblyName System.Windows.Forms; [void][Windows.Forms.MessageBox]::Show('pcr-probe-box', 'pcr-probe-title')"
$r = Run-Hidden ('powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "' + $probeBox + '"') 'probe-box' 12 @{}
T 'positive control: a MessageBox is seen, and a run blocked on it is stopped by the time limit (no hang, no leftover)' (($r.Windows | Where-Object { $_ -like '*pcr-probe-title*' }).Count -ge 1 -and $r.TimedOut) ('seen: ' + ($r.Windows -join ' ; ') + ' timedOut ' + $r.TimedOut)
Start-Sleep -Milliseconds 500
T 'no probe process is left running' (@(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*pcr-probe-*' }).Count -eq 0) ''

# --- مسیرهای shot
$ctlN = 0
# یک اجرای shot؛ پوشهٔ دادهٔ تازه می‌سازد (seed = ثبتِ از پیش‌ساخته). برمی‌گرداند همان @{...} + Home و Png.
function Run-Shot($name, $shotArgs, $envVars, $seed) {
    $script:ctlN++
    $home_ = Join-Path $Work ('home-' + $script:ctlN)
    if ($seed) { New-Item -ItemType Directory -Force -Path $home_ | Out-Null; [IO.File]::WriteAllText((Join-Path $home_ 'config.json'), '{"enrolled":true,"id":"testctl00001","at":"2026-12-07T00:00:00"}', (New-Object Text.UTF8Encoding $false)) }
    $e = @{ PCR_CTL_HOME = $home_; PCR_LOG_DIR = (Join-Path $Work ('logs-' + $script:ctlN)); PCR_NO_SLEEP = '1' }
    foreach ($k in $envVars.Keys) { $e[$k] = $envVars[$k] }
    $r = Run-Hidden ('"' + $bat + '" ' + $shotArgs) $name $TimeoutSec $e
    $r.Home = $home_
    return $r
}
$png = Join-Path $Work 'out\main.png'
Remove-Item -LiteralPath (Join-Path $Work 'out') -Recurse -Force -ErrorAction SilentlyContinue
# چک‌هایی که برای هر مسیر یکی است: بی‌پنجره، بدونِ گیرکردن.
function No-Window($label, $r) {
    T ($label + ': no window appeared on the hidden desktop') ($r.Windows.Count -eq 0) ('seen: ' + ($r.Windows -join ' ; '))
    T ($label + ': it did not hang (no time-out)') (-not $r.TimedOut) ('exit ' + $r.Exit)
}

# ۱ shot بدونِ فایل
$r = Run-Shot 'shot-nofile' 'shot' @{} $false
No-Window 'shot without FILE' $r
T 'shot without FILE: exit code 2 (usage error) and a console message, not the main window' ($r.Exit -eq 2 -and $r.Out -match 'shot' -and $r.Out -match 'PNG') ('exit ' + $r.Exit + ' out: ' + $r.Out.Substring(0, [Math]::Min(300, $r.Out.Length)))
T 'shot without FILE: nothing was set up (no data folder, no registration)' (-not (Test-Path -LiteralPath $r.Home)) ''
# ۲ پسوندِ غلط
$r = Run-Shot 'shot-badext' ('shot "' + (Join-Path $Work 'out\main.txt') + '"') @{} $false
No-Window 'shot with a non-.png file' $r
T 'shot with a non-.png file: exit code 2 and the message' ($r.Exit -eq 2 -and $r.Out -match '\.png') ('exit ' + $r.Exit)
# ۳ شکستِ ثبت (دعوتِ خالی ⇒ PCR-E104)
$r = Run-Shot 'shot-enrol-fails' ('shot "' + $png + '"') @{} $false
No-Window 'shot, enrolment fails (no invitation)' $r
T 'shot, enrolment fails: the error is on the console (PCR-E104) and the exit code is 1' ($r.Exit -eq 1 -and $r.Out -match 'PCR-E104') ('exit ' + $r.Exit + ' out: ' + $r.Out.Substring(0, [Math]::Min(400, $r.Out.Length)))
T 'shot, enrolment fails: no picture was written' (-not (Test-Path -LiteralPath $png)) ''
# ۴ شکستِ ابزارها: خطای ناشناخته (بدونِ تعمیرِ خودکار) و PCR-E101 (با تعمیرِ خودکارِ دانلود که اینجا نشانیِ نامعتبر دارد)
$r = Run-Shot 'shot-tools-unknown' ('shot "' + $png + '"') @{ PCR_TEST = '1'; PCR_INJECT = 'UNKNOWN' } $true
No-Window 'shot, the tools step fails (unknown error)' $r
T 'shot, tools fail: console shows PCR-E190 and exit code 1' ($r.Exit -eq 1 -and $r.Out -match 'PCR-E190') ('exit ' + $r.Exit)
$r = Run-Shot 'shot-tools-e101' ('shot "' + $png + '"') @{ PCR_TEST = '1'; PCR_INJECT = 'PCR-E101' } $true
No-Window 'shot, the tools step fails (PCR-E101, automatic repair)' $r
T 'shot, PCR-E101: reported on the console' ($r.Out -match 'PCR-E101') ('exit ' + $r.Exit)
# ۵ شکستِ کلید و پوشهٔ داده
$r = Run-Shot 'shot-key-fails' ('shot "' + $png + '"') @{ PCR_TEST = '1'; PCR_INJECT = 'PCR-E102' } $true
No-Window 'shot, the key step fails (PCR-E102)' $r
T 'shot, key fails: PCR-E102 on the console and exit code 1' ($r.Exit -eq 1 -and $r.Out -match 'PCR-E102') ('exit ' + $r.Exit)
$r = Run-Shot 'shot-home-fails' ('shot "' + $png + '"') @{ PCR_TEST = '1'; PCR_INJECT = 'PCR-E113' } $true
No-Window 'shot, the data folder step fails (PCR-E113)' $r
T 'shot, data folder fails: PCR-E113 on the console and exit code 1' ($r.Exit -eq 1 -and $r.Out -match 'PCR-E113') ('exit ' + $r.Exit)
# ۶ نوشتنِ PNG شکست می‌خورد (پوشهٔ مقصد زیرِ یک «فایل» است ⇒ ساختنش ممکن نیست). (نویسه‌های | & < > ^ در مسیر برای پوستهٔ .bat معنی دارند و اینجا به‌عمد نیستند.)
[IO.File]::WriteAllText((Join-Path $Work 'blocker'), 'x')
$r = Run-Shot 'shot-write-fails' ('shot "' + (Join-Path $Work 'blocker\sub\main.png') + '"') @{} $true
No-Window 'shot, the picture cannot be written' $r
T 'shot, write fails: reported on the console, exit code 1' ($r.Exit -eq 1 -and $r.Out -match 'PCR-E') ('exit ' + $r.Exit + ' out: ' + $r.Out.Substring(0, [Math]::Min(300, $r.Out.Length)))
# ۷ مسیرِ خوش (ثبتِ از پیش‌ساخته؛ سرور در دسترس نیست ⇒ پنجرهٔ اصلی با پیامِ خطا کشیده می‌شود)
$r = Run-Shot 'shot-happy' ('shot "' + $png + '"') @{} $true
No-Window 'shot FILE.png (the happy path; the server is unreachable on purpose)' $r
T 'shot FILE.png: exit code 0 and the picture exists' ($r.Exit -eq 0 -and (Test-Path -LiteralPath $png)) ('exit ' + $r.Exit + ' out: ' + $r.Out.Substring(0, [Math]::Min(400, $r.Out.Length)))
if (Test-Path -LiteralPath $png) {
    Add-Type -AssemblyName System.Drawing
    $bmp = New-Object Drawing.Bitmap($png)
    T 'shot FILE.png: a real picture of the 1040x610 main window' ($bmp.Width -ge 1040 -and $bmp.Height -ge 610 -and $bmp.Width -lt 1100) ('size ' + $bmp.Width + 'x' + $bmp.Height)
    $bmp.Dispose()
}
T 'shot FILE.png: no RustDesk client was downloaded just for a picture' (-not (Test-Path -LiteralPath (Join-Path $r.Home 'rustdesk'))) ''
Remove-Item -LiteralPath $png -Force -ErrorAction SilentlyContinue
# ۸ همان‌ها با قلابِ قدیمیِ PCR_SHOT_DIR (که Show می‌کرد)
$r = Run-Shot 'shot-happy-shotdir' ('shot "' + $png + '"') @{ PCR_SHOT_DIR = (Join-Path $Work 'shotdir') } $true
No-Window 'shot FILE.png with the old PCR_SHOT_DIR hook set' $r
$r = Run-Shot 'shot-enrol-fails-shotdir' ('shot "' + $png + '"') @{ PCR_SHOT_DIR = (Join-Path $Work 'shotdir') } $false
No-Window 'shot with a failing step and the old PCR_SHOT_DIR hook set' $r
T 'shot with the old hook set: the hook did not write any dialog picture' (-not (Test-Path -LiteralPath (Join-Path $Work 'shotdir\error-PCR-E104.png'))) ''
# ۹ بدونِ آرگومان (پنجرهٔ تعاملی) در این آزمون اجرا نمی‌شود: فقط دیدنی است، نه shot. dryrun + shot هم فقط متن است.
$r = Run-Shot 'dryrun-shot' ('dryrun shot "' + $png + '"') @{} $false
No-Window 'dryrun shot FILE.png' $r

Write-Host ('RESULT: ' + $ok + ' passed, ' + $bad + ' failed')
exit $(if ($bad) { 1 } else { 0 })
