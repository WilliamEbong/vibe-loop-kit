# Stop Vibe Loop viewer servers that no page is using, and remove old session folders.
# Usage: cleanup.ps1 [-All] [-Days 7] [-Folder <path>] [-WhatIf]
#   -Folder limits it to viewers serving folders under that path (the tests use it).
#   Finds every node process running a Vibe Loop kit's viewer/server.cjs, whatever folder it serves.
#   Keeps a viewer while a run is in progress or a page asked it for events in the last 2 minutes; stops the rest.
#   -All also stops viewers a page is still showing (never a run in progress).
#   Folders: %TEMP%\vibe-graph-* with no viewer, untouched for -Days days.
[CmdletBinding(SupportsShouldProcess)]
param([switch]$All, [int]$Days = 7, [string]$Folder)
$ErrorActionPreference = 'Stop'
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$now = Get-Date
function RunActive($dir) {
    $running = Join-Path $dir 'running'
    if (![IO.File]::Exists($running) -or [IO.File]::Exists((Join-Path $dir 'done'))) { return $false }
    $owner = 0; [void][int]::TryParse([IO.File]::ReadAllText($running).Trim(), [ref]$owner)
    $owner -gt 0 -and [bool](Get-Process -Id $owner -ErrorAction SilentlyContinue)
}
# A viewer is "server.cjs" beside a loop.ps1 two folders up: that is a Vibe Loop kit, wherever it lives.
$servers = @(Get-CimInstance Win32_Process -Filter "Name='node.exe'" | ForEach-Object {
    $m = [regex]::Match([string]$_.CommandLine, '"?([^"]*[\\/]viewer[\\/]server\.cjs)"?\s+"?([^"]+?)"?\s*$')
    $script = if ($m.Success) { $m.Groups[1].Value.Trim() } else { $null }
    if ($script -and [IO.File]::Exists((Join-Path (Split-Path (Split-Path $script)) 'loop.ps1'))) {
        $served = $m.Groups[2].Value.Trim()
        if (!$Folder -or $served.StartsWith([IO.Path]::GetFullPath($Folder), [StringComparison]::OrdinalIgnoreCase)) { [pscustomobject]@{ Pid = $_.ProcessId; Dir = $served } }
    }
})
$kept = @()
foreach ($s in $servers) {
    $visited = Join-Path $s.Dir 'visited'
    $recent = [IO.File]::Exists($visited) -and ($now - (Get-Item -LiteralPath $visited).LastWriteTime).TotalMinutes -lt 2
    $why = if ([IO.Directory]::Exists($s.Dir) -and (RunActive $s.Dir)) { $null }
           elseif ($recent -and !$All) { $null }
           elseif (![IO.Directory]::Exists($s.Dir)) { 'its folder is gone' }
           elseif ($recent) { 'stopping viewers that are still shown (-All)' }
           else { 'no page is using it' }
    $name = Split-Path $s.Dir -Leaf
    if ($why) {
        if ($PSCmdlet.ShouldProcess("viewer $($s.Pid) for $name", 'Stop')) {
            Stop-Process -Id $s.Pid -Force -ErrorAction SilentlyContinue
            Write-Output "Stopped viewer $($s.Pid) ($name): $why."
        }
    } else { $kept += $s.Dir; Write-Output "Kept viewer $($s.Pid) ($name): in use." }
}
$removed = 0
foreach ($d in @(Get-ChildItem -LiteralPath $temp -Directory -Filter 'vibe-graph-*' -ErrorAction SilentlyContinue)) {
    if ($d.Name -notmatch '^vibe-graph-[a-f0-9]{32}$' -or $kept -contains $d.FullName) { continue }
    if (@($servers | Where-Object { $_.Dir -eq $d.FullName }).Count -and !$WhatIfPreference) {
        if (@($servers | Where-Object { $_.Dir -eq $d.FullName -and (Get-Process -Id $_.Pid -ErrorAction SilentlyContinue) }).Count) { continue }
    }
    if (($now - $d.LastWriteTime).TotalDays -lt $Days) { continue }
    if ($PSCmdlet.ShouldProcess($d.FullName, 'Remove session folder')) { Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction SilentlyContinue; $removed++ }
}
Write-Output "Viewers found: $($servers.Count). Session folders removed (older than $Days days): $removed."
