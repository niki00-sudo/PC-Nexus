# PC Nexus desktop report and display model (MIT).
Set-StrictMode -Version Latest
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'PCNexus.psm1') -Force -Scope Local

function New-NexusDesktopReport {
    [CmdletBinding()]
    param([switch]$Demo,[switch]$SkipCaches,[switch]$FrameOnly)
    if ($Demo -and $FrameOnly) { throw 'Demo and FrameOnly are mutually exclusive.' }
    $frame = $null
    $origin = 'none'
    $caches = @()
    if ($FrameOnly) {
        $hardware = [pscustomobject]@{os=$null;board=$null;cpu=@();gpu=@();memory=$null;memoryModules=@();volumes=@();warnings=@()}
    } elseif ($Demo) {
        $hardware = [pscustomobject]@{
            os=[pscustomobject]@{name='Windows 11 (synthetic demo)';build='demo'}
            board=[pscustomobject]@{manufacturer='Example';model='Demo board'}
            cpu=@([pscustomobject]@{model='Demo 8-core CPU';cores=8;logicalProcessors=16;loadPercent=28})
            gpu=@([pscustomobject]@{model='Demo GPU';driverVersion='demo';width=1920;height=1080;refreshHz=144})
            memory=[pscustomobject]@{visibleGiB=32;availableGiB=12;inUsePercent=62.5}
            memoryModules=@([pscustomobject]@{capacityGiB=16;ratedSpeedMTs=3200;configuredSpeedMTs=3000},[pscustomobject]@{capacityGiB=16;ratedSpeedMTs=3200;configuredSpeedMTs=3000})
            volumes=@([pscustomobject]@{drive='C:';totalGiB=500;freeGiB=40;freePercent=8},[pscustomobject]@{drive='D:';totalGiB=1000;freeGiB=635;freePercent=63.5})
            warnings=@()
        }
        if (-not $SkipCaches) {
            $caches=@([pscustomobject]@{name='DirectX shader cache';state='complete';gib=0.2;files=12;skipped=0},[pscustomobject]@{name='NVIDIA DX cache';state='partial';gib=12.4;files=2000;skipped=1})
        }
        $example=Join-Path (Split-Path $PSScriptRoot -Parent) 'examples\synthetic-frames.csv'
        $frame=Import-NexusFrameCsv -Path $example
        $origin='synthetic_demo'
    } else {
        $hardware=Get-NexusHardware
        if (-not $SkipCaches) { $caches=@(Get-NexusCacheInventory) }
    }
    [pscustomobject][ordered]@{
        schemaVersion=1; version='0.2.0'; collectedUtc=[datetime]::UtcNow.ToString('o')
        demo=[bool]$Demo; hardwareCollected=(-not $FrameOnly); cachesIncluded=(-not $FrameOnly -and -not $SkipCaches)
        hardware=$hardware; caches=$caches; frameAnalysis=$frame; frameOrigin=$origin
        findings=@(Get-NexusFindings -Hardware $hardware -Caches $caches -FrameAnalysis $frame)
    }
}

function Read-NexusDesktopFrame {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path,[string]$Application)
    Import-NexusFrameCsv -Path $Path -Application $Application
}

function Set-NexusDesktopFrame {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Report,[Parameter(Mandatory)]$Frame)
    $Report.frameAnalysis=$Frame
    $Report.frameOrigin='imported_csv'
    $Report.findings=@(Get-NexusFindings -Hardware $Report.hardware -Caches $Report.caches -FrameAnalysis $Frame)
    $Report
}

function Get-NexusDesktopStorageRows {
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Volumes=@())
    foreach ($disk in $Volumes) {
        $known = $null -ne $disk.freePercent
        $used = if ($known) { [math]::Min(100.0,[math]::Max(0.0,100.0-[double]$disk.freePercent)) } else { 0 }
        $detail = if ($null -ne $disk.freeGiB -and $null -ne $disk.totalGiB) {"$($disk.freeGiB) / $($disk.totalGiB) GiB free"} else {'Capacity unavailable'}
        [pscustomobject]@{Drive=$disk.drive;Detail=$detail;UsedPercent=$used;Known=$known}
    }
}

function Get-NexusDesktopCacheSummary {
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Caches=@(),[bool]$Included=$true)
    if (-not $Included) { return 'Cache scanning was not requested.' }
    $measured=@($Caches | Where-Object { $null -ne $_.gib -and $_.state -in @('partial','complete') })
    if ($measured.Count -eq 0) { return 'No cache sizes available.' }
    $sum=[math]::Round(($measured | Measure-Object -Property gib -Sum).Sum,2)
    $partial=@($Caches | Where-Object { $_.state -in @('partial','unavailable','skipped') }).Count -gt 0
    if ($partial) { return "At least $sum GiB measured across known locations" }
    "$sum GiB measured across known locations"
}

function Get-NexusDesktopFrameView {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Frame)
    $s=$Frame.statistics
    if ($s.frames -le 0) { throw 'No frame intervals available.' }
    [pscustomobject]@{
        Fps=('{0:N2}' -f $s.meanFps); P95=('{0:N2} ms' -f $s.p95FrameMs); P99=('{0:N2} ms' -f $s.p99FrameMs)
        Summary="$($s.frames) valid intervals | $($Frame.skippedRows) skipped | Mean $($s.meanFrameMs) ms | Max $($s.maxFrameMs) ms"
        Over33Percent=[math]::Round(100.0*$s.framesOver33_33ms/$s.frames,1); Over50Percent=[math]::Round(100.0*$s.framesOver50ms/$s.frames,1)
        Over33Count=$s.framesOver33_33ms; Over50Count=$s.framesOver50ms
    }
}

function Write-NexusDesktopReport {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Report,[Parameter(Mandatory)][string]$Path)
    if ([IO.Path]::GetExtension($Path) -ne '.json') { throw 'Choose a .json filename.' }
    $pathFull=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $content=($Report | ConvertTo-Json -Depth 8)
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes($content)
    $file=[IO.File]::Open($pathFull,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {$file.Write($bytes,0,$bytes.Length)} finally {$file.Dispose()}
}

Export-ModuleMember -Function New-NexusDesktopReport,Read-NexusDesktopFrame,Set-NexusDesktopFrame,Get-NexusDesktopStorageRows,Get-NexusDesktopCacheSummary,Get-NexusDesktopFrameView,Write-NexusDesktopReport
