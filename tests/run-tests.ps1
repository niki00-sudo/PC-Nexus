#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path $PSScriptRoot -Parent
Import-Module (Join-Path $root 'PCNexus.psm1') -Force
$count=0
function Assert-Equal($Actual,$Expected,[string]$Label) {
    if ($Actual -ne $Expected) { throw "$Label expected '$Expected' but got '$Actual'." }
    $script:count++
}
function Assert-Throws([scriptblock]$Action,[string]$Label) {
    $threw=$false
    try { & $Action | Out-Null } catch { $threw=$true }
    Assert-Equal $threw $true $Label
}
$stats=Get-NexusFrameStats -Milliseconds @(10,10,10,10,60)
Assert-Equal $stats.frames 5 'Count'
Assert-Equal $stats.meanFps 50 'Average FPS'
Assert-Equal $stats.p95FrameMs 60 'P95'
Assert-Equal $stats.p99FrameMs 60 'P99'
Assert-Equal $stats.framesOver33_33ms 1 'Slow frames'
Assert-Equal $stats.framesOver50ms 1 'Long stalls'
Assert-Throws { Get-NexusFrameStats -Milliseconds @(0,-1,[double]::NaN) } 'Invalid frames'
$temp=Join-Path ([IO.Path]::GetTempPath()) ('pc-nexus-test-'+[guid]::NewGuid().ToString())
New-Item -Path $temp -ItemType Directory | Out-Null
try {
    $csv=Join-Path $temp 'test.csv'
    @('Application,msBetweenPresents','game.exe,10','game.exe,20','game.exe,invalid','other.exe,30','other.exe,40') | Set-Content -LiteralPath $csv
    Assert-Throws { Import-NexusFrameCsv -Path $csv } 'Reject mixed applications'
    $a=Import-NexusFrameCsv -Path $csv -Application 'game.exe'
    Assert-Equal $a.statistics.frames 2 'Filtered count'
    Assert-Equal $a.skippedRows 1 'Skipped invalid rows'
    Assert-Equal $a.statistics.meanFps 66.67 'Filtered FPS'
    Assert-Throws { Import-NexusFrameCsv -Path $csv -Application 'absent.exe' } 'Missing application'
    $multi=Join-Path $temp 'multi.csv'
    @('Application,ProcessID,FrameTime','game.exe,1,10','game.exe,2,20') | Set-Content -LiteralPath $multi
    Assert-Throws { Import-NexusFrameCsv -Path $multi } 'Reject mixed processes'
    $cache=Join-Path $temp 'cache'
    New-Item -ItemType Directory -Path $cache | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $cache 'a.bin'),[byte[]]@(1,2,3))
    [IO.File]::WriteAllBytes((Join-Path $cache 'b.bin'),[byte[]]@(4,5))
    $scan=Measure-NexusFolder -Path $cache
    Assert-Equal $scan.state 'complete' 'Complete scan'
    Assert-Equal $scan.fileCount 2 'File count'
    Assert-Equal (Measure-NexusFolder -Path $cache -MaxEntries 1).state 'partial' 'Bounded scan'
    Assert-Equal (Measure-NexusFolder -Path (Join-Path $cache 'missing')).state 'not_found' 'Missing cache'
    $report=Join-Path $temp 'demo.json'
    & (Join-Path $root 'pc-nexus.ps1') -Demo -FrameCsv (Join-Path $root 'examples\synthetic-frames.csv') -ReportPath $report
    $r=Get-Content -LiteralPath $report -Raw | ConvertFrom-Json
    Assert-Equal $r.demo $true 'Demo flag'
    Assert-Equal $r.version '0.2.0' 'Report version'
    Assert-Equal ($r.findings.Count -ge 2) $true 'Findings'
    Assert-Throws { & (Join-Path $root 'pc-nexus.ps1') -Demo -ReportPath $report } 'No overwrite'
} finally {
    # Only delete known test files; no recursive removal.
    foreach ($name in @('test.csv','multi.csv','demo.json','cache\a.bin','cache\b.bin')) {
        $path=Join-Path $temp $name
        if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force }
    }
    $path=Join-Path $temp 'cache'
    if (Test-Path -LiteralPath $path -PathType Container) { Remove-Item -LiteralPath $path }
    Remove-Item -LiteralPath $temp
}
Write-Host "PASS: $count assertions." -ForegroundColor Green
