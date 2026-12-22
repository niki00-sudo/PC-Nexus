#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Demo,[switch]$ValidateUi,[switch]$SmokeTest,[string]$PreviewPath,[ValidateRange(0,3)][int]$PreviewTabIndex=0)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if ($env:OS -ne 'Windows_NT') { throw 'The PC Nexus GUI requires Windows.' }
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA) {
    throw 'Open Start-PC-Nexus.cmd or run PowerShell with -STA.'
}
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$core=Join-Path $PSScriptRoot 'gui\PCNexus.GuiCore.psm1'
Import-Module $core -Force
$xamlPath=Join-Path $PSScriptRoot 'gui\PCNexus.xaml'
$stream=[IO.File]::OpenRead($xamlPath)
try { $window=[Windows.Markup.XamlReader]::Load($stream) } finally { $stream.Dispose() }

$names=@('ModeText','ScanButton','DemoButton','CacheCheck','CancelButton','ExportButton','BusyBar','MainTabs','CpuValue','CpuDetail','GpuValue','GpuDetail','RamValue','RamDetail','RamBar','OsValue','OsDetail','StorageEmpty','StorageItems','FindingsEmpty','FindingsList','SystemDetail','CpuGrid','GpuGrid','RamGrid','CacheSummary','CacheGrid','FramePathBox','BrowseButton','AppBox','AnalyzeButton','FpsValue','P95Value','P99Value','FrameSummary','Over33Bar','Over33Value','Over50Bar','Over50Value','StatusText')
$ui=@{}
foreach ($name in $names) {
    $ui[$name]=$window.FindName($name)
    if ($null -eq $ui[$name]) { throw "Missing GUI control: $name" }
}
if ($ValidateUi) { Write-Output "PASS: XAML loaded and $($names.Count) named controls resolved."; $window.Close(); return }

$state=@{report=$null; framePath=$null; busy=$false; pipeline=$null; runspace=$null; async=$null; cancelAsync=$null; cancelled=$false; kind=$null; closeAfterCancel=$false}

function Set-Status([string]$Message,[bool]$Warning=$false) {
    $ui.StatusText.Text=$Message
    $ui.StatusText.Foreground=if ($Warning) {[Windows.Media.Brushes]::Salmon} else {[Windows.Media.BrushConverter]::new().ConvertFromString('#55C6E7')}
}

function Set-Busy([bool]$Busy) {
    $state.busy=$Busy
    $ui.ScanButton.IsEnabled=-not $Busy
    $ui.DemoButton.IsEnabled=-not $Busy
    $ui.CacheCheck.IsEnabled=-not $Busy
    $ui.BrowseButton.IsEnabled=-not $Busy
    $ui.AppBox.IsEnabled=-not $Busy
    $ui.ExportButton.IsEnabled=(-not $Busy -and $null -ne $state.report)
    $ui.AnalyzeButton.IsEnabled=(-not $Busy -and -not [string]::IsNullOrWhiteSpace([string]$state.framePath))
    $ui.CancelButton.IsEnabled=($Busy -and -not $state.cancelled)
    $ui.BusyBar.Visibility=if($Busy){[Windows.Visibility]::Visible}else{[Windows.Visibility]::Collapsed}
}

function Show-Report {
    $report=$state.report
    if ($null -eq $report) { return }
    $hw=$report.hardware
    $ui.ModeText.Text=if ($report.demo) {'SYNTHETIC DEMO'} elseif (-not $report.hardwareCollected) {'Frame CSV only'} else {'PC scan loaded'}
    $ui.ModeText.Foreground=if ($report.demo) {[Windows.Media.Brushes]::Goldenrod} else {[Windows.Media.BrushConverter]::new().ConvertFromString('#A7B8CC')}
    $ui.CpuValue.Text='Unavailable'
    $ui.CpuDetail.Text='-'
    if ($hw.cpu.Count -gt 0) {
        $cpu=$hw.cpu[0]
        $ui.CpuValue.Text=[string]$cpu.model
        $ui.CpuDetail.Text="$($cpu.cores) cores / $($cpu.logicalProcessors) threads"
    }
    $ui.GpuValue.Text='Unavailable'
    $ui.GpuDetail.Text='-'
    if ($hw.gpu.Count -gt 0) {
        $gpu=$hw.gpu[0]
        $ui.GpuValue.Text=[string]$gpu.model
        if ($gpu.width -gt 0 -and $gpu.height -gt 0) { $ui.GpuDetail.Text="$($gpu.width) x $($gpu.height) / $($gpu.refreshHz) Hz" }
        else { $ui.GpuDetail.Text="Driver: $($gpu.driverVersion)" }
    }
    $ui.RamValue.Text='Unavailable'
    $ui.RamDetail.Text='-'
    $ui.RamBar.Value=0
    if ($hw.memory) {
        $ui.RamValue.Text="$($hw.memory.visibleGiB) GiB"
        $ui.RamDetail.Text="$($hw.memory.availableGiB) GiB available / $($hw.memory.inUsePercent)% used"
        if ($null -ne $hw.memory.inUsePercent) { $ui.RamBar.Value=[math]::Max(0.0,[math]::Min(100.0,[double]$hw.memory.inUsePercent)) }
    }
    $ui.OsValue.Text='Unavailable'
    $ui.OsDetail.Text='-'
    if ($hw.os) { $ui.OsValue.Text=[string]$hw.os.name; $ui.OsDetail.Text="Build $($hw.os.build)" }
    $board='Motherboard unavailable.'
    if ($hw.board) {$board="Motherboard: $($hw.board.manufacturer) $($hw.board.model)"}
    $ui.SystemDetail.Text=$board
    if ($hw.warnings.Count -gt 0) { $ui.SystemDetail.Text+=[Environment]::NewLine+($hw.warnings -join [Environment]::NewLine) }
    $ui.CpuGrid.ItemsSource=[object[]]@($hw.cpu)
    $ui.GpuGrid.ItemsSource=[object[]]@($hw.gpu)
    $ui.RamGrid.ItemsSource=[object[]]@($hw.memoryModules)
    $ui.CacheGrid.ItemsSource=[object[]]@($report.caches)
    $ui.CacheSummary.Text=Get-NexusDesktopCacheSummary -Caches $report.caches -Included $report.cachesIncluded
    $storage=[object[]]@(Get-NexusDesktopStorageRows -Volumes $hw.volumes)
    $ui.StorageItems.ItemsSource=$storage
    $ui.StorageEmpty.Text=if ($report.hardwareCollected) {'No fixed-volume information available.'} else {'No hardware scan included.'}
    $ui.StorageEmpty.Visibility=if ($storage.Count -eq 0) {[Windows.Visibility]::Visible} else {[Windows.Visibility]::Collapsed}
    $ui.FindingsList.ItemsSource=[object[]]@($report.findings)
    $ui.FindingsEmpty.Visibility=if ($report.findings.Count -eq 0) {[Windows.Visibility]::Visible} else {[Windows.Visibility]::Collapsed}

    if ($report.frameAnalysis) {
        $view=Get-NexusDesktopFrameView -Frame $report.frameAnalysis
        $ui.FpsValue.Text=$view.Fps
        $ui.P95Value.Text=$view.P95
        $ui.P99Value.Text=$view.P99
        $prefix=if ($report.frameOrigin -eq 'synthetic_demo') {'Synthetic example | '} else {'Imported capture | '}
        $ui.FrameSummary.Text=$prefix+$view.Summary
        $ui.Over33Bar.Value=$view.Over33Percent
        $ui.Over50Bar.Value=$view.Over50Percent
        $ui.Over33Value.Text="$($view.Over33Count) / $($view.Over33Percent)%"
        $ui.Over50Value.Text="$($view.Over50Count) / $($view.Over50Percent)%"
    } else {
        $ui.FpsValue.Text='-'; $ui.P95Value.Text='-'; $ui.P99Value.Text='-'
        $ui.FrameSummary.Text='No CSV analyzed.'
        $ui.Over33Bar.Value=0; $ui.Over50Bar.Value=0; $ui.Over33Value.Text='-'; $ui.Over50Value.Text='-'
    }
}

function Start-JobScan([string]$Kind) {
    if ($state.busy) { return }
    $state.kind=$Kind; $state.cancelled=$false; $state.cancelAsync=$null
    Set-Busy $true
    Set-Status $(if($Kind -eq 'frame'){'Reading CSV frame intervals...'} elseif($Kind -eq 'demo'){'Loading synthetic demonstration...'} else{'Reading hardware and selected cache locations...'})
    try {
        $state.runspace=[RunspaceFactory]::CreateRunspace()
        $state.runspace.Open()
        $state.pipeline=[PowerShell]::Create()
        $state.pipeline.Runspace=$state.runspace
        $worker={
            param($CoreModule,$JobKind,$SkipCache,$CsvPath,$AppName)
            $ErrorActionPreference='Stop'
            Import-Module $CoreModule -Force
            switch ($JobKind) {
                'scan' { New-NexusDesktopReport -SkipCaches:$SkipCache }
                'demo' { New-NexusDesktopReport -Demo -SkipCaches:$SkipCache }
                'frame' { Read-NexusDesktopFrame -Path $CsvPath -Application $AppName }
                default { throw 'Unknown background action.' }
            }
        }
        [void]$state.pipeline.AddScript($worker.ToString()).AddArgument($core).AddArgument($Kind).AddArgument(-not [bool]$ui.CacheCheck.IsChecked).AddArgument([string]$state.framePath).AddArgument([string]$ui.AppBox.Text)
        $state.async=$state.pipeline.BeginInvoke()
        $timer.Start()
    } catch {
        if ($state.pipeline) {$state.pipeline.Dispose()}
        if ($state.runspace) {$state.runspace.Dispose()}
        $state.pipeline=$null; $state.runspace=$null; $state.async=$null
        Set-Busy $false
        Set-Status "Unable to start: $($_.Exception.Message)" $true
    }
}

function Request-Cancel {
    if (-not $state.busy -or $state.cancelled) {return}
    $state.cancelled=$true
    $ui.CancelButton.IsEnabled=$false
    Set-Status 'Cancelling background operation...'
    try {$state.cancelAsync=$state.pipeline.BeginStop($null,$null)} catch { }
}

$timer=[Windows.Threading.DispatcherTimer]::new()
$timer.Interval=[TimeSpan]::FromMilliseconds(150)
$timer.Add_Tick({
    if ($null -eq $state.async -or -not $state.async.IsCompleted) { return }
    if ($null -ne $state.cancelAsync -and -not $state.cancelAsync.IsCompleted) {return}
    $timer.Stop()
    try {
        if ($state.cancelAsync) {$state.pipeline.EndStop($state.cancelAsync)}
        $results=@($state.pipeline.EndInvoke($state.async))
        if ($state.cancelled) { Set-Status 'Operation cancelled. Previous results retained.' }
        elseif ($results.Count -ne 1) { throw 'The background operation did not return a single report.' }
        else {
            if ($state.kind -eq 'frame') {
                if ($null -eq $state.report) {$state.report=New-NexusDesktopReport -FrameOnly}
                $state.report=Set-NexusDesktopFrame -Report $state.report -Frame $results[0]
            } else { $state.report=$results[0] }
            Show-Report
            if ($state.kind -eq 'scan' -and $state.report.hardware.warnings.Count -gt 0) {
                Set-Status "Scan complete with $($state.report.hardware.warnings.Count) warnings. See Hardware." $true
            } elseif ($state.kind -eq 'demo') { Set-Status 'Synthetic demo loaded. Results are not measurements of your PC.' }
            elseif ($state.kind -eq 'frame') { Set-Status 'CSV analysis complete.' }
            else { Set-Status 'Scan complete. Results remain local unless you export a report.' }
        }
    } catch {
        if ($state.cancelled) {Set-Status 'Operation cancelled. Previous results retained.'}
        else {Set-Status "Operation failed: $($_.Exception.Message)" $true}
    } finally {
        if ($state.pipeline) {$state.pipeline.Dispose()}
        if ($state.runspace) {$state.runspace.Dispose()}
        $state.pipeline=$null; $state.runspace=$null; $state.async=$null; $state.cancelAsync=$null; $state.cancelled=$false
        Set-Busy $false
        if ($state.closeAfterCancel) { $window.Close() }
    }
})

$ui.ScanButton.Add_Click({Start-JobScan 'scan'})
$ui.DemoButton.Add_Click({Start-JobScan 'demo'})
$ui.CancelButton.Add_Click({Request-Cancel})
$ui.BrowseButton.Add_Click({
    $dialog=[Microsoft.Win32.OpenFileDialog]::new()
    $dialog.Title='Select frame-time CSV'; $dialog.Filter='CSV files (*.csv)|*.csv'; $dialog.CheckFileExists=$true
    if ($dialog.ShowDialog($window) -eq $true) {
        $state.framePath=$dialog.FileName
        $ui.FramePathBox.Text=[IO.Path]::GetFileName($state.framePath)
        $ui.AnalyzeButton.IsEnabled=$true
    }
})
$ui.AnalyzeButton.Add_Click({Start-JobScan 'frame'})
$ui.ExportButton.Add_Click({
    if ($null -eq $state.report) {return}
    $dialog=[Microsoft.Win32.SaveFileDialog]::new()
    $dialog.Title='Save local diagnostic report'; $dialog.Filter='JSON report (*.json)|*.json'
    $dialog.DefaultExt='.json'; $dialog.AddExtension=$true; $dialog.FileName='pc-nexus-report.json'; $dialog.OverwritePrompt=$false
    if ($dialog.ShowDialog($window) -eq $true) {
        try {
            Write-NexusDesktopReport -Report $state.report -Path $dialog.FileName
            Set-Status "Report saved: $([IO.Path]::GetFileName($dialog.FileName)). Review it before sharing."
        } catch {Set-Status "Could not save. Choose a new filename: $($_.Exception.Message)" $true}
    }
})
$window.Add_Closing({
    param($Sender,$EventArgs)
    if ($state.busy) { $EventArgs.Cancel=$true; $state.closeAfterCancel=$true; Request-Cancel }
})
if ($SmokeTest) {
    Start-JobScan 'demo'
    $deadline=[datetime]::UtcNow.AddSeconds(20)
    while ($state.busy -and [datetime]::UtcNow -lt $deadline) {
        $pumpFrame=[Windows.Threading.DispatcherFrame]::new()
        $pumpTimer=[Windows.Threading.DispatcherTimer]::new()
        $pumpTimer.Interval=[TimeSpan]::FromMilliseconds(100)
        $pumpTimer.Add_Tick({$pumpTimer.Stop();$pumpFrame.Continue=$false})
        $pumpTimer.Start()
        [Windows.Threading.Dispatcher]::PushFrame($pumpFrame)
    }
    if ($state.busy) { Request-Cancel; throw 'Demo operation did not complete within 20 seconds.' }
    if ($null -eq $state.report -or -not $state.report.demo -or $ui.CpuValue.Text -ne 'Demo 8-core CPU' -or $ui.FpsValue.Text -eq '-' -or -not $ui.ExportButton.IsEnabled) {
        throw "GUI demo validation failed. Status: $($ui.StatusText.Text)"
    }
    if ($PreviewPath) {
        $ui.MainTabs.SelectedIndex=$PreviewTabIndex; $size=[Windows.Size]::new(1180,740)
        $window.Content.Measure($size); $window.Content.Arrange([Windows.Rect]::new($size)); $window.Content.UpdateLayout()
        $bitmap=[Windows.Media.Imaging.RenderTargetBitmap]::new(1180,740,96,96,[Windows.Media.PixelFormats]::Pbgra32)
        $bitmap.Render($window.Content)
        $encoder=[Windows.Media.Imaging.PngBitmapEncoder]::new()
        $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
        $file=[IO.File]::Open($PreviewPath,[IO.FileMode]::CreateNew)
        try {$encoder.Save($file)} finally {$file.Dispose()}
    }
    Write-Output 'PASS: background demo, bindings, and export button verified.'
    $window.Close()
    return
}
if ($Demo) {$window.Add_ContentRendered({if (-not $state.busy -and $null -eq $state.report){Start-JobScan 'demo'}})}
[void]$window.ShowDialog()
$timer.Stop()
