# Vibe Loop demo: replay a recorded run in the viewer window. No model calls, no project, nothing written outside TEMP.
# Usage: powershell -File demo.ps1 [-Events <recorded events.jsonl>] [-Speed 1.0] [-Loop] [-NoBrowser]
# Plays the recording once and stops, leaving the final state on screen; -Loop repeats it. One demo at a time.
# The window title and a first event say plainly that this is a replay and no AI is running.
[CmdletBinding()]
param([string]$Events, [double]$Speed = 1.0, [switch]$Loop, [switch]$Once, [switch]$NoBrowser)
$ErrorActionPreference = 'Stop'
# $PSScriptRoot is empty inside param defaults under "powershell -File" on Windows PowerShell 5.1, so resolve here.
$kit = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if (!$Events) {
    $Events = @('demo\demo-events.jsonl') |
        ForEach-Object { Join-Path $kit $_ } | Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
}
if (!$Events -or ![IO.File]::Exists($Events)) { throw 'No recorded run to replay was found in the kit.' }

# Tests set VIBE_LOOP_DEMO_LOCK so they never collide with a demo the owner has open.
$lockName = if ($env:VIBE_LOOP_DEMO_LOCK) { 'Local\VibeLoopDemo-' + ($env:VIBE_LOOP_DEMO_LOCK -replace '[^A-Za-z0-9-]', '') } else { 'Local\VibeLoopDemo' }
$mutex = New-Object Threading.Mutex($false, $lockName)
if (!$mutex.WaitOne(0)) { Write-Host 'The Vibe Loop demo is already open.'; return }
try {
    $utf8 = New-Object Text.UTF8Encoding($false)
    $lines = @([IO.File]::ReadAllLines($Events, $utf8) | Where-Object { $_.Trim() })
    $records = @($lines | ForEach-Object { $_ | ConvertFrom-Json })
    # Pause before the next event: from the recorded clock where present, else a reading pace; 0.4 to 6 s.
    function Pause($i) {
        $e = $records[$i]
        $wait = switch ($e.kind) { 'proposal' { 6 } 'approved' { 3 } 'working' { 1.5 } 'handoff' { 1.2 } 'end' { 4 } default { 0.8 } }
        if ($i + 1 -lt $records.Count -and $e.utc -and $records[$i + 1].utc) {
            try { $wait = ([DateTime]$records[$i + 1].utc - [DateTime]$e.utc).TotalSeconds } catch { }
        }
        [Math]::Min(6, [Math]::Max(0.4, $wait)) / [Math]::Max(0.1, $Speed)
    }
    $temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    $dir = Join-Path $temp ('vibe-graph-' + [guid]::NewGuid().ToString('N'))
    $project = Join-Path $temp 'demo'
    [void][IO.Directory]::CreateDirectory($dir)
    [void][IO.Directory]::CreateDirectory($project)
    $log = Join-Path $dir 'events.jsonl'
    [IO.File]::WriteAllText((Join-Path $dir 'session.json'), (@{project=$project;engine='codex';demo=$true} | ConvertTo-Json), $utf8)
    $label = '{"kind":"demo","text":"Demo: a replay of a recorded run. No AI is running and nothing is being changed."}'
    [IO.File]::WriteAllText($log, '', $utf8)
    $url = & (Join-Path $kit 'start.ps1') -Project $project -Task 'Vibe Loop demo' -LiveDirectory $dir -PreviewOnly -NoBrowser:$NoBrowser
    Write-Host "Vibe Loop demo is open. Link: $url"
    # The window is closed once its page stops asking the viewer for events (the server notes each visit in 'visited').
    # 90 s allows for a minimised window, whose timers the browser slows to about one a minute.
    $visited = Join-Path $dir 'visited'
    # Watch whenever a window may be open: every mode except none (an unknown value falls back to app).
    $watch = !$NoBrowser -and !$env:VIBE_LOOP_OPEN_LOG -and $env:VIBE_LOOP_VIEWER -ne 'none'
    $seen = $false
    function WindowOpen { [IO.File]::Exists($visited) -and ((Get-Date) - (Get-Item -LiteralPath $visited).LastWriteTime).TotalSeconds -lt 90 }
    try {
        do {
            [IO.File]::WriteAllText($log, $label + [Environment]::NewLine, $utf8)   # a reset log makes the viewer start over
            Start-Sleep -Seconds 2
            for ($i = 0; $i -lt $lines.Count; $i++) {
                [IO.File]::AppendAllText($log, $lines[$i] + [Environment]::NewLine, $utf8)
                Start-Sleep -Milliseconds ([int](1000 * (Pause $i)))
                if ($watch) {
                    $open = WindowOpen
                    if ($open) { $seen = $true } elseif ($seen) { return }
                }
            }
            if ($Loop -and !$Once) { Start-Sleep -Seconds 15 }
        } until (!$Loop -or $Once)
        # Finished: the server keeps the final state for 30 minutes after the window was last open, then exits.
        [IO.File]::WriteAllText((Join-Path $dir 'done'), 'demo finished', $utf8)
        return
    } finally {
        # Closed early or interrupted: stop the viewer now. A finished replay has written done instead.
        if ([IO.Directory]::Exists($dir) -and ![IO.File]::Exists((Join-Path $dir 'done'))) { [IO.File]::WriteAllText((Join-Path $dir 'cancel'), 'demo stopped') }
    }
} finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
