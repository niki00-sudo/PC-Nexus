#Requires -Version 5.1
[CmdletBinding()]
param(
    [switch]$SkipCaches,
    [string]$FrameCsv,
    [string]$Application,
    [string]$ReportPath,
    [switch]$Demo
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'PCNexus.psm1') -Force
if ($env:OS -ne 'Windows_NT' -and -not $Demo) { throw 'PC Nexus hardware diagnostics require Windows. Use -Demo elsewhere.' }
if ($Application -and -not $FrameCsv) { throw '-Application requires -FrameCsv.' }
if ($Demo) {
    $hardware = [pscustomobject]@{
        os=[pscustomobject]@{name='Windows (synthetic example)';build='demo'}
        board=[pscustomobject]@{manufacturer='Example';model='Demo'}
        cpu=@([pscustomobject]@{model='Demo 8-core CPU';cores=8;logicalProcessors=16;loadPercent=32})
        gpu=@([pscustomobject]@{model='Demo GPU';driverVersion='demo';width=1920;height=1080;refreshHz=144})
        memory=[pscustomobject]@{visibleGiB=32;availableGiB=12;inUsePercent=62.5}
        memoryModules=@([pscustomobject]@{capacityGiB=16;ratedSpeedMTs=3200;configuredSpeedMTs=3000},[pscustomobject]@{capacityGiB=16;ratedSpeedMTs=3200;configuredSpeedMTs=3000})
        volumes=@([pscustomobject]@{drive='C:';totalGiB=500;freeGiB=40;freePercent=8})
        warnings=@()
    }
    $caches = @([pscustomobject]@{name='DirectX shader cache';state='complete';gib=0.2;files=12;skipped=0},[pscustomobject]@{name='NVIDIA DX cache';state='partial';gib=12.4;files=2000;skipped=1})
    if ($SkipCaches) { $caches=@() }
} else {
    Write-Host 'Reading Windows hardware inventory...'
    $hardware = Get-NexusHardware
    $caches = @()
    if (-not $SkipCaches) {
        Write-Host 'Measuring known shader-cache locations (bounded, read-only)...'
        $caches = @(Get-NexusCacheInventory)
    }
}
$frame = $null
if ($FrameCsv) { $frame = Import-NexusFrameCsv -Path $FrameCsv -Application $Application }
$findings = @(Get-NexusFindings -Hardware $hardware -Caches $caches -FrameAnalysis $frame)
$report = [pscustomobject][ordered]@{
    schemaVersion=1; version='0.1.0'; collectedUtc=[datetime]::UtcNow.ToString('o'); demo=[bool]$Demo
    hardware=$hardware; caches=$caches; frameAnalysis=$frame; findings=$findings
}
Write-Host ''
Write-Host 'PC NEXUS v0.1.0  |  Read-only gaming diagnostics' -ForegroundColor Cyan
if ($Demo) { Write-Host 'DEMO - synthetic hardware data, not a real PC.' -ForegroundColor Yellow }
if ($hardware.os) { Write-Host "$($hardware.os.name) | build $($hardware.os.build)" }
if ($hardware.board) { Write-Host "Motherboard: $($hardware.board.manufacturer) $($hardware.board.model)" }
$hardware.cpu | Format-Table model,cores,logicalProcessors,loadPercent -AutoSize | Out-Host
$hardware.gpu | Format-Table model,driverVersion,width,height,refreshHz -AutoSize | Out-Host
if ($hardware.memory) { $hardware.memory | Format-List | Out-Host }
$hardware.memoryModules | Format-Table capacityGiB,ratedSpeedMTs,configuredSpeedMTs -AutoSize | Out-Host
$hardware.volumes | Format-Table drive,totalGiB,freeGiB,freePercent -AutoSize | Out-Host
if ($caches.Count -gt 0) {
    Write-Host 'Shader-cache inventory (partial = measured lower bound)' -ForegroundColor Cyan
    $caches | Format-Table name,state,gib,files,skipped -AutoSize | Out-Host
}
if ($frame) {
    Write-Host 'Frame timing analysis' -ForegroundColor Cyan
    $frame.statistics | Format-List | Out-Host
    Write-Host "Skipped input rows: $($frame.skippedRows)"
    Write-Host $frame.note
}
Write-Host 'Findings' -ForegroundColor Cyan
foreach ($finding in $findings) { Write-Host " - $finding" }
foreach ($warning in $hardware.warnings) { Write-Warning $warning }
if ($ReportPath) {
    if ([IO.Path]::GetExtension($ReportPath) -ne '.json') { throw 'ReportPath must end in .json.' }
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath)
    # CreateNew prevents accidental replacement, even if the path changes between checks.
    $file = [IO.File]::Open($full,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $json = $report | ConvertTo-Json -Depth 8
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
        $file.Write($bytes,0,$bytes.Length)
    } finally { $file.Dispose() }
    Write-Host "Saved JSON report to $full. Review it before sharing." -ForegroundColor Green
}
