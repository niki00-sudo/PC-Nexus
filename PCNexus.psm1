# Copyright (c) 2026 PC Nexus contributors. MIT license.
Set-StrictMode -Version Latest

function ConvertTo-NexusGiB {
    param([AllowNull()]$Bytes)
    if ($null -eq $Bytes) { return $null }
    [math]::Round(([double]$Bytes / 1GB), 2)
}

function Get-NexusFrameStats {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][double[]]$Milliseconds)
    $valid = @($Milliseconds | Where-Object { $_ -gt 0 -and -not [double]::IsNaN($_) -and -not [double]::IsInfinity($_) })
    if ($valid.Count -lt 2) { throw 'At least two valid positive frame intervals are required.' }
    $sorted = @($valid | Sort-Object)
    $n = $sorted.Count
    $sum = ($valid | Measure-Object -Sum).Sum
    $p95 = $sorted[[math]::Ceiling(0.95 * $n) - 1]
    $p99 = $sorted[[math]::Ceiling(0.99 * $n) - 1]
    $over33 = @($valid | Where-Object { $_ -gt (1000.0 / 30) }).Count
    $over50 = @($valid | Where-Object { $_ -gt 50 }).Count
    [pscustomobject][ordered]@{
        frames = $n
        meanFps = [math]::Round(1000.0 * $n / $sum, 2)
        meanFrameMs = [math]::Round($sum / $n, 2)
        p95FrameMs = [math]::Round($p95, 2)
        p99FrameMs = [math]::Round($p99, 2)
        maxFrameMs = [math]::Round($sorted[-1], 2)
        framesOver33_33ms = $over33
        framesOver50ms = $over50
    }
}

function Import-NexusFrameCsv {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [string]$Application)
    $file = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($file.PSIsContainer -or $file.Length -gt 25MB) { throw 'Choose a local CSV file no larger than 25 MiB.' }
    $rows = @(Import-Csv -LiteralPath $file.FullName -ErrorAction Stop)
    if ($rows.Count -eq 0) { throw 'The frame CSV is empty.' }
    $names = @($rows[0].PSObject.Properties.Name)
    $column = @('msBetweenPresents', 'FrameTime', 'FrameTimeMs', 'frame_ms') | Where-Object { $names -contains $_ } | Select-Object -First 1
    if (-not $column) { throw 'Expected a millisecond column: msBetweenPresents, FrameTime, FrameTimeMs or frame_ms.' }
    if ($names -contains 'Application') {
        $apps = @($rows | ForEach-Object { [string]$_.Application } | Sort-Object -Unique)
        if ($Application) {
            $rows = @($rows | Where-Object { $_.Application -eq $Application })
            if ($rows.Count -eq 0) { throw 'No frames match that application.' }
        } elseif ($apps.Count -gt 1) { throw 'Multiple applications detected. Specify -Application with the exact application name.' }
    } elseif ($Application) { throw 'This CSV has no Application column to filter.' }
    if ($names -contains 'ProcessID') {
        $ids = @($rows | ForEach-Object { [string]$_.ProcessID } | Sort-Object -Unique)
        if ($ids.Count -gt 1) { throw 'Multiple process IDs detected. Export one process at a time.' }
    }
    if ($names -contains 'SwapChainAddress') {
        $chains = @($rows | ForEach-Object { [string]$_.SwapChainAddress } | Sort-Object -Unique)
        if ($chains.Count -gt 1) { throw 'Multiple swap chains detected. Export one swap chain at a time.' }
    }
    $values = [System.Collections.Generic.List[double]]::new()
    foreach ($row in $rows) {
        $value = 0.0
        if ([double]::TryParse([string]$row.$column, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$value) -and $value -gt 0 -and -not [double]::IsNaN($value) -and -not [double]::IsInfinity($value)) {
            $values.Add($value)
        }
    }
    $stats = Get-NexusFrameStats -Milliseconds $values.ToArray()
    [pscustomobject]@{ sourceColumn = $column; skippedRows = $rows.Count - $values.Count; statistics = $stats; note = 'Intervals are submitted/presented frame timings, not necessarily displayed frames. Confirm units and capture one game/swap chain.' }
}

function Measure-NexusFolder {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [int]$MaxEntries = 25000, [int]$MaxSeconds = 4)
    $bytes = [long]0; $files = 0; $entries = 0; $errors = 0; $limited = $false
    try { $root = Get-Item -LiteralPath $Path -Force -ErrorAction Stop }
    catch [System.Management.Automation.ItemNotFoundException] { return [pscustomobject]@{ state='not_found'; gib=$null; fileCount=0; skipped=0 } }
    catch { return [pscustomobject]@{ state='unavailable'; gib=$null; fileCount=0; skipped=1 } }
    if (-not $root.PSIsContainer -or ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        return [pscustomobject]@{ state='skipped'; gib=$null; fileCount=0; skipped=1 }
    }
    $queue = [System.Collections.Generic.Stack[string]]::new(); $queue.Push($root.FullName)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($queue.Count -gt 0 -and -not $limited) {
        if ($clock.Elapsed.TotalSeconds -ge $MaxSeconds) { $limited=$true; break }
        $dir = $queue.Pop()
        try {
            foreach ($item in [IO.DirectoryInfo]::new($dir).EnumerateFileSystemInfos()) {
                if ($entries -ge $MaxEntries -or $clock.Elapsed.TotalSeconds -ge $MaxSeconds) { $limited=$true; break }
                $entries++
                try {
                    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { $errors++; continue }
                    if ($item -is [IO.DirectoryInfo]) { $queue.Push($item.FullName) }
                    elseif ($item -is [IO.FileInfo]) { $bytes += $item.Length; $files++ }
                } catch { $errors++ }
            }
        } catch { $errors++ }
    }
    $state = 'complete'
    if ($limited -or $errors -gt 0) { $state = 'partial' }
    [pscustomobject]@{ state=$state; gib=(ConvertTo-NexusGiB $bytes); fileCount=$files; skipped=$errors }
}

function Get-NexusCacheInventory {
    [CmdletBinding()]
    param([string]$LocalAppData = $env:LOCALAPPDATA)
    if (-not $LocalAppData) { return @() }
    $targets = [ordered]@{
        'DirectX shader cache'='D3DSCache'
        'NVIDIA DX cache'='NVIDIA\DXCache'
        'NVIDIA GL cache'='NVIDIA\GLCache'
        'NVIDIA DX cache (newer drivers)'='NVIDIA\PerDriverVersion\DXCache'
        'AMD DX cache'='AMD\DxCache'
        'AMD GL cache'='AMD\GLCache'
        'AMD Vulkan cache'='AMD\VkCache'
        'Intel shader cache'='Intel\ShaderCache'
    }
    foreach ($label in $targets.Keys) {
        $scan = Measure-NexusFolder -Path (Join-Path $LocalAppData $targets[$label])
        [pscustomobject]@{ name=$label; state=$scan.state; gib=$scan.gib; files=$scan.fileCount; skipped=$scan.skipped }
    }
}

function Get-NexusHardware {
    [CmdletBinding()]
    param()
    $warnings = [System.Collections.Generic.List[string]]::new()
    $cpu = @(); $gpu = @(); $disks = @(); $ram = @(); $memory = $null; $os = $null; $board = $null
    try {
        $cpu = @(Get-CimInstance Win32_Processor -ErrorAction Stop | ForEach-Object {
            [pscustomobject]@{ model=([string]$_.Name).Trim(); cores=$_.NumberOfCores; logicalProcessors=$_.NumberOfLogicalProcessors; loadPercent=$_.LoadPercentage }
        })
    } catch { $warnings.Add('CPU information unavailable.') }
    try {
        $gpu = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object {
            [pscustomobject]@{ model=$_.Name; driverVersion=$_.DriverVersion; width=$_.CurrentHorizontalResolution; height=$_.CurrentVerticalResolution; refreshHz=$_.CurrentRefreshRate }
        })
    } catch { $warnings.Add('GPU information unavailable.') }
    try {
        $x = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop | Select-Object -First 1
        $total = [double]$x.TotalVisibleMemorySize * 1KB
        $free = [double]$x.FreePhysicalMemory * 1KB
        $memory = [pscustomobject]@{ visibleGiB=(ConvertTo-NexusGiB $total); availableGiB=(ConvertTo-NexusGiB $free); inUsePercent=$(if ($total -gt 0) {[math]::Round(100 * ($total-$free)/$total, 1)} else {$null}) }
        $os = [pscustomobject]@{ name=$x.Caption; build=$x.BuildNumber }
    } catch { $warnings.Add('OS or memory snapshot unavailable.') }
    try {
        $ram = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop | ForEach-Object {
            [pscustomobject]@{ capacityGiB=(ConvertTo-NexusGiB $_.Capacity); ratedSpeedMTs=$_.Speed; configuredSpeedMTs=$_.ConfiguredClockSpeed }
        })
    } catch { $warnings.Add('Physical memory module details unavailable.') }
    try {
        $x = Get-CimInstance Win32_BaseBoard -ErrorAction Stop | Select-Object -First 1
        $board = [pscustomobject]@{ manufacturer=$x.Manufacturer; model=$x.Product }
    } catch { $warnings.Add('Motherboard model unavailable.') }
    try {
        $disks = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop | ForEach-Object {
            $size = $_.Size; $free = $_.FreeSpace
            [pscustomobject]@{ drive=$_.DeviceID; totalGiB=(ConvertTo-NexusGiB $size); freeGiB=(ConvertTo-NexusGiB $free); freePercent=$(if ($null -ne $free -and $size -gt 0) {[math]::Round(100*$free/$size,1)} else {$null}) }
        })
    } catch { $warnings.Add('Fixed-volume information unavailable.') }
    [pscustomobject]@{ os=$os; board=$board; cpu=$cpu; gpu=$gpu; memory=$memory; memoryModules=$ram; volumes=$disks; warnings=$warnings.ToArray() }
}

function Get-NexusFindings {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Hardware, [AllowEmptyCollection()][object[]]$Caches=@(), $FrameAnalysis=$null)
    $findings = [System.Collections.Generic.List[string]]::new()
    foreach ($disk in $Hardware.volumes) {
        if ($null -ne $disk.freePercent -and $disk.freePercent -lt 10) {
            $findings.Add("$($disk.drive) has less than 10% free. Review storage before installing games or large updates.")
        }
    }
    if ($null -ne $Hardware.memory -and $null -ne $Hardware.memory.inUsePercent -and $Hardware.memory.inUsePercent -ge 85) {
        $findings.Add('High physical memory use in this snapshot. Confirm while gaming before changing settings.')
    }
    $configured = @($Hardware.memoryModules | Where-Object { $_.configuredSpeedMTs -gt 0 } | ForEach-Object { $_.configuredSpeedMTs } | Sort-Object -Unique)
    if ($configured.Count -gt 1) { $findings.Add('RAM modules report different configured speeds. Verify in BIOS or a trusted hardware utility; reporting can be inconsistent.') }
    foreach ($cache in $Caches) {
        if ($cache.gib -ge 10 -and $cache.state -in @('complete','partial')) {
            $findings.Add("$($cache.name): at least $($cache.gib) GiB measured. Review cache storage; clearing it can temporarily worsen shader-compilation stutter.")
        }
    }
    if ($null -ne $FrameAnalysis -and $FrameAnalysis.statistics.framesOver50ms -gt 0) {
        $findings.Add("$($FrameAnalysis.statistics.framesOver50ms) interval(s) exceeded 50 ms. Investigate repeatable stalls with a longer capture; the metric alone does not identify a cause.")
    }
    if ($findings.Count -eq 0) { $findings.Add('No rule triggered. This does not establish that the PC is free from performance problems.') }
    $findings.ToArray()
}

Export-ModuleMember -Function Get-NexusFrameStats, Import-NexusFrameCsv, Measure-NexusFolder, Get-NexusCacheInventory, Get-NexusHardware, Get-NexusFindings
