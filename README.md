# PC Nexus

**Read-only Windows gaming diagnostics** — hardware, storage, shader-cache usage and offline frame timing analysis.

PC Nexus is an early-stage open-source tool for players and maintainers who want reproducible diagnostics without registry tweaks, service disabling or cache deletion. Windows 11 is the target; the scripts use Windows PowerShell 5.1 or PowerShell 7 with Windows CIM cmdlets. There are no external runtime dependencies or telemetry.

## Desktop application (v0.2.0 preview)

Double-click **Start-PC-Nexus.cmd**, or open PowerShell in the extracted project folder and run:

~~~powershell
.\pc-nexus-gui.ps1
~~~

The desktop dashboard has Overview, Hardware, Shader caches and Frame times tabs. Use **Load demo** to explore synthetic data, then **Scan this PC** to collect real diagnostics. Hardware/cache scans and CSV imports run in a background operation with cancellation. The optional JSON export stays on your device.

![PC Nexus desktop overview, synthetic data](docs/desktop-preview.png)

See [GUI.md](GUI.md) for launch requirements, testing and known limitations. The command-line interface below remains available.
## Quick start

1. Download or clone the source, extract it and open the folder in PowerShell.
2. Read the source before running the scripts.
3. Try the synthetic demo first:

~~~powershell
.\pc-nexus.ps1 -Demo
~~~

4. Collect information about your PC (normal user, not administrator):

~~~powershell
.\pc-nexus.ps1
~~~

For faster inventory, use:

~~~powershell
.\pc-nexus.ps1 -SkipCaches
~~~

If Windows blocks a downloaded script, verify the source and provenance first. Follow your organization's execution policy; do not globally disable it. Windows may require you to unblock the individually reviewed script and module files.

## Frame timing analysis

Export a **single game, process and swap chain** capture to CSV from a trusted frame capture tool (such as PresentMon). PC Nexus accepts `msBetweenPresents`, `FrameTime`, `FrameTimeMs` or `frame_ms` containing milliseconds, with decimal points.

~~~powershell
.\pc-nexus.ps1 -SkipCaches -FrameCsv .\capture.csv
.\pc-nexus.ps1 -SkipCaches -FrameCsv .\capture.csv -Application game.exe
~~~

Synthetic example (not a performance benchmark):

~~~powershell
.\pc-nexus.ps1 -Demo -FrameCsv .\examples\synthetic-frames.csv
~~~

The mean FPS estimate is 1000 / mean positive interval in ms; P95/P99 use nearest-rank percentiles. Counts above 33.33 ms and 50 ms identify long intervals to investigate. If present, application/process/swap-chain columns are used to reject ambiguous captures. Invalid or nonpositive intervals are skipped and counted. The input is limited to 25 MiB. Confirm time units and capture a repeatable scene; present timing does not always equal display timing.

## Optional local report

~~~powershell
.\pc-nexus.ps1 -ReportPath .\my-report.json
~~~

The file is never overwritten. Reports include hardware models, drivers, memory configuration, drive letters/free space, cache size estimates and optional aggregated frame statistics. No usernames, serial numbers, hostnames, process names or file paths are intentionally included in the JSON, except generic cache names and drive letters. **Review reports before sharing**, as hardware configurations can still be identifying. Reports do not upload automatically.

## What it does (and does not do)

- CPU and GPU model/driver/display snapshots, board name, RAM module capacities/configured speeds, and fixed-volume free space.
- Bounded measurement of known DirectX/NVIDIA/AMD/Intel cache locations. Partial results are lower bounds. It skips junctions/reparse points and does not open cache file contents.
- Conservative findings for low free disk space, memory pressure, large caches and long frame intervals. These thresholds are heuristics, not definitive diagnoses.
- No game injection, FPS unlocker, overclock, registry edits, service edits, driver changes or automatic cleanup.
- GPU VRAM is intentionally omitted: legacy Windows CIM GPU memory values can be wrong on modern cards. Dedicated VRAM, temperatures, GPU utilization and live overlay remain future features.
- Driver cache paths change; missing locations are normal.
- Hardware snapshots are not a benchmark, and the tool does not promise higher FPS.

## Development

Run dependency-free assertions:

~~~powershell
.\tests\run-tests.ps1
~~~

The CI workflow runs the CLI and GUI model suites on Windows. Demo data is synthetic. Genuine issues, tested fixes and reproducible contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT. See [LICENSE](LICENSE).
