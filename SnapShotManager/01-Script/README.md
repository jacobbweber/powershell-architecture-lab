# `01-Script/` — Inline Script Baseline (What Hurts)

This folder is the intentional **"before" implementation**: a single flat, function-free PowerShell script ([SnapShotManager.ps1](./SnapShotManager.ps1)) driven by [Controller.ps1](./Controller.ps1). Every concern — parameter checks, policy thresholds, Hyper-V cmdlets, logging, and console formatting — lives inline in one `if/elseif` chain.

---

## Architecture & Flow

```mermaid
flowchart LR
    driver["Controller.ps1\nCalls script per operation"] --> mono["SnapShotManager.ps1\nSingle flat if/elseif blob"]
    mono --> list["List Branch\nInline VM check + Get-VM\nHardcoded StaleDays = 7\nCopy-pasted Add-Content"]
    mono --> create["Create Branch\nInline validation\nCheckpoint-VM\nNo tag taxonomy"]
    mono --> del["Delete Branch\nInline wildcard ban\nRemove-VMSnapshot\nNo active/chain guard"]
```

```text
01-Script/
├── README.md
├── Controller.ps1          # Demo driver invoking SnapShotManager.ps1
├── SnapShotManager.ps1     # Flat procedural script (no functions, no layers)
└── logs/                   # Runtime log target (inline Add-Content)
```

---

## What This Implementation Proves (and Where It Hurts)

Inspecting [SnapShotManager.ps1](./SnapShotManager.ps1) surfaces the concrete Day-2 failures that motivate moving to an organized architecture:

1. **Cmdlet collisions break everything:** Unqualified `Get-VM` fails immediately when `VMware.VimAutomation.Core` (PowerCLI) is installed on the same workstation.
2. **Vendor schema typos leak everywhere:** The `List` branches read `$_.CreateTime` instead of Hyper-V's actual `.CreationTime`, throwing under `Set-StrictMode -Version Latest`.
3. **Duplicated policy & copy-pasted logging:** `StaleDays = 7` and `Test-Path` / `Add-Content` are repeated across branches (including a broken `-f` format call in the `List` log line).
4. **Missing safety rules:** Any arbitrary string is accepted for `-PurposeTag`, `-Description` is optional, and `Delete` has no protection against deleting fresh `active` snapshots or parent checkpoints with child chains.
5. **Untestable offline:** You cannot unit-test staleness math or wildcard rules without running against a live Hyper-V host.

---

## Run & Test

> [!NOTE]
> `01-Script/` is kept intentionally broken/minimal as the "before" comparison artifact. There are no unit tests because logic cannot be isolated from Hyper-V.

```powershell
# Inspect the live failures / behavior against testsnapshotmgr:
.\01-Script\Controller.ps1
```

---

## Lab Progression

**Next:** [02-AFrame/README.md](../02-AFrame/README.md) | **Shared Architecture:** [docs/Architecture.md](../docs/Architecture.md) | **Curriculum:** [Chapter 01: Why Architecture Matters](../docs/references/01-why-architecture-matters-and-four-building-blocks.md)
