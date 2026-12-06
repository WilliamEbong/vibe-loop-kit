# Contract A20: one local Windows notification when a run needs the owner or has ended. No dependency.
# VIBE_LOOP_NOTIFY=off does nothing. VIBE_LOOP_NOTIFY_LOG=<file> appends "utc<TAB>title<TAB>text" instead (tests).
# Never fails the caller: a notification that cannot be shown is skipped.
param([Parameter(Mandatory)][string]$Title, [Parameter(Mandatory)][string]$Text)
$ErrorActionPreference = 'Stop'
if ($env:VIBE_LOOP_NOTIFY -eq 'off') { return }
# One line each, bounded, so a notification never carries a whole log.
$clean = { param($s, $n) $s = ($s -replace '[\r\n\t]+', ' ').Trim(); if ($s.Length -gt $n) { $s.Substring(0, $n - 1) + [char]0x2026 } else { $s } }
$Title = & $clean $Title 64
$Text = & $clean $Text 200
if ($env:VIBE_LOOP_NOTIFY_LOG) {
    [IO.File]::AppendAllText($env:VIBE_LOOP_NOTIFY_LOG, "$([DateTime]::UtcNow.ToString('o'))`t$Title`t$Text`n", (New-Object Text.UTF8Encoding($false)))
    return
}
# Toasts are Windows only; elsewhere a notification is skipped.
if ([Environment]::OSVersion.Platform -ne 'Win32NT') { return }
try {
    # Toast through WinRT, shown under Windows PowerShell's own app ID (always registered).
    [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
    $esc = { param($s) [Security.SecurityElement]::Escape($s) }
    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml("<toast><visual><binding template=`"ToastGeneric`"><text>$(& $esc $Title)</text><text>$(& $esc $Text)</text></binding></visual></toast>")
    $app = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($app).Show((New-Object Windows.UI.Notifications.ToastNotification $xml))
} catch {
    try {
        # Fallback: a tray balloon, shown for a few seconds and then removed.
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        $icon = New-Object Windows.Forms.NotifyIcon
        $icon.Icon = [Drawing.SystemIcons]::Information
        $icon.Visible = $true
        $icon.ShowBalloonTip(8000, $Title, $Text, [Windows.Forms.ToolTipIcon]::Info)
        Start-Sleep -Seconds 8
        $icon.Dispose()
    } catch { }
}
