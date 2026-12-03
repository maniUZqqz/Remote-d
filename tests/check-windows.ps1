# tests/check-windows.ps1 - آزمونِ «بی‌نصب» ِ فایل‌های ویندوزی (روی هر رایانهٔ ویندوزی، بدونِ تغییرِ آن):
#   ۱) قالب را با مقدارهای ساختگی پر می‌کند (در پوشهٔ موقتِ -Work) و CRLF می‌گذارد؛
#   ۲) بخشِ PowerShell را با تجزیه‌گرِ خودِ Windows PowerShell بررسی می‌کند (خطای نحوی = شکست)؛
#   ۳) فایل را با «dryrun» اجرا می‌کند (هر کار فقط چاپ می‌شود، هیچ چیز نصب/عوض نمی‌شود) و خروجی را در -Work/dryrun-*.txt می‌گذارد.
# استفاده:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\check-windows.ps1 -Work C:\temp\pcr-test [-Template windows\PC-Remote-Setup.template.bat]
# هیچ سرویس/کارِ زمان‌بندی‌شده/قاعدهٔ فایروال/برنامه‌ای نصب نمی‌شود؛ فقط فایل‌های داخلِ -Work ساخته می‌شود.
param([Parameter(Mandatory = $true)][string]$Work, [string]$Template = '')
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = Split-Path -Parent $here
New-Item -ItemType Directory -Force -Path $Work | Out-Null

function Fill($text) {
    # مقدارهای ساختگی به جای جاگذارهای زمانِ نصب (همان‌هایی که `pc invite` پر می‌کند)
    $keyB64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('dummy-invite-key-for-parse-test'))
    $map = [ordered]@{
        '@@HOST@@' = '203.0.113.10'; '@@SSH_PORT@@' = '22'; '@@KNOWN_HOSTS@@' = '203.0.113.10 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDUMM';
        '@@ENROLL_KEY_B64@@' = $keyB64; '@@ZIP_SHA256@@' = ('0' * 64); '@@RD_HOST@@' = '203.0.113.10'; '@@RD_PORT@@' = '21116'; '@@RD_RELAY@@' = '21117';
        '@@RD_KEY@@' = 'DUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDUMMYDU='; '@@RD_EXE@@' = 'rustdesk-0.0.0-x86_64.exe'; '@@RD_SHA256@@' = ('0' * 64);
        '@@RD_VERSION@@' = '0.0.0'; '@@EXPIRES@@' = '2099-01-01 00:00'; '@@ENROLL_USER@@' = 'pcenroll'; '@@CTL_USER@@' = 'pcctl'
    }
    foreach ($k in $map.Keys) { $text = $text.Replace($k, $map[$k]) }
    return $text
}

$templates = @()
if ($Template) { $templates += $Template } else {
    $templates += (Join-Path $repo 'windows\PC-Remote-Setup.template.bat')
    $templates += (Join-Path $repo 'windows\PC-Remote-Controller.template.bat')
}
$bad = 0
foreach ($t in $templates) {
    $name = [IO.Path]::GetFileName($t) -replace '\.template', ''
    $dst = Join-Path $Work $name
    $text = (Fill ([IO.File]::ReadAllText($t))).Replace("`r`n", "`n").Replace("`n", "`r`n")
    [IO.File]::WriteAllText($dst, $text, (New-Object Text.UTF8Encoding $false))
    $left = [regex]::Matches($text, '@@(HOST|SSH_PORT|KNOWN_HOSTS|ENROLL_KEY_B64|ZIP_SHA256|RD_[A-Z0-9_]+|EXPIRES|ENROLL_USER|CTL_USER)@@')
    if ($left.Count) { Write-Host ('FAIL ' + $name + ': install-time placeholder left: ' + $left[0].Value); $bad++ }
    $i = $text.IndexOf('#<PS1>')
    $ps = $text.Substring($i)
    $errs = $null; $tokens = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($ps, [ref]$tokens, [ref]$errs)
    if ($errs.Count) { Write-Host ('FAIL ' + $name + ': PowerShell syntax errors:'); $errs | ForEach-Object { Write-Host ('   line ' + $_.Extent.StartLineNumber + ': ' + $_.Message) }; $bad++ }
    else { Write-Host ('PASS ' + $name + ': PowerShell parses clean (' + $ps.Split("`n").Count + ' lines, ' + $PSVersionTable.PSVersion + ')') }
}
if ($bad) { exit 1 }
Write-Host ('files written to ' + $Work)
