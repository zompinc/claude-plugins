# wt-resume

Resumes Claude Code sessions after Windows Terminal or Windows restarts. Each pane that was running Claude when Terminal closed comes back running `claude --resume` on the same session, in the same directory, while the other panes start as plain shells.

Windows only, PowerShell 7 or Windows PowerShell.

## Install

```sh
claude plugin marketplace add zompinc/claude-plugins
claude plugin install wt-resume@zomp-tools
```

Then add this line to your PowerShell profile (`$PROFILE`):

```powershell
if (Test-Path ~/.claude/wt-resume/resume-pane.ps1) { . ~/.claude/wt-resume/resume-pane.ps1 }
```

In Windows Terminal, set `"firstWindowPreference": "persistedLayout"` so it restores your tabs and panes.

Sessions already running are only recorded once they restart. To record them right away, run the snapshot once (the path is printed by `claude plugin list`):

```powershell
& <plugin directory>/scripts/wt-pane-session.ps1 -Snapshot
```

## How it works

Every Windows Terminal pane has an id in `WT_SESSION`. With a persisted layout, Terminal saves it and gives the restored pane the same id, so it identifies the pane across a restart.

- `SessionEnd` records `{sessionId, cwd}` in `~/.claude/wt-resume/<WT_SESSION>.json` when the session ends because the pane, the window or Windows is closing. Ending it with `/exit`, Ctrl+D or `/clear` deletes the record instead. Records older than 14 days are deleted; other files in that folder are left alone.
- The profile line runs `resume-pane.ps1` in every new shell. If a record exists for the shell's pane, or `rebuild-tabs.ps1` left one for the tab it is opening, it deletes it, changes to the recorded directory and runs `claude --resume`. Shells started by Claude (`CLAUDECODE`) and shells nested under a resumed one are skipped.
- `SessionStart` copies `resume-pane.ps1` and `rebuild-tabs.ps1` to `~/.claude/wt-resume/`, so the profile line keeps working across plugin updates.

Each record is used once; the next close records whatever is running then.

`-Snapshot` reads `~/.claude/sessions/<pid>.json`, Claude Code's map of running processes to sessions, and takes each process's `WT_SESSION` from its environment block.

## When the layout itself is lost

If Terminal comes back without your tabs, there are no panes to resume into. `rebuild-tabs.ps1` reopens the sessions from their transcripts instead: every session last active in the 12 hours before the last boot gets a new tab named after its folder, with a second shell beside it. Running sessions are skipped.

Each tab opens as an ordinary shell of your default profile, and the profile line resumes the session in it, so exiting Claude leaves the shell open and Terminal saves the tab as a plain shell. The default profile must be PowerShell with the profile line installed.

```powershell
~/.claude/wt-resume/rebuild-tabs.ps1 -List                        # show what it would open
~/.claude/wt-resume/rebuild-tabs.ps1 -Save ~/sessions.json        # keep the list for later
~/.claude/wt-resume/rebuild-tabs.ps1                              # confirm, then open
~/.claude/wt-resume/rebuild-tabs.ps1 -From ~/sessions.json -Exclude scratch
```

Save the list before resuming anything by hand: resuming a session moves its transcript's timestamp out of the window.

## Notes

- Mount any drive the sessions live on before starting Terminal; otherwise `--resume` cannot find them.
- If Windows ends Terminal before its panes close, `SessionEnd` never runs and nothing is recorded. Run `-Snapshot` before a planned restart to be safe.
- Many panes resuming at once start many Claude processes at once.
