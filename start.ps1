[CmdletBinding(DefaultParameterSetName='Preview')]
param(
    [Parameter(Mandatory)][string]$Project,
    [Parameter(Mandatory)][string]$Task,
    [ValidateSet('codex','claude')][string]$Engine = 'codex',
    [Parameter(Mandatory)][string]$LiveDirectory,
    [Parameter(Mandatory, ParameterSetName='Preview')][switch]$PreviewOnly,
    [Parameter(Mandatory, ParameterSetName='Approved')][string]$ApprovedPlan,
    [switch]$NoBrowser
)
$ErrorActionPreference = 'Stop'
$projectPath = (Get-Item -LiteralPath $Project).FullName
$live = Get-Item -LiteralPath $LiveDirectory
if (!$live.PSIsContainer -or $live.Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'LiveDirectory must be an existing local directory.'
}
$sessionDir = $live.FullName
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
$projectPrefix = $projectPath.TrimEnd('\') + '\'
if (!$sessionDir.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -or
    $sessionDir.StartsWith($projectPrefix,[StringComparison]::OrdinalIgnoreCase) -or
    $sessionDir -eq $projectPath) {
    throw 'The live session directory must be inside TEMP and outside the target project.'
}
$ready = Join-Path $sessionDir 'ready'
$events = Join-Path $sessionDir 'events.jsonl'
$done = Join-Path $sessionDir 'done'

function Get-ViewerUrl {
    if (![IO.File]::Exists($ready)) { return }
    # The server may still hold the file open while writing it; try again on the next poll.
    try { $candidate = [IO.File]::ReadAllText($ready) } catch [IO.IOException],[UnauthorizedAccessException] { return }
    if ($candidate -notmatch '^http://127\.0\.0\.1:[0-9]{1,5}/[a-f0-9]{48}/$') { return }
    try {
        $request = [Net.HttpWebRequest]::Create($candidate + 'events')
        $request.Timeout = 1500
        $request.AllowAutoRedirect = $false
        $request.Proxy = $null
        $request.Headers.Add('X-Vibe-Loop-Probe', '1')   # a liveness check, not a visit
        $response = $request.GetResponse()
        # Only the viewer's own answer counts; another service now on that port does not.
        $isViewer = $response.Headers['X-Vibe-Loop'] -eq 'viewer'
        $response.Dispose()
        if ($isViewer) { return $candidate }
        return
    } catch [Net.WebException] {
        # A 503 is the viewer refusing an unreadable log. Our server is alive, so do not start another.
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 503 -and $_.Exception.Response.Headers['X-Vibe-Loop'] -eq 'viewer') { $_.Exception.Response.Close(); return $candidate }
        return
    } catch { return }
}

if ($PSCmdlet.ParameterSetName -eq 'Approved' -and ![IO.File]::Exists($ApprovedPlan)) {
    throw 'The approved plan file is missing.'
}
$url = Get-ViewerUrl
if (!$url) {
    $serverPath = Join-Path $PSScriptRoot 'viewer/server.cjs'
    $node = (Get-Command node.exe -CommandType Application | Select-Object -First 1).Source
    $viewerProcess = Start-Process -FilePath $node -ArgumentList ('"{0}" "{1}"' -f $serverPath,$sessionDir) -PassThru -WindowStyle Hidden
    $watch = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($viewerProcess.HasExited) { throw "The local viewer exited during startup ($($viewerProcess.ExitCode))." }
        if ($watch.Elapsed.TotalSeconds -ge 15) { throw 'The local viewer did not report its address in time.' }
        Start-Sleep -Milliseconds 60
        $url = Get-ViewerUrl
    } until ($url)
}
# Open the window at most once per session, whether or not this call started the server. A restarted viewer keeps
# its address, so a window that is still open reconnects by itself. Creating the marker is the claim: of two calls
# at once, only the one that creates it opens a window.
if (!$NoBrowser) {
    $claimed = $false
    try { $marker = [IO.File]::Open((Join-Path $sessionDir 'opened'),'CreateNew','Write','None'); $marker.Dispose(); $claimed = $true }
    catch [IO.IOException] { }
    if ($claimed) {
        $viewerMode = if ($env:VIBE_LOOP_VIEWER) { $env:VIBE_LOOP_VIEWER } else { 'app' }
        & (Join-Path $PSScriptRoot 'open-viewer.ps1') -Url $url -WarningVariable openWarnings
        $linkOnly = $viewerMode -eq 'none' -or @($openWarnings | Where-Object { "$_" -match 'Open the local viewer at' }).Count
        [IO.File]::WriteAllText((Join-Path $sessionDir $(if ($linkOnly) { 'link-printed' } else { 'window-opened' })),[DateTime]::UtcNow.ToString('o'))
    } else { Write-Host "Viewer: $url" }
}
if ($PSCmdlet.ParameterSetName -eq 'Preview') {
    Write-Output $url
    return
}
Write-Host "Live viewer: $url"
$exitCode = 1
$running = Join-Path $sessionDir 'running'
try {
    # A later revision runs in the same session folder: the previous run's done marker must not mark this one ended.
    [IO.File]::Delete($done)
    [IO.File]::WriteAllText($running, [string]$PID)
    & (Join-Path $PSScriptRoot 'codex/run.ps1') -Project $projectPath -Task $Task -Engine $Engine -ApprovedPlan $ApprovedPlan -LiveEvents $events
    $exitCode = $LASTEXITCODE
} finally {
    [IO.File]::WriteAllText($done, [string]$exitCode)
}
exit $exitCode
