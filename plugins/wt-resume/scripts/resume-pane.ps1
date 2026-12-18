# Dot-sourced from the PowerShell profile. Resumes the Claude session this
# Windows Terminal pane was running when Terminal last closed, as recorded by
# wt-pane-session.ps1, or the session rebuild-tabs.ps1 opened this tab for.
# Skipped in shells that Claude itself starts and in shells nested under a
# resumed one. Claude runs inside this shell, so exiting it leaves the shell.

if ($env:WT_SESSION -and -not $env:CLAUDECODE -and -not $env:CLAUDE_PANE_RESUMED) {
    $wtResumeDir = "$env:USERPROFILE\.claude\wt-resume"
    $wtResumeFile = "$wtResumeDir\$env:WT_SESSION.json"
    if (-not (Test-Path $wtResumeFile)) {
        # rebuild-tabs.ps1 leaves a pending file while it opens a tab.
        $wtResumeFile = Get-ChildItem "$wtResumeDir\pending" -Filter *.json -ErrorAction SilentlyContinue |
            Where-Object LastWriteTime -gt (Get-Date).AddMinutes(-2) |
            Select-Object -First 1 -ExpandProperty FullName
    }
    if ($wtResumeFile) {
        # Moving the file claims it: if another shell got there first, the move fails.
        $wtResumeClaim = "$wtResumeDir\$env:WT_SESSION.claimed"
        try { [IO.File]::Move($wtResumeFile, $wtResumeClaim) } catch { $wtResumeFile = $null }
    }
    if ($wtResumeFile) {
        $env:CLAUDE_PANE_RESUMED = 1
        # Consumed now; the SessionEnd hook records the pane again at the next close.
        $wtResumePane = Get-Content $wtResumeClaim -Raw | ConvertFrom-Json
        Remove-Item $wtResumeClaim
        if (Test-Path $wtResumePane.cwd) { Set-Location $wtResumePane.cwd }
        claude --resume $wtResumePane.sessionId
    }
    Remove-Variable wtResume* -ErrorAction SilentlyContinue
}
