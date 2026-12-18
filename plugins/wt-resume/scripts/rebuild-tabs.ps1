<#
.SYNOPSIS
Reopen Claude sessions in new Windows Terminal tabs after the saved layout is lost.

.DESCRIPTION
Finds the Claude sessions whose transcripts were last written in the window
[-Before minus -Hours, -Before], or reads them from a list saved with -Save,
and opens one tab per session in a new Terminal window, named after the
session's folder. Each tab starts as an ordinary shell of your default
profile, which then runs `claude --resume` through the profile line, so
exiting Claude leaves the shell open and Terminal saves the tab as a plain
shell. A second shell opens beside it. Sessions still running are skipped.

-Before defaults to the last boot, so after a restart that lost the tabs,
running it with no arguments picks the sessions from before that restart.

.EXAMPLE
~/.claude/wt-resume/rebuild-tabs.ps1 -List
Show which sessions would be reopened.

.EXAMPLE
~/.claude/wt-resume/rebuild-tabs.ps1 -Save ~/sessions.json
Keep the list: resuming a session moves its transcript out of the window.

.EXAMPLE
~/.claude/wt-resume/rebuild-tabs.ps1 -From ~/sessions.json -Exclude 'scratch', 'sandbox'
#>
param(
    [datetime]$Before = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime,
    [double]$Hours = 12,
    # Read the sessions from a list saved with -Save instead of the transcripts.
    [string]$From,
    # Write the list to this file and stop.
    [string]$Save,
    # Skip sessions whose folder matches any of these regexes.
    [string[]]$Exclude = @(),
    [switch]$List,
    [switch]$Yes
)

$dir = Join-Path $env:USERPROFILE '.claude\wt-resume'

# Sessions running right now: ~/.claude/sessions/<pid>.json of live processes.
$running = @(Get-ChildItem ~/.claude/sessions -Filter *.json -ErrorAction SilentlyContinue |
    Where-Object { $_.BaseName -match '^\d+$' -and (Get-Process -Id $_.BaseName -ErrorAction SilentlyContinue) } |
    ForEach-Object { (Get-Content $_.FullName -Raw | ConvertFrom-Json).sessionId })

if ($From) {
    $found = Get-Content $From -Raw | ConvertFrom-Json | ForEach-Object {
        [pscustomobject]@{ Ended = [datetime]$_.ended; Id = $_.sessionId; Cwd = $_.cwd }
    }
} else {
    $since = $Before.AddHours(-$Hours)
    $found = Get-ChildItem ~/.claude/projects/*/*.jsonl |
        Where-Object { $_.LastWriteTime -ge $since -and $_.LastWriteTime -le $Before } |
        Sort-Object LastWriteTime |
        ForEach-Object {
            $m = Select-String $_.FullName -Pattern '"cwd":"([^"]+)"' | Select-Object -Last 1
            if ($m) {
                [pscustomobject]@{ Ended = $_.LastWriteTime; Id = $_.BaseName; Cwd = $m.Matches[0].Groups[1].Value -replace '\\\\', '\' }
            }
        }
}
$sessions = @($found | Where-Object {
        $s = $_
        $s.Id -notin $running -and -not ($Exclude | Where-Object { $s.Cwd -match $_ })
    } | Select-Object Ended, Id, Cwd, @{ n = 'Exists'; e = { Test-Path $_.Cwd } })

if (-not $sessions) { Write-Host 'No sessions to reopen.'; return }
$sessions | Format-Table -AutoSize | Out-Host
if ($Save) {
    $sessions | ForEach-Object { [pscustomobject]@{ ended = $_.Ended.ToString('s'); sessionId = $_.Id; cwd = $_.Cwd } } |
        ForEach-Object -Begin { $all = @() } -Process { $all += $_ } -End { ConvertTo-Json -InputObject $all } | Set-Content $Save -Encoding utf8
    Write-Host "Saved $($sessions.Count) sessions to $Save"
    return
}
if ($List) { return }

$missing = @($sessions | Where-Object { -not $_.Exists })
if ($missing) { Write-Warning "$($missing.Count) folder(s) missing (is their drive mounted?); those tabs open in the home folder." }
if (-not $Yes -and (Read-Host "Open $($sessions.Count) tabs? [y/N]") -notmatch '^y') { return }

# One tab at a time: leave a pending file, open the tab, and wait until its
# shell has claimed the file (resume-pane.ps1) before opening the next tab,
# so each pending file goes to the tab it was meant for. Any other shell
# that starts meanwhile can claim it too, so the second panes are only
# added once no pending file is left.
$pendingDir = Join-Path $dir 'pending'
$null = New-Item -ItemType Directory -Force $pendingDir
$window = "rebuild-$(Get-Date -Format HHmmss)"
$tabs = foreach ($s in $sessions) {
    $cwd = if ($s.Exists) { $s.Cwd } else { $HOME }
    # Tab named after the folder; suppressed so Claude and the prompt can't retitle it.
    $title = Split-Path $s.Cwd -Leaf
    $pending = Join-Path $pendingDir "$($s.Id).json"
    [pscustomobject]@{ sessionId = $s.Id; cwd = $cwd } | ConvertTo-Json -Compress | Set-Content $pending -Encoding utf8

    & wt.exe -w $window new-tab -d $cwd --title $title --suppressApplicationTitle
    $deadline = (Get-Date).AddSeconds(30)
    while ((Test-Path $pending) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 250 }
    if (Test-Path $pending) {
        Remove-Item $pending
        Write-Warning "$title`: its shell did not pick up the session (is the profile line installed?); run claude --resume $($s.Id) there."
    }
    [pscustomobject]@{ Cwd = $cwd; Title = $title }
}
$i = 0
foreach ($t in $tabs) {
    & wt.exe -w $window focus-tab -t $i `; split-pane -V -d $t.Cwd --title $t.Title --suppressApplicationTitle `; move-focus left
    $i++
}
& wt.exe -w $window focus-tab -t 0
