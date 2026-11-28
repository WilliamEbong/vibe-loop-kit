$ErrorActionPreference='Stop'
$kit=Split-Path $PSScriptRoot
$tmp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$project=Join-Path $tmp ('vibe-preset-proof-'+[guid]::NewGuid().ToString('N'))
$live=$null
try {
    [void][IO.Directory]::CreateDirectory("$project/.vibe-loop")
    [IO.File]::WriteAllText("$project/.vibe-loop/checks.json",'{"version":1,"sourcePaths":["src"],"testPaths":["tests"],"checks":[{"id":"fixture","exe":"node","args":["--test"],"expect":"exit 0"}],"maxRounds":2,"minutesPerCall":1,"minutesTotal":5,"maxSpecialistCalls":0}')
    $copy=Join-Path $project 'draft.json'
    & node "$PSScriptRoot/catalog.cjs" draft health-indicator-crosswalk 'Compare two synthetic published indicator definitions' --out $copy
    if ($LASTEXITCODE) { throw 'Draft generation failed.' }
    $p=[IO.File]::ReadAllText($copy) | ConvertFrom-Json
    $p.criteria += ' Confirmed check fixture exercises synthetic numerator and denominator definitions under tests. Builder owns src.'
    [IO.File]::WriteAllText($copy,($p | ConvertTo-Json -Depth 6))
    $first=& "$kit/loop.ps1" -Action Propose -Project $project -Engine codex -ProposalFile $copy -NoBrowser
    if (($first -join ' ') -notmatch 'Session ([a-f0-9]{32})') {throw 'Session missing'}
    $id=$Matches[1]; $live=Join-Path $tmp "vibe-graph-$id"
    $url=@($first | Where-Object { $_ -match '^http://127\.0\.0\.1:' })[-1]
    if (!$url) {throw 'No viewer URL'}
    $p.workOrder='build-first'; $p.reason += ' Customized: the supplied comparison artifact is checked after building.'
    [IO.File]::WriteAllText($copy,($p|ConvertTo-Json -Depth 6))
    $second=& "$kit/loop.ps1" -Action Propose -Project $project -Engine codex -Session $id -Revision 1 -ProposalFile $copy -NoBrowser
    if ($second -notcontains $url) {throw 'Viewer URL changed across revisions'}
    $events=Invoke-RestMethod -Uri ($url+'events')
    $revisions=@($events|Where-Object kind -eq proposal)
    if ($revisions.Count -ne 2 -or $revisions[1].revision -ne 2 -or $revisions[1].workOrder -ne 'build-first' -or $revisions[1].reason -notmatch 'health-indicator-crosswalk') { throw 'Wrong plan at live endpoint.' }
    if (@($events|Where-Object kind -in 'approved','working','start').Count) {throw 'Unexpected execution during preview.'}
    Write-Output 'PASS: named default and edited revision shared one real viewer session and launched zero workers.'
} finally {
    foreach($d in @($project,$live)) {
        if ($d -and [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($d)) -eq $tmp -and [IO.Path]::GetFileName($d) -match '^vibe-(preset-proof|graph)-[a-f0-9]{32}$' -and (Test-Path -LiteralPath $d)) { Remove-Item -LiteralPath $d -Recurse -Force }
    }
}
