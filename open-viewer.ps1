# Open the local viewer once: as a chromeless app window (Edge, else Chrome), else a browser tab, else print the link.
# Mode comes from -Mode, else $env:VIBE_LOOP_VIEWER (app, browser or none), else app.
# Tests pass -Edge/-Chrome candidate paths and set $env:VIBE_LOOP_OPEN_LOG to record the choice instead of starting anything.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Url,
    [string]$Mode = $env:VIBE_LOOP_VIEWER,
    [string[]]$Edge,
    [string[]]$Chrome
)
$ErrorActionPreference = 'Stop'
# Only ever the local viewer address, so nothing else can ride along on the browser command line.
if ($Url -notmatch '^http://127\.0\.0\.1:[0-9]{1,5}/[a-f0-9]{48}/$') { throw 'Refusing to open a non-viewer address.' }
if (!$Mode) { $Mode = 'app' }
if ($Mode -notin 'app','browser','none') { Write-Warning "VIBE_LOOP_VIEWER must be app, browser or none; using app."; $Mode = 'app' }

function AppPath($exe) {
    foreach ($hive in 'HKCU:','HKLM:') {
        try { $value = (Get-ItemProperty -LiteralPath "$hive\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$exe" -ErrorAction Stop).'(default)'; if ($value) { $value.Trim('"') } } catch { }
    }
}
if (!$PSBoundParameters.ContainsKey('Edge')) {
    $Edge = @(AppPath 'msedge.exe') + @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe")
}
if (!$PSBoundParameters.ContainsKey('Chrome')) {
    $Chrome = @(AppPath 'chrome.exe') + @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")
}

function Start-Viewer($how, $exe, $arguments) {
    if ($env:VIBE_LOOP_OPEN_LOG) {
        [IO.File]::AppendAllText($env:VIBE_LOOP_OPEN_LOG, "$how|$exe|$($arguments -join ' ')" + [Environment]::NewLine)
        return
    }
    if ($how -eq 'link') { Write-Host "Viewer: $Url"; return }
    if ($exe) { Start-Process -FilePath $exe -ArgumentList $arguments } else { Start-Process -FilePath $Url }
}

if ($Mode -eq 'none') { Start-Viewer 'link' '' @(); return }
if ($Mode -eq 'app') {
    $exe = @($Edge) + @($Chrome) | Where-Object { $_ -and [IO.File]::Exists($_) } | Select-Object -First 1
    if ($exe) {
        # Its own profile gives the window its own taskbar entry and no first-run prompts.
        $windowProfile = Join-Path $env:LOCALAPPDATA 'vibe-loop\window-profile'
        try { Start-Viewer 'app' $exe @("--app=$Url", "--user-data-dir=`"$windowProfile`"", '--no-first-run', '--no-default-browser-check', '--disable-extensions', '--window-size=1440,940'); return }
        catch { Write-Warning "Could not open an app window: $($_.Exception.Message)" }
    }
}
try { Start-Viewer 'browser' '' @($Url) }
catch { Write-Warning "Open the local viewer at $Url to follow the run." }
