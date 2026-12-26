# Contributing to wifi-doctor

The goal: **tell people why their Wi-Fi is bad, and only change PC settings that have a clear, explainable reason.** No registry "speed tweaks" without a source.

## How the code is laid out

```
wifidoc.ps1          entry point: menu and commands (scan, speed, fix, undo, history)
src/Platform.ps1     everything that touches Windows or the network (WLAN API, adapter, powercfg, event log, ping, download)
src/Analysis.ps1     pure functions: channels, bands, ping statistics, the verdict, crowding, drops
src/Scan.ps1         gathers the facts once; speed test and its history
src/Core.ps1         check registry, undo journal, engine
src/Ui.ps1           output and choosing
checks/*.ps1         one file per check
tests/               runner, fake platform, made-up PCs (Profiles.ps1), tests
```

Checks never call Windows directly; they get everything from the facts and change things through `src/Platform.ps1`, so the tests can fake it. A lint test enforces this.

## Adding a check

Copy a check in `checks/` and fill in:

- `Id`, `Name`, `Impact` (Big, Medium, Small), `Why` (what it is and why it matters, in plain words), `Tradeoff` (what the user gives up).
- `Kind`: `Change` (needs `Apply` and `Undo`), `OneWay` or `Advice`.
- `Test` returns `New-WdResult` with a status: `Recommended` (clear win), `Optional` (depends on the person), `Advice` (something to do by hand), `Ok` or `NotApplicable`.
- `Apply` returns what `Undo` needs to put the exact old value back.
- Set `ResetsAdapter = $true` if applying it restarts the adapter.

Then add a profile to `tests/Profiles.ps1` and a test that applies the fix and undoes it.

## Running the tests

```bash
pwsh -File tests/Run-Tests.ps1                     # PowerShell 7 on Windows, macOS or Linux
pwsh -File tests/Run-Tests.ps1 -Filter speed
```

```powershell
powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1    # Windows PowerShell 5.1
```

## Style

- Windows PowerShell 5.1 compatible and plain ASCII; the lint tests check this.
- Read settings by ID (registry keyword, power setting GUID, WLAN API), never by text on screen, so it works in every Windows language.
- Plain words for anything the user reads; always say what they give up.
