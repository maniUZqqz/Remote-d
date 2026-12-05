# ======================================================================================================
# pcr-common.ps1 - کدِ مشترکِ PowerShell ِ PC-Remote-Setup و PC-Remote-Controller (PC Remote نسخهٔ ۲.۲).
# `pc invite` / `pc invite-ctl` این فایل را در جای «جاگذارِ کدِ مشترک» داخلِ هر قالب می‌گذارد؛ پس هر فایلِ .bat خودش کامل است.
# چه دارد: فهرستِ خطاهای فارسی (کد ⇒ چه شد/علت/چه کنید/چه نصب شود/«درستش کن»)، لاگِ چرخشی، تلاشِ دوباره با backoff،
#   شناختنِ خطا از متنِ خام، پنجرهٔ خطای فارسی با دکمهٔ «درستش کن»، «تزریقِ خطا» برای آزمون، اجرای برنامه‌های کنسولی، ابزارهای شبکه.
# متغیرهایی که قالبِ میزبان باید پیش از این بخش بگذارد: $DryRun  $Silent  $NoGui  $Utf8  $Area ('setup' | 'controller')  $script:TmpDir  $Tokens
# $NoGui (آرگومانِ «nogui» یا PCR_NOGUI=1): هیچ پنجره/مرورگر/برنامهٔ گرافیکی هرگز باز نشود (آزمونِ بی‌مزاحمت روی رایانهٔ مالک)؛ هر کاری که پنجره می‌خواست فقط چاپ می‌شود.
# تابعِ تعمیرِ میزبان: Fix-Action($id, $err) ← $true/$false (هر قالب مجموعهٔ «درستش کن»های خودش را دارد).
# ======================================================================================================

# ---------------------------------------------------------------- کنسول (UTF-8) --------------------------------------------
# آیا خروجیِ استانداردِ این پردازه یک «فایلِ روی دیسک» است (نه کنسول، نه pipe)؟ با GetFileType ِ ویندوز (FILE_TYPE_DISK = 1). هر خطا ⇒ $false.
# (Add-Type فقط وقتی لازم است و فقط یک بار در هر پردازه؛ برای عاملِ سلامت — که کنسول ندارد — هرگز صدا زده نمی‌شود.)
function Stdout-IsFile {
    try {
        if (-not ('PcrWin.Native' -as [type])) {
            Add-Type -Namespace PcrWin -Name Native -MemberDefinition '[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern System.IntPtr GetStdHandle(int n); [System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern uint GetFileType(System.IntPtr h);'
        }
        return ([PcrWin.Native]::GetFileType([PcrWin.Native]::GetStdHandle(-11)) -eq 1)
    } catch { return $false }
}

# کنسول را UTF-8 (بدونِ BOM) می‌کند تا فارسی درست چاپ شود (در v2.1 فارسیِ خروجیِ هدایت‌شده «Ø³Ø±ÙˆØ±...» می‌شد). اگر خروجی به یک **فایل** هدایت شده
# (`PC-Remote-Setup.bat setup > out.txt`) در آغازِ آن یک BOM ِ UTF-8 هم می‌نویسد تا Notepad / Get-Content فایل را درست بخوانند؛ برای pipe (مثلِ
# ssh) و کنسولِ واقعی BOM نمی‌گذارد. هر خطا بی‌صدا نادیده گرفته می‌شود (کارِ SYSTEM کنسول ندارد). برای «health» هیچ‌کدامِ BOM/Add-Type اجرا نمی‌شود.
function Init-Console {
    try { $enc = New-Object Text.UTF8Encoding $false; [Console]::OutputEncoding = $enc; $global:OutputEncoding = $enc } catch { }
    try {
        if (-not ($Tokens -contains 'health') -and [Console]::IsOutputRedirected -and (Stdout-IsFile)) {
            $bom = [byte[]](0xEF, 0xBB, 0xBF); $o = [Console]::OpenStandardOutput(); $o.Write($bom, 0, 3); $o.Flush()
        }
    } catch { }
}
Init-Console

# فهرستِ خطاها (JSON؛ تنها منبعِ آن windows/errors.json روی سرور است و pc invite آن را اینجا می‌گذارد تا بدونِ اینترنت هم پیام‌ها باشند).
$ErrCatalogRaw = @'
@@ERRORS_JSON@@
'@
$script:ErrCatalog = @{}
try { foreach ($e in @((ConvertFrom-Json $ErrCatalogRaw).errors)) { $script:ErrCatalog[[string]$e.code] = $e } } catch { }
$script:Errors = New-Object System.Collections.Generic.List[object]     # خطاهای این اجرا (برای خلاصه و راهنما)
$script:LastError = $null                                               # آخرین خطا: @{code; message; step; at}
$script:Cleared = @{}                                                   # (آزمون) کدهایی که تعمیرشان اجرا شد: تزریقِ آن‌ها دیگر تکرار نمی‌شود
$script:LogFile = $null                                                 # فایلِ لاگِ این اجرا (یا $null اگر نوشته نمی‌شود)
$script:LogTail = New-Object System.Collections.Generic.List[string]    # ته‌ِ لاگ در حافظه (برای فرستادن به سرور)

# ---------------------------------------------------------------- لاگ ----------------------------------------------------
# پوشهٔ لاگ را می‌سازد، فایلِ قبلی را «چرخش» می‌دهد (بالای ۱ مگابایت ⇒ name.1.log … name.4.log) و مطمئن می‌شود فایل «UTF-8 با BOM» است.
# در dryrun، تنها اگر PCR_LOG_DIR داده شده بنویسد.
function Log-Init($dir, $name) {
    if ($env:PCR_LOG_DIR) { $dir = $env:PCR_LOG_DIR } elseif ($DryRun) { $script:LogFile = $null; return }
    try {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $f = Join-Path $dir $name
        if ((Test-Path -LiteralPath $f) -and ((Get-Item -LiteralPath $f).Length -gt 1MB)) {
            $stem = [IO.Path]::GetFileNameWithoutExtension($name)
            Remove-Item -LiteralPath (Join-Path $dir ($stem + '.4.log')) -Force -ErrorAction SilentlyContinue
            foreach ($i in 3, 2, 1) { if (Test-Path -LiteralPath (Join-Path $dir ($stem + '.' + $i + '.log'))) { Move-Item -LiteralPath (Join-Path $dir ($stem + '.' + $i + '.log')) -Destination (Join-Path $dir ($stem + '.' + ($i + 1) + '.log')) -Force } }
            Move-Item -LiteralPath $f -Destination (Join-Path $dir ($stem + '.1.log')) -Force
        }
        # فایلِ لاگ همیشه «UTF-8 با BOM» است (v2.2): Notepad/Get-Content ِ ویندوز بی‌BOM را ANSI می‌خوانند و فارسی خراب می‌شد (و لاگِ فرستاده‌شده به سرور هم).
        $bom = [byte[]](0xEF, 0xBB, 0xBF)
        if (-not (Test-Path -LiteralPath $f) -or (Get-Item -LiteralPath $f).Length -eq 0) { [IO.File]::WriteAllBytes($f, $bom) }
        else {
            $head = New-Object byte[] 3
            $fs = [IO.File]::OpenRead($f); try { [void]$fs.Read($head, 0, 3) } finally { $fs.Close() }
            if (-not ($head[0] -eq 0xEF -and $head[1] -eq 0xBB -and $head[2] -eq 0xBF)) { [IO.File]::WriteAllBytes($f, ($bom + [IO.File]::ReadAllBytes($f))) }       # لاگِ قدیمی (بی‌BOM، همان UTF-8) ← با BOM
        }
        $script:LogFile = $f
    } catch { $script:LogFile = $null }
}

# رمزها و کلیدها را از یک متن می‌پوشاند (برای لاگ و پیام‌ها): --password "..."، "password":"..." و مانندِ آن.
function Mask-Secret($s) {
    $t = [string]$s
    $t = [regex]::Replace($t, '(--password\s+"?)[^"\s]+', '${1}***')
    $t = [regex]::Replace($t, '("?(password|rd_password|enroll_key|tunnel_key|passwd)"?\s*[:=]\s*"?)[^",\s}]+', '${1}***', 'IgnoreCase')
    return $t
}

# یک خط به لاگ می‌نویسد: «[زمان] [سطح] پیام» (رمزها پوشانده می‌شوند). سطح: INFO | WARN | ERROR. شکستِ نوشتن هرگز کار را نمی‌شکند.
function Log($level, $msg) {
    $line = '[' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '] [' + $level + '] ' + (Mask-Secret $msg)
    $script:LogTail.Add($line)
    if ($script:LogTail.Count -gt 600) { $script:LogTail.RemoveRange(0, 200) }
    if ($script:LogFile) { try { [IO.File]::AppendAllText($script:LogFile, $line + "`r`n", $Utf8) } catch { } }
}

# یک پیام را روی کنسول می‌نویسد و در لاگ هم می‌گذارد.
function Say($m) { Write-Host $m; Log 'INFO' ([string]$m) }

# در حالتِ dryrun: کاری را که «انجام می‌شد» چاپ می‌کند.
function Dry($what) { Say ('[dry-run] ' + $what) }

# ته‌ِ لاگِ این اجرا به‌صورتِ یک متن (حداکثر $n خط؛ برای فرستادن به سرور و پنجرهٔ جزئیات).
function Log-Text($n) {
    if (-not $n) { $n = 200 }
    $take = @($script:LogTail | Select-Object -Last $n)
    return ($take -join "`n")
}

# ---------------------------------------------------------------- آزمون: تزریقِ خطا ------------------------------------------
# آیا آزمونگر خواسته این خطا (کد یا E0xx) «تزریق» شود؟ فقط در dryrun یا وقتی PCR_TEST=1 کار می‌کند (روی اجرای واقعی هرگز) و
# بعد از اجرای تعمیرِ همان کد دیگر تکرار نمی‌شود (تا «تعمیر ⇒ دوباره تلاش ⇒ موفق» دیده شود). متغیر: PCR_INJECT=PCR-E005,E009
function Test-Inject($code) {
    if (-not ($DryRun -or $env:PCR_TEST -eq '1')) { return $false }
    if ($script:Cleared.ContainsKey($code)) { return $false }
    $list = @("$env:PCR_INJECT" -split '[,\s]+' | Where-Object { $_ })
    return (($list -contains $code) -or ($list -contains ($code -replace '^PCR-', '')))
}

# در آزمون: اگر این کد تزریق شده، با همان پیامِ خامی که خطای واقعی می‌داد پرتاب می‌کند (پس تطبیقِ «پیامِ خام ⇒ کد» هم آزموده می‌شود).
function Inject-Throw($code, $msg) {
    if (Test-Inject $code) { throw $msg }
}

# مقدارِ ساختگیِ آزمون (متغیرِ PCR_MOCK_<NAME>)؛ فقط در dryrun / PCR_TEST=1، وگرنه $default.
function Mock-Value($name, $default) {
    if (-not ($DryRun -or $env:PCR_TEST -eq '1')) { return $default }
    $v = [Environment]::GetEnvironmentVariable('PCR_MOCK_' + $name)
    if ($v) { return $v }
    return $default
}

# ---------------------------------------------------------------- خطاهای فارسی ---------------------------------------------
# ورودیِ فهرستِ خطا برای یک کد؛ کدِ ناشناخته ⇒ «خطای ناشناخته» (PCR-E090 / PCR-E190).
function Err-Entry($code) {
    if ($script:ErrCatalog.ContainsKey([string]$code)) { return $script:ErrCatalog[[string]$code] }
    return $script:ErrCatalog[$(if ($Area -eq 'controller') { 'PCR-E190' } else { 'PCR-E090' })]
}

# متنِ خامِ یک خطا (پیامِ ssh، استثنا ...) ← کدِ شناخته‌شده: از میانِ الگوهای هم‌حوزه، آنکه «طولانی‌ترین» تطبیق را دارد برنده است؛
# چیزی نخورد ⇒ $default.
function Err-Match($text, $default) {
    $best = $null; $bestLen = 0
    foreach ($k in ($script:ErrCatalog.Keys | Sort-Object)) {
        $e = $script:ErrCatalog[$k]
        if ($e.area -ne $Area) { continue }
        foreach ($p in @($e.patterns)) {
            if (-not $p) { continue }
            $m = [regex]::Match([string]$text, [string]$p, 'IgnoreCase')
            if ($m.Success -and $m.Length -gt $bestLen) { $best = [string]$e.code; $bestLen = $m.Length }
        }
    }
    if ($best) { return $best }
    return $default
}

# خطوطِ فارسیِ یک خطا برای کنسول/لاگ/پنجره/راهنما: عنوان، چه شد، علت، چه کنید، چه نصب شود، «درستش کن»، و (برای ناشناخته) مرحله + پیامِ اصلی + مسیرِ لاگ.
function Fa-Lines($o) {
    $l = @(([string]$o.code + '  ' + $o.title), ('چه شد: ' + $o.what), ('علتِ احتمالی: ' + $o.cause), ('چه کنید: ' + $o.todo))
    if ($o.install_text) { $l += ('چه نصب شود: ' + $o.install_text + $(if ($o.install_url) { '  ' + $o.install_url } else { '' })) }
    if ($o.fix_label) { $l += ('«درستش کن»: ' + $o.fix_label + $(if ($o.auto) { ' (خودکار)' } else { '' })) }
    if ($o.code -eq 'PCR-E090' -or $o.code -eq 'PCR-E190') {
        $l += ('مرحله: ' + $o.step)
        $l += ('پیامِ اصلی: ' + $o.detail)
        if ($script:LogFile) { $l += ('لاگ: ' + $script:LogFile) }
    } elseif ($o.detail) { $l += ('جزئیاتِ فنی: ' + $o.detail) }
    return $l
}

# یک خطا را «ثبت» می‌کند: شیءِ کاملِ فارسی می‌سازد، به فهرستِ خطاهای این اجرا می‌افزاید، آخرین خطا را می‌گذارد، روی کنسول (کد + خطوطِ فارسی)
# و در لاگ می‌نویسد، و شیء را برمی‌گرداند. ورودی: کد، متنِ خامِ خطا، نامِ مرحله.
function Report-Error($code, $detail, $step) {
    $e = Err-Entry $code
    $o = [pscustomobject]@{
        code = [string]$e.code; severity = [string]$e.severity; title = [string]$e.title; what = [string]$e.what; cause = [string]$e.cause
        todo = [string]$e.todo; fix = [string]$e.fix; fix_label = [string]$e.fix_label; auto = [bool]$e.auto
        install_text = [string]$e.install_text; install_url = [string]$e.install_url; detail = (Mask-Secret $detail); step = [string]$step
        at = (Get-Date).ToString('s') }
    $script:Errors.Add($o)
    if ($o.severity -ne 'info') { $script:LastError = @{ code = $o.code; message = ([string]$o.detail); step = $o.step; at = $o.at } }
    Say ('[!] ' + $o.code + '  step: ' + $step + '  ' + $o.detail)
    foreach ($ln in (Fa-Lines $o)) { Say ('    [fa] ' + $ln) }
    Log 'ERROR' ($o.code + ' @ ' + $step + ': ' + $o.detail)
    return $o
}

# ---------------------------------------------------------------- پنجره‌های فارسی (WinForms) ---------------------------------
# WinForms را بار می‌کند (یک بار).
function Ensure-WinForms {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
}

# آیا می‌توان پنجره نشان داد؟ (نه nogui، نه dryrun، نه silent، و نشستِ تعاملی)
function Can-Ask { return (-not $NoGui -and -not $DryRun -and -not $Silent -and [Environment]::UserInteractive) }

# یک فرمِ کوچکِ تیره و راست‌به‌چپ می‌سازد (عنوان، عرض، ارتفاع). در حالتِ عکس‌گرفتنِ آزمون (PCR_SHOT_DIR) بیرون از صفحه و شفاف است.
function New-Dark($title, $w, $h) {
    Ensure-WinForms
    $f = New-Object Windows.Forms.Form
    $f.Text = $title; $f.ClientSize = New-Object Drawing.Size($w, $h); $f.StartPosition = 'CenterScreen'
    $f.RightToLeft = 'Yes'; $f.RightToLeftLayout = $true
    $f.BackColor = [Drawing.Color]::FromArgb(17, 19, 24); $f.ForeColor = [Drawing.Color]::FromArgb(230, 232, 238)
    $f.Font = New-Object Drawing.Font('Tahoma', 10); $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.TopMost = $true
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
    if ($multi) { $t.Multiline = $true; $t.ScrollBars = 'Vertical' }
    $form.Controls.Add($t); return $t
}

# فرم را یا نشان می‌دهد (ShowDialog) یا — در آزمون با PCR_SHOT_DIR — بیرون از صفحه و شفاف عکس می‌گیرد و می‌بندد (بدونِ مزاحمت برای کاربر).
# برمی‌گرداند 'shot' در حالتِ عکس، 'nogui' در حالتِ بی‌پنجره، وگرنه نتیجهٔ ShowDialog.
function Show-Or-Shoot($f, $shotName) {
    if ($NoGui) { try { $f.Dispose() } catch { }; Say ('[nogui] the window «' + $shotName + '» is not shown'); return 'nogui' }      # هیچ پنجره‌ای ساخته/نشان داده نمی‌شود
    if ($env:PCR_SHOT_DIR) {
        $f.StartPosition = 'Manual'; $f.Location = New-Object Drawing.Point(-32000, -32000); $f.ShowInTaskbar = $false; $f.Opacity = 0; $f.TopMost = $false
        $f.Show(); $f.Refresh(); [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 250; [Windows.Forms.Application]::DoEvents()
        try {
            New-Item -ItemType Directory -Force -Path $env:PCR_SHOT_DIR | Out-Null
            $bmp = New-Object Drawing.Bitmap($f.Width, $f.Height)
            $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $f.Width, $f.Height)))
            $bmp.Save((Join-Path $env:PCR_SHOT_DIR ($shotName + '.png')), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
        } catch { }
        $f.Close(); $f.Dispose()
        return 'shot'
    }
    return $f.ShowDialog()
}

# پنجرهٔ خطای فارسی: عنوانِ قرمز + متنِ کامل (چه شد/علت/چه کنید/چه نصب شود) + دکمه‌های «درستش کن» (اگر تعمیر دارد)، «دوباره تلاش کن»،
# «باز کردنِ لینکِ نصب» (اگر هست)، «نمایشِ لاگ» و «بستن». برمی‌گرداند 'fix' | 'retry' | 'close'.
function Show-FaDialog($o, $canRetry) {
    if ($NoGui) { return 'close' }
    $f = New-Dark ('PC Remote - مشکل ' + $o.code) 720 470
    $t = Add-Lbl $f ($o.code + '  ' + $o.title) 18 14 680
    $t.Font = New-Object Drawing.Font('Tahoma', 13, [Drawing.FontStyle]::Bold); $t.ForeColor = [Drawing.Color]::FromArgb(249, 138, 138); $t.Size = New-Object Drawing.Size(680, 34)
    $box = Add-Box $f ((Fa-Lines $o | Select-Object -Skip 1) -join "`r`n`r`n") 18 54 684 $true 300
    $box.ReadOnly = $true; $box.Font = New-Object Drawing.Font('Tahoma', 10.5)
    $script:DialogResult = 'close'
    $x = 18
    if ($o.fix -and $o.fix -ne 'retry') { $b = Add-Btn $f 'درستش کن' $x 372 160 { $script:DialogResult = 'fix'; $f.Close() }; $b.BackColor = [Drawing.Color]::FromArgb(25, 78, 49); $x += 170 }
    if ($canRetry) { Add-Btn $f 'دوباره تلاش کن' $x 372 160 { $script:DialogResult = 'retry'; $f.Close() } | Out-Null; $x += 170 }
    if ($o.install_url) { $u = $o.install_url; Add-Btn $f 'باز کردنِ لینکِ نصب' $x 372 160 { try { Start-Process $u } catch { } } | Out-Null; $x += 170 }
    Add-Btn $f 'نمایشِ لاگ' 18 418 160 { if ($script:LogFile) { try { Start-Process explorer.exe -ArgumentList ('/select,"' + $script:LogFile + '"') } catch { } } } | Out-Null
    Add-Btn $f 'بستن' 542 418 160 { $script:DialogResult = 'close'; $f.Close() } | Out-Null
    $null = Show-Or-Shoot $f ('error-' + $o.code)
    return $script:DialogResult
}

# بعد از یک خطا چه کنیم؟ برمی‌گرداند 'fix' | 'retry' | 'stop'.
#   بی‌پنجره (dryrun / silent / nogui / بدونِ نشستِ تعاملی): اگر تعمیرِ «خودکار» دارد ⇒ 'fix' وگرنه 'stop' (در dryrun پنجره‌ای که نشان می‌دادیم چاپ می‌شود)
#   با پنجره: پنجرهٔ فارسی و انتخابِ کاربر.
function Decide-Action($o, $canRetry) {
    if ($DryRun -or $Silent -or $NoGui -or -not [Environment]::UserInteractive) {
        if ($DryRun) {
            $btns = @($(if ($o.fix) { 'درستش کن (' + $o.fix + ')' }), $(if ($canRetry) { 'دوباره تلاش کن' }), 'بستن') | Where-Object { $_ }
            Dry ('would show the Persian error dialog for ' + $o.code + ' with buttons: ' + ($btns -join ' | '))
        }
        if ($o.fix -and $o.fix -ne 'retry' -and $o.auto) { return 'fix' }
        return 'stop'
    }
    $r = Show-FaDialog $o $canRetry
    if ($r -eq 'fix') { return 'fix' }
    if ($r -eq 'retry') { return 'retry' }
    return 'stop'
}

# تعمیرِ یک خطا را اجرا می‌کند (Fix-Action ِ قالبِ میزبان). در آزمون، پس از آن تزریقِ همان کد خاموش می‌شود. برمی‌گرداند موفقیت.
function Apply-Fix($o) {
    if (-not $o.fix -or $o.fix -eq 'retry') { return $true }
    Say ('    [fix] ' + $o.fix + '   (for ' + $o.code + ')')
    $ok = $false
    try { $ok = [bool](Fix-Action $o.fix $o) } catch { Log 'ERROR' ('fix ' + $o.fix + ' failed: ' + $_.Exception.Message) }
    if ($DryRun -or $env:PCR_TEST -eq '1') { $script:Cleared[$o.code] = $true }
    Log 'INFO' ('fix ' + $o.fix + ' -> ' + $ok)
    return $ok
}

# ---------------------------------------------------------------- تلاشِ دوباره / شبکه -------------------------------------------
# $body را تا $attempts بار (پیش‌فرض ۴) اجرا می‌کند؛ بینِ تلاش‌ها «backoff» ِ نمایی (۳، ۶، ۱۲ ... ثانیه + کمی تصادفی) صبر می‌کند.
# موفق ⇒ نتیجهٔ $body؛ همه شکست ⇒ آخرین خطا دوباره پرتاب می‌شود. اگر پیامِ خطا با $stopPattern بخورد فوراً پرتاب می‌شود (تکرارش فایده ندارد).
# در dryrun / PCR_NO_SLEEP=1 صبر نمی‌کند.
function Invoke-Retry($what, [scriptblock]$body, $attempts, $baseDelay, $stopPattern) {
    if (-not $attempts) { $attempts = 4 }
    if (-not $baseDelay) { $baseDelay = 3 }
    $last = $null
    for ($i = 1; $i -le $attempts; $i++) {
        try { return (& $body) } catch {
            $last = $_
            if ($stopPattern -and ($_.Exception.Message -match $stopPattern)) { throw $last }      # خطای «بی‌فایده برای تکرار» (کلید رد شد، کلیدِ میزبان عوض شد)
            Log 'WARN' ($what + ': attempt ' + $i + '/' + $attempts + ' failed: ' + $_.Exception.Message)
            if ($i -lt $attempts) {
                $d = [int]([Math]::Min(60, $baseDelay * [Math]::Pow(2, $i - 1)) + (Get-Random -Minimum 0 -Maximum 2))
                if ($DryRun -or $env:PCR_NO_SLEEP -eq '1') { Say ('    ' + $what + ': attempt ' + $i + ' failed; would retry in ' + $d + ' s') }
                else { Say ('    ' + $what + ' failed (attempt ' + $i + '/' + $attempts + '): trying again in ' + $d + ' s ...'); Start-Sleep -Seconds $d }
            }
        }
    }
    throw $last
}

# آیا اتصالِ TCP به host:port در $timeoutMs میلی‌ثانیه (پیش‌فرض ۴۰۰۰) برقرار می‌شود؟
function Test-Tcp($hostName, $port, $timeoutMs) {
    if (-not $timeoutMs) { $timeoutMs = 4000 }
    $c = New-Object Net.Sockets.TcpClient
    try {
        $iar = $c.BeginConnect($hostName, [int]$port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($timeoutMs, $false)) { return $false }
        $c.EndConnect($iar)
        return $true
    } catch { return $false } finally { $c.Close() }
}

# آیا نامِ یک سایت به نشانی تبدیل می‌شود؟ (DNS)
function Test-Dns($name) {
    try { return (@([Net.Dns]::GetHostAddresses($name)).Count -gt 0) } catch { return $false }
}

# ---------------------------------------------------------------- ابزارهای سیستم ------------------------------------------------
# آیا این اجرا با دسترسیِ Administrator است؟
function Is-Admin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# مسیرِ یک برنامهٔ OpenSSH (ssh.exe, ssh-keygen.exe, sshd.exe, scp.exe) را پیدا می‌کند: System32\OpenSSH، Program Files\OpenSSH، (کنترلر:
# $script:PortableSsh)، PATH؛ نبود ⇒ $null.
function Find-Tool($name) {
    $dirs = @((Join-Path $env:SystemRoot 'System32\OpenSSH'), (Join-Path $env:ProgramFiles 'OpenSSH'))
    if ($script:PortableSsh) { $dirs += $script:PortableSsh }
    foreach ($d in $dirs) {
        $p = Join-Path $d $name
        if (Test-Path -LiteralPath $p) { return $p }
    }
    $c = Get-Command $name -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    return $null
}

# یک برنامهٔ کنسولی را اجرا می‌کند و {Code, Out, Err} برمی‌گرداند (ورودیِ اختیاری از فایل؛ بعد از $timeoutSec ثانیه (پیش‌فرض ۱۸۰) کشته و کد ۱۲۴).
# خروجی‌ها در فایلِ موقتِ $script:TmpDir گرفته می‌شوند و همان لحظه پاک می‌شوند. در dryrun فقط چاپ و نتیجهٔ ساختگی.
function Run-Native($exe, $argLine, $stdinFile, $timeoutSec) {
    if ($DryRun) { Dry ('run ' + $exe + ' ' + ($argLine -replace '--password "[^"]*"', '--password "***"')); return @{ Code = 0; Out = ''; Err = '' } }
    New-Item -ItemType Directory -Force -Path $script:TmpDir | Out-Null
    $base = Join-Path $script:TmpDir ('run-' + [guid]::NewGuid().ToString('N'))
    $p = @{ FilePath = $exe; ArgumentList = $argLine; NoNewWindow = $true; PassThru = $true; RedirectStandardOutput = ($base + '.out'); RedirectStandardError = ($base + '.err') }
    if ($stdinFile) { $p.RedirectStandardInput = $stdinFile }
    $proc = Start-Process @p
    $null = $proc.Handle
    $to = $(if ($timeoutSec) { [int]$timeoutSec } else { 180 })
    $timedOut = $false
    if (-not $proc.WaitForExit($to * 1000)) { $timedOut = $true; try { $proc.Kill() } catch { } }
    $o = ''; $e = ''
    if (Test-Path -LiteralPath ($base + '.out')) { $o = [IO.File]::ReadAllText($base + '.out') }
    if (Test-Path -LiteralPath ($base + '.err')) { $e = [IO.File]::ReadAllText($base + '.err') }
    Remove-Item -LiteralPath ($base + '.out'), ($base + '.err') -Force -ErrorAction SilentlyContinue
    return @{ Code = $(if ($timedOut) { 124 } else { $proc.ExitCode }); Out = $o; Err = $e }
}

# ته‌ِ یک فایلِ متنی (آخرین $n خط) یا '' اگر نیست. «-Encoding UTF8» صریح است: بدونِ آن Get-Content ِ ویندوز فایلِ بی‌BOM را ANSI می‌خواند و فارسیِ لاگ
# «Ø³Ø±ÙˆØ±...» می‌شد (دیده‌شده در diag-*.json ِ سرور)؛ با BOM یا بی‌BOM هر دو درست خوانده می‌شود.
function Tail-File($path, $n) {
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    try { return ((Get-Content -LiteralPath $path -Tail $n -Encoding UTF8 -ErrorAction Stop) -join "`n") } catch { return '' }
}

# متنِ ساده را برای گذاشتن در HTML امن می‌کند (& < > ← نهادِ HTML).
function Esc($s) { return ([string]$s).Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;') }

# یک نشانی را باز می‌کند (مرورگر / تنظیمات ویندوز)؛ در dryrun/silent فقط می‌گوید.
function Open-Url($u) {
    if ($DryRun -or $NoGui) { Say ('[' + $(if ($NoGui) { 'nogui' } else { 'dry-run' }) + '] open ' + $u); return }
    if ($Silent) { return }
    try { Start-Process $u } catch { Log 'WARN' ('could not open ' + $u) }
}
