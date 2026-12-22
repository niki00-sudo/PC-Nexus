# PC Nexus desktop preview

## Launch

On Windows 11, extract the full source archive and double-click Start-PC-Nexus.cmd. It launches the GUI using built-in Windows PowerShell 5.1 in STA mode without requesting elevation or changing execution policies.

Alternatively, open a PowerShell terminal in the extracted project folder and run:

    .\pc-nexus-gui.ps1

This requires STA mode (on Windows it is normally the default). Use the launcher if this requirement is not satisfied. You can also run PowerShell 7 with its Windows desktop components available and the -STA option.

## Test the preview

1. Open the GUI. It should initially display "No data loaded".
2. Click Load demo. Verify that the title says SYNTHETIC DEMO, and visit all four tabs.
3. Click Scan this PC. Confirm the CPU, GPU, RAM, storage and cache data match your machine. A scan with caches enabled can take longer; uncheck Include shader caches for a faster scan.
4. In Frame times, select examples/synthetic-frames.csv and click Analyze CSV. It should show 10 intervals and a mean of 41.58 FPS; this is synthetic data, not a benchmark.
5. Export JSON to a new filename. Check that the report contains the demo flag, hardware, cache and frame data. PC Nexus never overwrites an existing JSON file.
6. Try the Cancel button during a scan. Cancellation waits until the active background pipeline stops.
7. Run the automated checks:

    .\tests\run-tests.ps1
    .\tests\gui-tests.ps1
    .\pc-nexus-gui.ps1 -ValidateUi
    .\pc-nexus-gui.ps1 -SmokeTest

The smoke test opens no visible window; it loads the GUI, runs a background synthetic demo, checks the populated controls and closes the window.

## Limitations

- Preview release; test live hardware on each supported PC before calling it stable.
- The underlying engine collects snapshots, not an always-on live monitor. It cannot measure temperatures, GPU utilization or dedicated VRAM yet.
- Frame analysis reads existing CSV files and does not capture frames itself. A synthetic demo is clearly marked; imported captures are distinguished from synthetic demo statistics.
- Some Windows settings or sandboxed environments may restrict CIM or script execution. Keep your existing security policy and do not globally bypass it.
- No elevation, registry edits, shader-cache deletion, game injection or telemetry.
- Review exported reports before sharing them.