<#
 tests/push-windows.ps1 - آزمونِ «هل‌دادنِ عامل» (pcrlib.push_agent) با PowerShell ِ واقعیِ ویندوز، بدونِ هیچ نصب و بدونِ هیچ پنجره.
 اسکریپت‌های سرور (tests/push-scripts.py آن‌ها را در -Dir می‌نویسد) همان‌طور که sshd ِ ویندوز اجرا می‌کند اجرا می‌شوند: «powershell -Command "powershell
 -EncodedCommand ..."» با stdin ِ ریدایرکت‌شده. فقط متغیرِ محیطیِ ProgramData ِ همان فرایندها به پوشهٔ -Work اشاره می‌کند (چیزی در C:\ProgramData نمی‌نشیند).
 بررسی می‌کند: status خالی؛ نوشتنِ هر قطعه (مستقیم و تودرتو) و طولِ برگشتی؛ تکرارِ یک قطعه بی‌ضرر؛ قطعهٔ خراب ⇒ شکستِ تمیز (agent.ps1 دست‌نخورده، قطعه‌ها پاک)؛
 قطعهٔ گم‌شده ⇒ شکستِ تمیز؛ موفقیت (چسباندن + gunzip + SHA-256 + selfcheck + پشتیبان + جایگزینی، قطعه‌ها پاک)؛ تکرارِ swap ⇒ «از قبل بود».
 اجرا: powershell -NoProfile -File tests\push-windows.ps1 -Dir <پوشهٔ push-scripts> -Work <پوشهٔ موقت>
#>
param([Parameter(Mandatory = $true)][string]$Dir, [Parameter(Mandatory = $true)][string]$Work)
$ErrorActionPreference = 'Stop'
$script:pass = 0; $script:fail = 0
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$pd = Join-Path $Work 'ProgramData'
$agentDir = Join-Path $pd 'PCRemote'

# یک نتیجه را چاپ و می‌شمارد.
function Check([bool]$Cond, [string]$Name, [string]$Detail = '') {
    if ($Cond) { $script:pass++; Write-Host ('PASS  ' + $Name) } else { $script:fail++; Write-Host ('FAIL  ' + $Name + '  ' + $Detail) }
}

# یک اسکریپتِ سرور را مثلِ sshd ِ ویندوز اجرا می‌کند (nested = «powershell -Command "powershell -EncodedCommand ..."»؛ وگرنه مستقیم) با stdin ِ داده‌شده؛
# فقط ProgramData ِ این فرایند عوض می‌شود. برمی‌گرداند @{ Code; Out }.
function Run-Remote([string]$ScriptFile, [string]$Stdin = $null, [bool]$Nested = $true) {
    $text = [IO.File]::ReadAllText($ScriptFile)
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("`$ProgressPreference='SilentlyContinue'`n" + $text))
    $inner = 'powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand ' + $enc
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    if ($Nested) { $psi.Arguments = '-NoProfile -NonInteractive -Command "' + $inner + '"' } else { $psi.Arguments = $inner.Substring('powershell '.Length) }
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['ProgramData'] = $pd
    $p = [Diagnostics.Process]::Start($psi)
    $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if ($Stdin) { $p.StandardInput.Write($Stdin) }
    $p.StandardInput.Close()
    if (-not $p.WaitForExit(180000)) { $p.Kill(); return @{ Code = -1; Out = 'timeout' } }
    return @{ Code = $p.ExitCode; Out = ($o.Result + $e.Result) }
}

# SHA-256 ِ یک فایل (حروفِ بزرگ، مثلِ Get-FileHash).
function Sha([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }

# فایل‌های مانده از قطعه‌ها در پوشهٔ عامل.
function Parts { @(Get-ChildItem -LiteralPath $agentDir -Filter 'agent-part-*.txt' -ErrorAction SilentlyContinue) }

# همهٔ قطعه‌ها را می‌فرستد (به‌صورتِ یک در میان مستقیم/تودرتو، قطعهٔ ۱ با «\n» در پایانِ stdin) و درستیِ پاسخِ هر قطعه را می‌سنجد؛ برمی‌گرداند آیا همه درست بود.
function Send-All([int]$N, [string]$Label) {
    $allOk = $true
    for ($i = 0; $i -lt $N; $i++) {
        $f = Join-Path $Dir ('part-{0:D3}.ps1' -f $i)
        $txt = [IO.File]::ReadAllText((Join-Path $Dir ('part-{0:D3}.txt' -f $i)))
        $stdin = $txt; if ($i -eq 1) { $stdin = $txt + "`n" }
        $r = Run-Remote $f $stdin (($i % 2) -eq 0)
        $want = 'pc-remote-agent-part {0:D3} {1}' -f $i, $txt.Length
        if ($r.Out -notmatch [regex]::Escape($want)) { $allOk = $false; Write-Host ('   piece ' + $i + ' answered: ' + $r.Out.Trim()) }
    }
    Check $allOk ($Label + ': every piece is written and answers its own length (direct and nested, stdin with and without a trailing newline)')
}

if (Test-Path -LiteralPath $Work) { Remove-Item -LiteralPath $Work -Recurse -Force }
New-Item -ItemType Directory -Path $agentDir -Force | Out-Null
$exp = [IO.File]::ReadAllText((Join-Path $Dir 'expected.json')) | ConvertFrom-Json
$N = [int]$exp.pieces
$oldText = "# old agent`r`n"
$cur = Join-Path $agentDir 'agent.ps1'
[IO.File]::WriteAllText($cur, $oldText)
$oldSha = Sha $cur

$r = Run-Remote (Join-Path $Dir 'status.ps1')
Check ($r.Out.Trim() -eq 'pc-remote-parts') 'status: nothing there yet' $r.Out

Send-All $N 'first send'
$r = Run-Remote (Join-Path $Dir 'status.ps1') $null $false
$listed = @([regex]::Matches($r.Out, '\d{3}:\d+')).Count
Check ($listed -eq $N) ('status: lists all ' + $N + ' pieces with their sizes') $r.Out
$p2 = Join-Path $agentDir ('agent-part-{0}-002.txt' -f $exp.tag)
$len2 = (Get-Item -LiteralPath $p2).Length
$r = Run-Remote (Join-Path $Dir 'part-002.ps1') ([IO.File]::ReadAllText((Join-Path $Dir 'part-002.txt')))
Check ((Get-Item -LiteralPath $p2).Length -eq $len2 -and $r.Out -match 'pc-remote-agent-part 002') 'resending a piece is harmless (same file, same size)'

# قطعهٔ خراب (نیمه‌نوشته) ⇒ شکستِ تمیز
$p4 = Join-Path $agentDir ('agent-part-{0}-004.txt' -f $exp.tag)
[IO.File]::WriteAllText($p4, ([IO.File]::ReadAllText($p4)).Substring(0, 100))
$r = Run-Remote (Join-Path $Dir 'swap.ps1')
Check ($r.Out -match 'pc-remote-agent-update-failed') 'a damaged piece: the swap reports pc-remote-agent-update-failed' $r.Out
Check ((Sha $cur) -eq $oldSha) '...agent.ps1 is untouched'
Check ((Parts).Count -eq 0 -and -not (Test-Path (Join-Path $agentDir 'agent-new.ps1'))) '...pieces and agent-new.ps1 are cleaned up'

# قطعهٔ گم‌شده ⇒ شکستِ تمیز
Send-All $N 'second send'
Remove-Item -LiteralPath (Join-Path $agentDir ('agent-part-{0}-003.txt' -f $exp.tag)) -Force
$r = Run-Remote (Join-Path $Dir 'swap.ps1')
Check ($r.Out -match 'pc-remote-agent-update-failed piece 3 is missing') 'a missing piece: reported by number' $r.Out
Check ((Sha $cur) -eq $oldSha -and (Parts).Count -eq 0) '...agent.ps1 untouched, nothing left'

# موفقیت
Send-All $N 'third send'
$r = Run-Remote (Join-Path $Dir 'swap.ps1')
Check ($r.Out -match ('pc-remote-agent-updated ' + [regex]::Escape($exp.version))) 'swap: pieces joined, gunzipped, SHA-256 and selfcheck passed, agent replaced' $r.Out
Check ((Sha $cur) -eq $exp.sha) '...agent.ps1 is byte for byte the server agent (SHA-256)'
$prev = Join-Path $agentDir 'agent.prev.ps1'
Check ((Test-Path $prev) -and ((Sha $prev) -eq $oldSha)) '...the previous agent was kept as agent.prev.ps1'
Check ((Parts).Count -eq 0 -and -not (Test-Path (Join-Path $agentDir 'agent-new.ps1'))) '...pieces and agent-new.ps1 are removed'
$names = (Get-ChildItem -LiteralPath $agentDir -Force | ForEach-Object { $_.Name } | Sort-Object) -join ','
Check ($names -eq 'agent.prev.ps1,agent.ps1') '...nothing else is left in the folder (selfcheck has no side effects)' $names

# تکرارِ swap (جوابِ گم‌شده) ⇒ بی‌ضرر
$r = Run-Remote (Join-Path $Dir 'swap.ps1')
Check ($r.Out -match 'it was already in place') 'swap again: "it was already in place" (a lost answer can be retried safely)' $r.Out
Check ((Sha $cur) -eq $exp.sha) '...agent.ps1 unchanged'

Write-Host ('RESULT: {0} passed, {1} failed' -f $script:pass, $script:fail)
if ($script:fail -gt 0) { exit 1 }
