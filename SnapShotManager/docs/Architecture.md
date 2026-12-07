# Architecture & Cross-Cutting Invariants

## Lab Purpose

`SnapShotManager` implements the exact same Hyper-V snapshot rules (F01 List, F02 Create, F03 Delete) across three progressively structured stages so every architectural boundary is visible in running code:

1. **[`01-Script/`](../01-Script/README.md)** — Single flat inline script (intentional "before" baseline).
2. **[`02-AFrame/`](../02-AFrame/README.md)** — **Pure A-Frame** (**Coordinator** -> **Core / Policy** & **Adapter**, `0` interfaces).
3. **[`03-Hexagonal/`](../03-Hexagonal/README.md)** — **Pure Hexagonal / Ports & Adapters** (Driving **Adapter** -> **Core UseCases** -> **Port / Interface** <- Driven **Adapters**).

Each folder's `README.md` holds its own architecture diagram, file layout, and run commands. This document defines the **shared invariants** that stay identical across `02-AFrame/` and `03-Hexagonal/`.

---

## The Fixed Building-Block Roles

| Role | Owns | Explicitly Refuses to Own | Failure Mode Prevented |
|---|---|---|---|
| **Data Model** | Plain `PSCustomObject` (`SnapshotRecord`, UTC `Created`) | Vendor properties (`CreationTime`, `HardDrives`) | Stops Hyper-V schema typos or vendor coupling from leaking into Core |
| **Core / Policy** | Pure validation, lifecycle thresholds, name encoding/decoding, pre-create and pre-delete gates (plus `UseCases` in `03-Hexagonal`) | Direct `Hyper-V\*` calls, vendor `VMSnapshot` objects, file/console I/O | Keeps policy rules deterministic and unit-testable without Hyper-V |
| **Adapter** | Module-qualified `Hyper-V\*` cmdlets, CIM `Msvm_VirtualSystemSettingData` queries, log file I/O (plus `InMemoryAdapters` & Driving CLI in `03-Hexagonal`) | Staleness rules, tag lists, wildcard bans, safety gates | Isolates cmdlet collisions and Hyper-V caching quirks in one replaceable boundary |
| **Coordinator** | Parameter binding, `ShouldProcess`/`-WhatIf`, sequencing Adapter -> Core / Policy -> Adapter (`02-AFrame` only) | Business decision math, `Hyper-V\*` cmdlets, file writes | Prevents duplicated orchestration while keeping Core interface-free in A-Frame |
| **Port / Interface** | Method-only contracts (`IHyperVSnapshotPort`, `ILogPort`) in `03-Hexagonal/core/ports/Ports.ps1` | Any Hyper-V cmdlet, file path, or adapter state | Lets Core own multi-step workflows while remaining 100% offline-testable with zero `Mock` calls |

---

## Shared Core / Policy Catalog (Identical in `02-AFrame` & `03-Hexagonal`)

| Policy | Rule | What Breaks Without It |
|---|---|---|
| **Lifecycle Status** | `0..<7d` = `active`, `7..<30d` = `stale`, `>=30d` = `ready-to-delete` (UTC comparison; `ReadyToDeleteDays > StaleDays` enforced) | Stale checkpoints sit unnoticed or local-timezone DST shifts distort age |
| **Purpose Taxonomy & Name Encoding** | Requires tag in `backup \| patching \| testing \| migration \| rollback \| incident`, description `5..120` chars (slug `<=40` chars), encodes `{tag}__{vm}__{yyyyMMddHHmmss}Z__{slug}` | Untraceable checkpoints (`Checkpoint 1`) accumulate with no owner intent |
| **Reversible Name Decoding** | Parses managed `__`-delimited names; classifies manual/legacy Hyper-V checkpoints as `IsManaged = $false`, `PurposeTag = 'unmanaged'` | Manual Hyper-V checkpoints crash list parsing or masquerade as managed |
| **Pre-Create Decision Gate** | Validates VMName, PurposeTag, Description, blocks duplicate snapshot names loudly, emits non-blocking warning when stale snapshots exist | Duplicate or malformed checkpoints fail late in Hyper-V or create ambiguous duplicates |
| **Pre-Delete Safety Gate** | Blocks wildcards (`*`, `?`, `[`, `` ` ``) before existence check, requires exact match, blocks deleting parent snapshots with child chains, blocks `active` deletion unless `-Force` is passed | Wildcards or hasty deletion destroy active rollback points or alter checkpoint chains |
| **Data Model Enrichment** | Normalizes `Created` to UTC and attaches `AgeDays`, `PurposeTag`, `DescriptionSlug`, `IsManaged`, `Status` | Every entry point duplicates status + decoding assembly |

---

## 3-Way Lab Comparison

| Dimension | `01-Script/` | `02-AFrame/` | `03-Hexagonal/` |
|---|---|---|---|
| **Cmdlet collision resilience** | Unqualified `Get-VM` collides with PowerCLI | Module-qualified `Hyper-V\*` inside `private/adapters/` | Module-qualified `Hyper-V\*` inside `HyperVSnapshotAdapter` |
| **Vendor schema drift** | Accesses non-existent `.CreateTime` (throws under StrictMode) | Translated once from `.CreationTime` to `SnapshotRecord.Created` | Translated once inside `HyperVSnapshotAdapter` |
| **In-process cmdlet cache quirk** | Vulnerable to `Get-VMSnapshot -VMName` stale cache | Absorbed in `private/adapters/` via CIM + `-Id` | Absorbed in `HyperVSnapshotAdapter` via CIM + `-Id` |
| **Workflow owner** | Flat `if/elseif` script | **Coordinator** (`public/*.ps1`) | **Core UseCases** (`core/usecases/SnapshotUseCases.ps1`) |
| **Offline test strategy** | Not testable offline | Pure Core (`0` mocks) + Pester `Mock` on Coordinator | `InMemorySnapshotAdapter` & `InMemoryLogAdapter` (`0` mocks anywhere) |
| **Honest cost** | Fragile, duplicated, untestable | Module manifest + Adapter translation files | Extra `Ports.ps1`, UseCases, `class` & factory boilerplate |

---

## Shared Logging & Verified Environment Facts (2026-12-07)

- **Logging:** Structured UTC lines `{0:o} [{1}] [{2}] {3}` (`ERROR`, `WARN`, `INFO`, `DEBUG`), owned by Adapters (`02-AFrame/logs/snapshotmanager.log`, `03-Hexagonal/logs/snapshotmanager-hex.log`). I/O errors emit `Write-Warning` and never break caller execution.
- **Host environment:** PowerShell `7.6.10`, Pester `5.7.1`, Hyper-V `2.0.0.0`, `VMware.VimAutomation.Core` `13.3.0.24145081`, test VM `testsnapshotmgr` (`State: Off`).
- **Verified Hyper-V quirks:**
  - `Hyper-V\VMSnapshot` uses **`CreationTime`**, not `CreateTime`.
  - `Hyper-V\Checkpoint-VM` has no `Description` or `Tag` parameter; Core encodes both into `-SnapshotName`.
  - `Hyper-V\Get-VMSnapshot -VMName` caches stale results in-process after `Checkpoint-VM` in PowerShell 7; Adapters query CIM `Msvm_VirtualSystemSettingData` (`root\virtualization\v2`) and remove via `Hyper-V\Get-VMSnapshot -Id`.

See [Curriculum Reference Map](./references/README.md) (`00`–`07`) for the step-by-step design lessons behind this repository.
