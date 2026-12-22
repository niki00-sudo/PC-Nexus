#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path $PSScriptRoot -Parent
Import-Module (Join-Path $root 'gui\PCNexus.GuiCore.psm1') -Force
$count=0
function Assert-Equal($Actual,$Expected,[string]$Label) {
    if ($Actual -ne $Expected) {throw "$Label expected '$Expected' but got '$Actual'."}
    $script:count++
}
function Assert-Throws([scriptblock]$Action,[string]$Label) {
    $threw=$false; try { & $Action | Out-Null } catch {$threw=$true}
    Assert-Equal $threw $true $Label
}
$demo=New-NexusDesktopReport -Demo
Assert-Equal $demo.version '0.2.0' 'Version'
Assert-Equal $demo.demo $true 'Demo flag'
Assert-Equal $demo.hardwareCollected $true 'Hardware included'
Assert-Equal $demo.caches.Count 2 'Demo caches'
Assert-Equal $demo.frameOrigin 'synthetic_demo' 'Frame origin'
Assert-Equal $demo.frameAnalysis.statistics.frames 10 'Demo frame count'
Assert-Equal (New-NexusDesktopReport -Demo -SkipCaches).caches.Count 0 'Skip cache flag'
$rows=@(Get-NexusDesktopStorageRows -Volumes $demo.hardware.volumes)
Assert-Equal $rows[0].UsedPercent 92 'Used percent'
Assert-Equal $rows[1].UsedPercent 36.5 'Second volume used'
Assert-Equal (Get-NexusDesktopCacheSummary -Caches $demo.caches) 'At least 12.6 GiB measured across known locations' 'Partial summary'
Assert-Equal (Get-NexusDesktopCacheSummary -Caches @() -Included $false) 'Cache scanning was not requested.' 'Skipped cache summary'
$view=Get-NexusDesktopFrameView -Frame $demo.frameAnalysis
Assert-Equal $view.Over33Percent 20 'Slow frame percentage'
Assert-Equal $view.Over50Percent 10 'Long interval percentage'
$empty=New-NexusDesktopReport -FrameOnly
Assert-Equal $empty.hardwareCollected $false 'No hardware scan'
Assert-Equal $empty.demo $false 'Frame-only is not synthetic hardware'
$frame=Read-NexusDesktopFrame -Path (Join-Path $root 'examples\synthetic-frames.csv')
$empty=Set-NexusDesktopFrame -Report $empty -Frame $frame
Assert-Equal $empty.frameOrigin 'imported_csv' 'Imported frame origin'
Assert-Equal $empty.frameAnalysis.statistics.frames 10 'Imported frame count'
Assert-Equal ($empty.findings.Count -ge 1) $true 'Findings generated'
$path=Join-Path ([IO.Path]::GetTempPath()) ('pc-nexus-gui-'+[guid]::NewGuid().ToString()+'.json')
try {
    Write-NexusDesktopReport -Report $demo -Path $path
    $saved=Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    Assert-Equal $saved.demo $true 'Export demo flag'
    Assert-Equal $saved.frameOrigin 'synthetic_demo' 'Export origin'
    Assert-Throws {Write-NexusDesktopReport -Report $demo -Path $path} 'No overwrite'
} finally {
    if (Test-Path -LiteralPath $path -PathType Leaf) {Remove-Item -LiteralPath $path -Force}
}
Write-Host "PASS: $count GUI model assertions." -ForegroundColor Green
