# Install the Vibe Loop skill for Claude Code and Codex, pointing at this kit folder wherever it was cloned.
# Usage: install.ps1 [-Shortcut] [-UserHome <folder>]
#   -Shortcut also puts a "Vibe Loop demo" shortcut on the Desktop.
#   -UserHome installs under another folder (used by the tests) instead of your user folder.
[CmdletBinding()]
param([switch]$Shortcut, [string]$UserHome = $HOME)
$ErrorActionPreference = 'Stop'
$kit = Split-Path -Parent $MyInvocation.MyCommand.Path
$utf8 = New-Object Text.UTF8Encoding($false)
$skill = [IO.File]::ReadAllText((Join-Path $kit 'commands\vibe-loop\SKILL.md'), $utf8).Replace('{{KIT}}', $kit.Replace('\', '/'))
if ([Environment]::OSVersion.Platform -ne 'Win32NT') {
    # macOS: PowerShell 7 runs the kit, and there is no viewer or graph picture.
    $skill = $skill.Replace('powershell -NoProfile -ExecutionPolicy Bypass -File', 'pwsh -NoProfile -File').Replace('-Display <choice>', '-Display none')
    $skill = [regex]::Replace($skill, '(?m)^Display: [^\r\n]*','Display: on this computer it is always none; do not ask. Pass `-Display none` to Begin.')
}
foreach ($hostDir in '.claude', '.agents') {
    $dir = Join-Path $UserHome "$hostDir\skills\vibe-loop"
    [void][IO.Directory]::CreateDirectory($dir)
    $file = Join-Path $dir 'SKILL.md'
    if ([IO.File]::Exists($file) -and [IO.File]::ReadAllText($file, $utf8) -ceq $skill) { Write-Host "Up to date: $file"; continue }
    [IO.File]::WriteAllText($file, $skill, $utf8)
    Write-Host "Installed: $file"
}
if ($Shortcut -and [Environment]::OSVersion.Platform -eq 'Win32NT') {
    $desktop = if ($UserHome -eq $HOME) { [Environment]::GetFolderPath('Desktop') } else { Join-Path $UserHome 'Desktop' }
    [void][IO.Directory]::CreateDirectory($desktop)
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut((Join-Path $desktop 'Vibe Loop demo.lnk'))
    $link.TargetPath = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
    $link.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $kit 'demo.ps1') + '"'
    $link.WorkingDirectory = $kit
    $link.IconLocation = (Join-Path $kit 'viewer\icon.ico') + ',0'
    $link.Description = 'Replays a recorded Vibe Loop run in its own window. No AI runs.'
    $link.WindowStyle = 7
    $link.Save()
    Write-Host "Made the Vibe Loop demo shortcut in $desktop"
}
Write-Host 'Start a new Claude Code or Codex session to pick up the skill.'
