# tests/shot-windows.ps1 - آزمونِ حالتِ `shot` ِ Controller (v2.2.1): عکسِ پنجره باید «در حافظه» کشیده شود و هیچ پنجره‌ای روی صفحه دیده نشود
# (قانونِ مالک: پنجرهٔ آزمون روی صفحهٔ او نه؛ پیش‌تر `shot` یک پنجرهٔ دیدنی با Show() باز می‌کرد).
# چه می‌سنجد (بی‌نصب، بی‌شبکه، بی‌پنجره):
#   ۱) ایستا: شاخهٔ `if ($shotPath)` در Show-Main فقط Render-FormShot را صدا می‌زند؛ در آن Show / ShowDialog / Show-Or-Shoot / Activate نیست؛ و در خودِ Render-FormShot هم نیست؛
#   ۲) پویا (Render-FormShot): یک فرمِ آزمایشی با دکمهٔ قرمز و فهرستِ سبز → PNG نوشته می‌شود، اندازه‌اش اندازهٔ فرم است، رنگِ دکمه و فهرست در تصویر هست (کنترل‌ها کشیده شده‌اند)،
#      فرم هیچ‌وقت Visible نشد (رویدادهای VisibleChanged/Shown نیامد)، بیرون از صفحه و شفاف و بی‌نشانه در نوار وظیفه است، و پوشهٔ مقصدِ نبود ساخته می‌شود؛
#   ۳) پویا (Show-Main واقعی): تابع‌های واقعیِ Show-Main/Add-Btn/Route-Text/Health-Text/Is-Online با چند تابعِ ساختگی (فهرستِ سروری که نیست) اجرا می‌شود؛ فهرستِ دو
#      کامپیوترِ ساختگی در عکس دیده می‌شود (رنگِ سبزِ «روشن»)، فرم Visible نشد، و تعدادِ پنجره‌های دیدنیِ همین فرایند قبل و بعد یکی است (EnumWindows).
# استفاده:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\shot-windows.ps1 -Controller work\PC-Remote-Controller.bat -Work C:\temp\pcr-shot
# فقط فایل‌های داخلِ -Work ساخته می‌شود. هیچ پنجره‌ای نشان داده نمی‌شود (خودِ آزمون هم فرم را هرگز Show نمی‌کند).
param([Parameter(Mandatory = $true)][string]$Controller, [Parameter(Mandatory = $true)][string]$Work)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$ok = 0; $bad = 0
# یک بررسی: نتیجه را چاپ و می‌شمارد.
function T($name, $cond, $info) { if ($cond) { Write-Host ('PASS ' + $name); $script:ok++ } else { Write-Host ('FAIL ' + $name + '  ' + $info); $script:bad++ } }
New-Item -ItemType Directory -Force -Path $Work | Out-Null

# تابع‌های نام‌برده را از بخشِ PowerShell ِ فایلِ پرشده بیرون می‌کشد (متنِ تعریفشان) تا بعد در همین دامنه تعریف شوند؛ برمی‌گرداند هش‌تیبلِ نام ← متن.
function Get-FunctionTexts($path, $names) {
    $text = [IO.File]::ReadAllText($path)
    $ps = $text.Substring($text.IndexOf('#<PS1' + '>'))
    $errs = $null; $tok = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($ps, [ref]$tok, [ref]$errs)
    if ($errs.Count) { throw ('syntax errors in ' + $path) }
    $out = @{}
    foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { if ($names -contains $fn.Name) { $out[$fn.Name] = $fn } }
    foreach ($n in $names) { if (-not $out.ContainsKey($n)) { throw ('function not found in ' + $path + ': ' + $n) } }
    return $out
}

# تعدادِ پنجره‌های «دیدنیِ» سطحِ بالا که مالکشان همین فرایند است (EnumWindows + IsWindowVisible + pid).
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class PcrWin {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    public static int VisibleOwnWindows() {
        int n = 0; uint me = (uint)System.Diagnostics.Process.GetCurrentProcess().Id;
        EnumWindows(delegate (IntPtr h, IntPtr l) { uint pid; GetWindowThreadProcessId(h, out pid); if (pid == me && IsWindowVisible(h)) n++; return true; }, IntPtr.Zero);
        return n;
    }
}
'@

$need = @('Render-FormShot', 'Show-Main', 'Add-Btn', 'Route-Text', 'Health-Text', 'Is-Online', 'Ensure-WinForms')
$src = Get-FunctionTexts $Controller $need

# ---------------------------------------------------------------- ۱) ایستا ----------------------------------------------------------------
$sm = $src['Show-Main']
# v2.2.2: Show-Main یک «if ($shotPath)» ِ دیگر هم دارد (دانلودِ RustDesk را برای عکس رد می‌کند)؛ شاخه‌ای که عکس می‌کشد همانی است که Render-FormShot دارد.
$ifs = $sm.FindAll({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -eq '$shotPath' -and $n.Clauses[0].Item2.Extent.Text.Contains('Render-FormShot') }, $true)
T 'Show-Main has exactly one «if ($shotPath)» branch that renders the picture' ($ifs.Count -eq 1) ('found ' + $ifs.Count)
if ($ifs.Count -eq 1) {
    $branch = $ifs[0].Clauses[0].Item2.Extent.Text
    T 'the shot branch renders with Render-FormShot' ($branch -match 'Render-FormShot\s+\$f\s+\$shotPath') $branch
    foreach ($bannedCall in @('.Show(', '.ShowDialog(', 'Show-Or-Shoot', '.Activate(', 'Show-FaDialog', 'MessageBox')) {
        T ('the shot branch never calls ' + $bannedCall) (-not $branch.Contains($bannedCall)) $branch
    }
}
$rt = $src['Render-FormShot'].Extent.Text
foreach ($bannedCall in @('.Show(', '.ShowDialog(', '.Activate(', 'Show-Or-Shoot', 'Visible = $true', '.Visible=$true')) {
    T ('Render-FormShot never calls ' + $bannedCall) (-not $rt.Contains($bannedCall)) ''
}
T 'Render-FormShot puts the form off-screen, transparent, out of the taskbar' ($rt.Contains('-32000') -and $rt.Contains('Opacity = 0') -and $rt.Contains('ShowInTaskbar = $false')) ''

# تابع‌ها را تعریف کن (Render-FormShot و بقیه، همان متنِ واقعیِ فایل)
foreach ($n in @('Render-FormShot', 'Add-Btn', 'Route-Text', 'Health-Text', 'Is-Online', 'Ensure-WinForms')) { Invoke-Expression $src[$n].Extent.Text }
Ensure-WinForms

# ---------------------------------------------------------------- ۲) Render-FormShot روی یک فرمِ آزمایشی -----------------------------------
$f = New-Object Windows.Forms.Form
$f.ClientSize = New-Object Drawing.Size(420, 220); $f.BackColor = [Drawing.Color]::FromArgb(17, 19, 24); $f.StartPosition = 'CenterScreen'; $f.TopMost = $true
$b = New-Object Windows.Forms.Button
$b.Text = 'x'; $b.Location = New-Object Drawing.Point(20, 20); $b.Size = New-Object Drawing.Size(100, 40); $b.FlatStyle = 'Flat'; $b.BackColor = [Drawing.Color]::FromArgb(250, 10, 10)
$f.Controls.Add($b)
$lv = New-Object Windows.Forms.ListView
$lv.View = 'Details'; $lv.Location = New-Object Drawing.Point(150, 20); $lv.Size = New-Object Drawing.Size(220, 120); $lv.BackColor = [Drawing.Color]::FromArgb(10, 250, 10)
[void]$lv.Columns.Add('c', 80); $f.Controls.Add($lv)
$script:events = 0
$f.add_VisibleChanged({ $script:events++ }); $f.add_Shown({ $script:events++ })
$winsBefore = [PcrWin]::VisibleOwnWindows()
$png = Join-Path $Work 'sub\folder\probe.png'
if (Test-Path (Split-Path -Parent $png)) { Remove-Item -LiteralPath (Split-Path -Parent (Split-Path -Parent $png)) -Recurse -Force }
Render-FormShot $f $png
T 'Render-FormShot writes the PNG (and makes the missing folder)' (Test-Path -LiteralPath $png) $png
$bmp = New-Object Drawing.Bitmap($png)
T 'the picture has the size of the form' ($bmp.Width -eq $f.Width -and $bmp.Height -eq $f.Height) ('png ' + $bmp.Width + 'x' + $bmp.Height + ' form ' + $f.Width + 'x' + $f.Height)
$red = 0; $green = 0; $dark = 0
for ($x = 0; $x -lt $bmp.Width; $x += 3) { for ($y = 0; $y -lt $bmp.Height; $y += 3) {
    $c = $bmp.GetPixel($x, $y)
    if ($c.R -eq 250 -and $c.G -eq 10 -and $c.B -eq 10) { $red++ }
    if ($c.R -eq 10 -and $c.G -eq 250 -and $c.B -eq 10) { $green++ }
    if ($c.R -eq 17 -and $c.G -eq 19 -and $c.B -eq 24) { $dark++ }
} }
$bmp.Dispose()
T 'the controls are in the picture: the red button' ($red -gt 50) ('red pixels: ' + $red)
T 'the controls are in the picture: the green list' ($green -gt 200) ('green pixels: ' + $green)
T 'the form background is in the picture' ($dark -gt 500) ('dark pixels: ' + $dark)
T 'the form was never visible (no VisibleChanged / Shown event)' ($script:events -eq 0 -and -not $f.Visible) ('events ' + $script:events + ' visible ' + $f.Visible)
T 'the form sits off-screen, transparent, not in the taskbar, not on top' ($f.Location.X -le -30000 -and $f.Opacity -eq 0 -and -not $f.ShowInTaskbar -and -not $f.TopMost) ('loc ' + $f.Location + ' opacity ' + $f.Opacity)
T 'no visible window of this process appeared' ([PcrWin]::VisibleOwnWindows() -eq $winsBefore) ('before ' + $winsBefore + ' after ' + [PcrWin]::VisibleOwnWindows())
$f.Dispose()

# ---------------------------------------------------------------- ۳) Show-Main ِ واقعی با چند تابعِ ساختگی --------------------------------
# فقط چیزهایی ساختگی‌اند که شبکه/ssh/دیسک می‌خواهند؛ خودِ Show-Main، Add-Btn، Route-Text، Health-Text و Is-Online همان متنِ واقعیِ فایل‌اند.
$HostName = '203.0.113.10'; $CtlHome = (Join-Path $Work 'ctlhome'); $RdExe = ''
$script:Errors = New-Object System.Collections.Generic.List[object]
$script:Computers = @(); $script:Offline = $false; $script:ListError = $null; $script:RdTried = $true; $script:ScreenHint = ''; $script:DirectProbe = @{}
function Get-State { return @{ id = 'testctl00001' } }
function Probe-Directs { }
function Find-RustDesk { return $null }
function Offline-Detail($c) { return 'ساختگی' }
function Err-Match($m, $d) { return $d }
function Report-Error($code, $detail, $where) { return @{ code = $code; title = ''; todo = '' } }
function Say($m) { Write-Host ('  [say] ' + $m) }
function Load-List {
    $script:Computers = @(
        [pscustomobject]@{ name = 'pc-one'; tunnel = $true; direct = $null; rd = [pscustomobject]@{ id = '123456789'; online = $true }; health = [pscustomobject]@{ ok = $true; age_s = 30 }; user = 'u1'; windows = 'Windows 11'; status = $null },
        [pscustomobject]@{ name = 'pc-two'; tunnel = $false; direct = $null; rd = $null; health = $null; user = 'u2'; windows = 'Windows 10'; status = $null })
    return $true
}
# Render-FormShot ِ واقعی را زیرِ یک «پروکسی» می‌پیچیم تا فرمِ Show-Main را ببینیم (رویدادهای نمایش و Visible)؛ کدِ زیرِ آزمون همان است
Invoke-Expression ($src['Render-FormShot'].Extent.Text -replace 'function Render-FormShot', 'function Real-Render-FormShot')
$script:mainForm = $null; $script:mainEvents = 0
function Render-FormShot($f, $path) {
    $script:mainForm = $f
    $f.add_VisibleChanged({ $script:mainEvents++ }); $f.add_Shown({ $script:mainEvents++ })
    Real-Render-FormShot $f $path
}
Invoke-Expression $sm.Extent.Text
$shot = Join-Path $Work 'main.png'
if (Test-Path -LiteralPath $shot) { Remove-Item -LiteralPath $shot -Force }
$winsBefore = [PcrWin]::VisibleOwnWindows()
$code = Show-Main $shot
T 'Show-Main with a path returns 0' ($code -eq 0) ('got ' + $code)
T 'Show-Main wrote the picture' (Test-Path -LiteralPath $shot) $shot
T 'the main form was never visible and no Shown event came' ($script:mainEvents -eq 0 -and $script:mainForm -and -not $script:mainForm.Visible) ('events ' + $script:mainEvents)
T 'no visible window of this process appeared during Show-Main' ([PcrWin]::VisibleOwnWindows() -eq $winsBefore) ('before ' + $winsBefore + ' after ' + [PcrWin]::VisibleOwnWindows())
$bmp = New-Object Drawing.Bitmap($shot)
T 'the picture is the 1040x610 main window (plus the frame)' ($bmp.Width -ge 1040 -and $bmp.Height -ge 610 -and $bmp.Width -lt 1100) ('png ' + $bmp.Width + 'x' + $bmp.Height)
$listInk = 0; $btnBlue = 0; $dark = 0
for ($x = 0; $x -lt $bmp.Width; $x += 2) { for ($y = 0; $y -lt $bmp.Height; $y += 2) {
    $c = $bmp.GetPixel($x, $y)
    # ناحیهٔ فهرست (18..1022 × 82..412 در مختصاتِ کلاینت؛ قابِ پنجره چند پیکسل جابه‌جایش می‌کند): هر پیکسلی که رنگِ زمینهٔ فهرست (23,26,33) نیست = «جوهرِ» ردیف‌ها/سرستون‌ها
    if ($x -gt 40 -and $x -lt 1010 -and $y -gt 120 -and $y -lt 190 -and -not ($c.R -eq 23 -and $c.G -eq 26 -and $c.B -eq 33)) { $listInk++ }
    if ($c.R -eq 30 -and $c.G -eq 58 -and $c.B -eq 90) { $btnBlue++ }
    if ($c.R -eq 17 -and $c.G -eq 19 -and $c.B -eq 24) { $dark++ }
} }
$bmp.Dispose()
T 'the list is drawn: its rows (two computers) are in the picture' ($listInk -gt 800) ('non-background pixels in the list rows: ' + $listInk)
T 'the buttons are drawn: the blue «diagnose» button is in the picture' ($btnBlue -gt 500) ('blue pixels: ' + $btnBlue)
T 'the window background is in the picture' ($dark -gt 5000) ('dark pixels: ' + $dark)
Write-Host ('RESULT: ' + $ok + ' passed, ' + $bad + ' failed')
exit $(if ($bad) { 1 } else { 0 })
