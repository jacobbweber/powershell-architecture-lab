# F01 Engineering Design: List Snapshots

Stage 4 artifact. Complete contract for `Get-SmsSnapshot` (**Coordinator**), `Get-SmsSnapshotStatus` / `ConvertFrom-SmsSnapshotName` / `New-SmsSnapshotRecord` (**Core / Policy & Data Model**), and `Get-SmsHyperVSnapshot` / `Write-SmsLog` (**Adapter**).

## Locked decisions (from backlog)

- Lifecycle thresholds: **`7` days** (`active` -> `stale`), **`30` days** (`stale` -> `ready-to-delete`), global rules in Core.
- All errors terminating; internal `$ErrorActionPreference = 'Stop'`.
- Log levels: `ERROR`, `WARN`, `INFO`, `DEBUG`. Log file under `02-AFrame/logs/snapshotmanager.log`.

## Verified environment facts (2026-12-07)

- `VMware.VimAutomation.Core` (`13.3.0.24145081`) shadows unqualified `Get-VM`. All Hyper-V calls in Adapters MUST be module-qualified (`Hyper-V\Get-VM`, `Hyper-V\Get-VMSnapshot`).
- `Hyper-V\Get-VMSnapshot -VMName` caches stale results in-process after `Checkpoint-VM` in PowerShell 7; `Get-SmsHyperVSnapshot` queries CIM `Msvm_VirtualSystemSettingData` (`root\virtualization\v2`) directly for live reads while still validating VMs via `Hyper-V\Get-VM`.
- Returned `Microsoft.HyperV.PowerShell.VMSnapshot` / CIM snapshot objects expose **`CreationTime`** (`System.DateTime`), NOT `CreateTime`.
- Empty snapshot list returns an empty array `@()`, not an error.
- VM `testsnapshotmgr` exists (`State: Off`).

## Component Blueprint (A-Frame)

```mermaid
flowchart LR
    subgraph APP["APP: Coordinator"]
        coord["Get-SmsSnapshot\nBinds -VMName, -Status, thresholds\nSorts by VMName, Created\nEmits enriched SnapshotRecord"]
    end

    subgraph CORE["CORE: Rules & Contracts"]
        dm["New-SmsSnapshotRecord\nData Model: SnapshotRecord (UTC)\nConvertTo-SmsEnrichedSnapshotRecord"]
        decode["ConvertFrom-SmsSnapshotName\nDecodes managed names\nor unmanaged fallback"]
        status["Get-SmsSnapshotStatus\nactive: < 7d | stale: 7-29d\nready-to-delete: >= 30d"]
    end

    subgraph INFRA["INFRA: Hyper-V & Log Adapters"]
        mod["Assert-SmsHyperVModule\nEnsures Hyper-V module loaded"]
        read["Get-SmsHyperVSnapshot\nHyper-V\\Get-VM + CIM\nMsvm_VirtualSystemSettingData"]
        log["Write-SmsLog\nUTC INFO/DEBUG log\nWarns on I/O error"]
    end

    coord --> dm
    coord --> read
    coord --> log
    dm --> decode
    dm --> status
    read --> mod
    read --> log
    read -->|"maps CIM -> Data Model"| dm
```

## Data contracts (Data Model — Core never sees vendor types)

### `SnapShotManager.SnapshotRecord` (produced by Adapter, enriched by Core, emitted by Coordinator)

| Field | Type | Source | Notes |
|---|---|---|---|
| `VMName` | `[string]` | `VMSnapshot.VMName` | Exact Hyper-V VM name |
| `Name` | `[string]` | `VMSnapshot.Name` | Raw Hyper-V snapshot name |
| `Created` | `[datetime]` | `VMSnapshot.CreationTime` | Normalized to UTC |
| `Id` | `[string]` | `VMSnapshot.Id` | GUID string (or `''`) |
| `ParentSnapshotId` | `[string]` | `VMSnapshot.ParentSnapshotId` | Parent GUID string (or `''`) |
| `ParentSnapshotName` | `[string]` | `VMSnapshot.ParentSnapshotName` | Parent name (or `''`) |
| `AgeDays` | `[Nullable[double]]` | Computed by Core | Rounded elapsed UTC days |
| `PurposeTag` | `[string]` | Decoded by Core | Approved tag or `'unmanaged'` |
| `DescriptionSlug` | `[string]` | Decoded by Core | Slug from encoded name (or `''`) |
| `IsManaged` | `[Nullable[bool]]` | Decoded by Core | `$true` if name matches standard format, else `$false` |
| `Status` | `[string]` | Computed by Core | `'active'`, `'stale'`, or `'ready-to-delete'` |

### Status enum (Core-owned)

- `active` — Age `< 7` days.
- `stale` — Age `>= 7` days and `< 30` days.
- `ready-to-delete` — Age `>= 30` days.

## File plan (implemented paths in `02-AFrame/`)

```text
02-AFrame/
├── SnapShotManager.psd1
├── SnapShotManager.psm1
├── logs/
│   └── snapshotmanager.log
├── public/
│   └── Get-SmsSnapshot.ps1
├── private/
│   ├── core/
│   │   ├── New-SmsSnapshotRecord.ps1
│   │   ├── Get-SmsSnapshotStatus.ps1
│   │   └── ConvertFrom-SmsSnapshotName.ps1
│   └── adapters/
│       ├── Assert-SmsHyperVModule.ps1
│       ├── Get-SmsHyperVSnapshot.ps1
│       └── Write-SmsLog.ps1
```

## Function contracts

### Coordinator: `public/Get-SmsSnapshot.ps1`

```powershell
function Get-SmsSnapshot {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$VMName = '',

        [ValidateSet('active', 'stale', 'ready-to-delete')]
        [string]$Status = '',

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30
    )
}
```

Flow:
1. Enforce `$ErrorActionPreference = 'Stop'` and validate `ReadyToDeleteDays -gt StaleDays`.
2. Read plain `SnapshotRecord[]` from Adapter `Get-SmsHyperVSnapshot -VMName $VMName`.
3. Enrich each record in Core via `ConvertTo-SmsEnrichedSnapshotRecord` (`ConvertFrom-SmsSnapshotName` + `Get-SmsSnapshotStatus` + `AgeDays`).
4. Filter by `-Status` if supplied, then sort by `VMName, Created` so multi-VM results are grouped consistently.
5. Write `INFO` audit entry via `Write-SmsLog`.
6. Emit enriched `SnapshotRecord` objects to the pipeline.

### Core / Policy: `private/core/Get-SmsSnapshotStatus.ps1`

Pure function. No I/O, no vendor types, no module-scope reads. Accepts explicit `-Now` for deterministic testing.

```powershell
function Get-SmsSnapshotStatus {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [datetime]$Created,
        [datetime]$Now = (Get-Date).ToUniversalTime(),
        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,
        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30
    )
}
```

### Adapter: `private/adapters/Get-SmsHyperVSnapshot.ps1`

1. Call `Assert-SmsHyperVModule`.
2. If `$VMName` supplied: verify VM via `Hyper-V\Get-VM -Name $VMName -ErrorAction Stop` (re-throw clear message if missing), then `Hyper-V\Get-VMSnapshot -VMName $VMName`.
3. If `$VMName` omitted: fetch `Hyper-V\Get-VM`, then call `Hyper-V\Get-VMSnapshot -VM $vm` per VM.
4. Map each vendor `VMSnapshot` (`CreationTime`, `VMName`, `Name`, `Id`, `ParentSnapshotId`, `ParentSnapshotName`) via `New-SmsSnapshotRecord`.
5. Log `DEBUG` per raw snapshot via `Write-SmsLog`.

### Adapter: `private/adapters/Write-SmsLog.ps1`

- Appends `{0:o} [{1}] [{2}] {3}` lines to `02-AFrame/logs/snapshotmanager.log`.
- Creates `logs/` if missing.
- Wraps file writes in `try/catch` and emits `Write-Warning` on failure so logging never breaks caller execution.

## Error taxonomy (F01)

| Failure | Layer | Error behavior | User sees |
|---|---|---|---|
| `VMName` not found | Adapter (`Hyper-V\Get-VM`) | Terminating error | Clear message naming the missing VM |
| Hyper-V module unavailable | Adapter (`Assert-SmsHyperVModule`) | Terminating error | Guidance to install/enable Hyper-V tools |
| `ReadyToDeleteDays <= StaleDays` | Coordinator / Core | Terminating `ArgumentException` | Threshold rule explanation |
| Log write fails | Adapter (`Write-SmsLog`) | Swallowed + `Write-Warning` | Warning only; main flow unaffected |

## Verification gate

1. Pester unit tests in `02-AFrame/tests/Core.Policy.Tests.ps1`: `0d`, `6.99d`, `7d`, `29.99d`, `30d`, `60d`, mixed UTC/Local timestamps, invalid thresholds, managed/unmanaged name decoding.
2. Pester Coordinator tests in `02-AFrame/tests/Coordinator.Flow.Tests.ps1`: grouping/sorting, `-Status` filter, `INFO` log invocation, `Write-SmsLog` warning fallback.
3. Live check against `testsnapshotmgr` via `02-AFrame/Demo-AFrame.ps1`.
