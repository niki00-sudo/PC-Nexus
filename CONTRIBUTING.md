# Contributing to PC Nexus

1. Test with Windows PowerShell 5.1 or PowerShell 7 on Windows 11.
2. Open an issue with the exact command, expected behavior and actual result. Do not paste identifying information.
3. Keep changes safe and read-only by default. Never follow junctions or upload data automatically.
4. Add regression tests for parsing, finding rules and failure behavior.
5. Run `./tests/run-tests.ps1` before opening a pull request.
6. Keep changes small, documented and reviewable.

Maintainer routine: reproduce issues, decide scope, review patches, run tests, document release notes, and verify releases against relevant hardware. Avoid artificial popularity or activity metrics.

Proposed work: verified hardware fixtures, optional vendor GPU telemetry, frame capture documentation and user-facing report improvements.
