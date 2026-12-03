<#
.SYNOPSIS
Reopen Claude sessions in new Windows Terminal tabs after the saved layout is lost.

.DESCRIPTION
Finds the Claude sessions whose transcripts were last written in the window
[-Before minus -Hours, -Before] and opens one tab per session in a new
Terminal window: `claude --resume <id>` on the left, a plain pwsh on the
right, both in the session's folder. Sessions still running are skipped.

-Before defaults to the last boot, so after a restart that lost the tabs,
running it with no arguments picks the sessions from before that restart.

.EXAMPLE
~/.claude/wt-resume/rebuild-tabs.ps1 -List
Show which sessions would be reopened.

.EXAMPLE
~/.claude/wt-resume/rebuild-tabs.ps1 -Before '2026-11-13 07:42' -Hours 2 -Exclude estimates
#>
param(
    [datetime]$Before = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime,
    [double]$Hours = 12,
    # Skip sessions whose folder matches any of these regexes.
    [string[]]$Exclude = @(),
    [switch]$List,
    [switch]$Yes
)

$since = $Before.AddHours(-$Hours)

# Sessions running right now: ~/.claude/sessions/<pid>.json of live processes.
$running = @(Get-ChildItem ~/.claude/sessions -Filter *.json -ErrorAction SilentlyContinue |
    Where-Object { $_.BaseName -match '^\d+$' -and (Get-Process -Id $_.BaseName -ErrorAction SilentlyContinue) } |
    ForEach-Object { (Get-Content $_.FullName -Raw | ConvertFrom-Json).sessionId })

$sessions = Get-ChildItem ~/.claude/projects/*/*.jsonl |
    Where-Object { $_.LastWriteTime -ge $since -and $_.LastWriteTime -le $Before -and $_.BaseName -notin $running } |
    Sort-Object LastWriteTime |
    ForEach-Object {
        $m = Select-String $_.FullName -Pattern '"cwd":"([^"]+)"' | Select-Object -Last 1
        if (-not $m) { return }
        $cwd = $m.Matches[0].Groups[1].Value -replace '\\\\', '\'
        if ($Exclude | Where-Object { $cwd -match $_ }) { return }
        [pscustomobject]@{ Ended = $_.LastWriteTime; Id = $_.BaseName; Cwd = $cwd; Exists = Test-Path $cwd }
    }

if (-not $sessions) { Write-Host "No sessions ended between $since and $Before."; return }
$sessions | Format-Table -AutoSize | Out-Host
if ($List) { return }

$missing = @($sessions | Where-Object { -not $_.Exists })
if ($missing) { Write-Warning "$($missing.Count) folder(s) missing (is Q: mounted?); those tabs open in the home folder." }
if (-not $Yes -and (Read-Host "Open $(@($sessions).Count) tabs? [y/N]") -notmatch '^y') { return }

$wtArgs = @('-w', 'new')
foreach ($s in $sessions) {
    $dir = if ($s.Exists) { $s.Cwd } else { $HOME }
    # Tab named after the folder; suppress so Claude and the prompt can't retitle it.
    $title = Split-Path $s.Cwd -Leaf
    if ($wtArgs.Count -gt 2) { $wtArgs += ';' }
    $wtArgs += 'new-tab', '-d', $dir, '--title', $title, '--suppressApplicationTitle'
    $wtArgs += 'pwsh', '-NoExit', '-Command', "claude --resume $($s.Id)"
    $wtArgs += ';', 'split-pane', '-V', '-d', $dir, '--title', $title, '--suppressApplicationTitle'
    $wtArgs += ';', 'move-focus', 'left'
}
& wt.exe @wtArgs
