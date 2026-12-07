# F02 Engineering Design: Create Snapshot

Stage 4 artifact. Complete contract for `New-SmsSnapshot` (**Coordinator**), `New-SmsSnapshotName` / `Test-SmsCreatePolicy` (**Core / Policy**), and `New-SmsHyperVSnapshot` (**Adapter**).

## Locked decisions (from backlog & F02 overview)

- Approved PurposeTag taxonomy (Core-owned): `backup`, `patching`, `testing`, `migration`, `rollback`, `incident`.
- Encoded snapshot name contract: `{PurposeTag}__{VMName}__{yyyyMMddHHmmss}Z__{DescriptionSlug}`.
- Duplicate snapshot names fail loudly (`DuplicateSnapshotName`); no silent suffixes.
- Stale snapshots on the target VM produce a non-blocking advisory warning (visibility without quota blocking).

## Verified environment facts (2026-12-07)

- `Hyper-V\Checkpoint-VM` accepts `-Name <VMName> -SnapshotName <string> -Passthru`.
- Returned `VMSnapshot` object exposes `CreationTime` (`System.DateTime`), `VMName`, `Name`, `Id`, `ParentSnapshotId`, `ParentSnapshotName`.
- `Checkpoint-VM` has no native `Description` or `Tag` parameter.

## Component Blueprint (A-Frame)

```mermaid
flowchart LR
    subgraph APP["APP: Coordinator"]
        coord["New-SmsSnapshot\nSupportsShouldProcess\nRead -> Policy -> Checkpoint -> Enrich -> Log"]
    end

    subgraph CORE["CORE: Rules & Contracts"]
        dm["New-SmsSnapshotRecord\nData Model + Enrich helper"]
        policy["Test-SmsCreatePolicy\nValidates VM, tag, description\nBlocks duplicates, warns on stale"]
        naming["New-SmsSnapshotName\nEncodes {tag}__{vm}__{utc}Z__{slug}"]
        status["Get-SmsSnapshotStatus\nChecks existing stale snapshots"]
    end

    subgraph INFRA["INFRA: Hyper-V & Log Adapters"]
        read["Get-SmsHyperVSnapshot\nValidates VM + reads CIM snapshots"]
        create["New-SmsHyperVSnapshot\nCheckpoint-VM -Passthru\nMaps vendor -> SnapshotRecord"]
        log["Write-SmsLog\nUTC INFO/WARN/DEBUG log\nWarns on I/O error"]
    end

    coord --> read
    coord --> policy
    coord --> create
    coord --> dm
    coord --> log
    policy --> naming
    policy --> status
    read -->|"maps CIM -> Data Model"| dm
    create -->|"maps vendor -> Data Model"| dm
```

## Data contracts (Core / Policy & Data Model)

### Approved PurposeTag taxonomy (`Get-SmsAllowedPurposeTags`)

| Tag | Intended DBA Use |
|---|---|
| `backup` | Routine pre-maintenance or point-in-time safety backup |
| `patching` | OS, SQL Server, or cumulative update checkpoint |
| `testing` | Temporary test or verification baseline |
| `migration` | Host, storage, or schema migration checkpoint |
| `rollback` | Explicit pre-change rollback anchor |
| `incident` | Live troubleshooting or forensic state capture |

### Name encoding rules (`New-SmsSnapshotName`)

1. `VMName`: trimmed, non-empty, cannot contain `'__'` (reserved field delimiter) or wildcard characters `[\*\?\[\]`]`.
2. `PurposeTag`: trimmed, lowercased, must belong to `Get-SmsAllowedPurposeTags`.
3. `Description`: trimmed, length `5..120`, no ASCII control characters `[\x00-\x1F]`.
4. `DescriptionSlug`: lowercased description with `[^a-z0-9]+` collapsed to `'-'`, trimmed of leading/trailing `'-'`, truncated to `40` characters and re-trimmed of trailing `'-'`. Must be non-empty.
5. Output string: `"{0}__{1}__{2}Z__{3}" -f $PurposeTag, $VMName, $Timestamp.ToUniversalTime().ToString('yyyyMMddHHmmss'), $DescriptionSlug`.

### `SnapShotManager.CreatePolicyResult` (returned by `Test-SmsCreatePolicy`)

| Field | Type | Notes |
|---|---|---|
| `Allowed` | `[bool]` | `$true` only when `Violations.Count -eq 0` |
| `SnapshotName` | `[string]` | Encoded name when inputs are valid, else `''` |
| `PurposeTag` | `[string]` | Normalized tag |
| `Description` | `[string]` | Trimmed description |
| `Violations` | `[object[]]` | Array of `{ Code; Message }` objects |
| `Warnings` | `[string[]]` | Non-blocking advisory messages (e.g., stale snapshot count) |

## File plan (implemented paths in `02-AFrame/`)

```text
02-AFrame/
├── public/
│   └── New-SmsSnapshot.ps1
├── private/
│   ├── core/
│   │   ├── New-SmsSnapshotRecord.ps1
│   │   ├── Get-SmsSnapshotStatus.ps1
│   │   ├── New-SmsSnapshotName.ps1
│   │   ├── ConvertFrom-SmsSnapshotName.ps1
│   │   └── Test-SmsCreatePolicy.ps1
│   └── adapters/
│       ├── Assert-SmsHyperVModule.ps1
│       ├── Get-SmsHyperVSnapshot.ps1
│       ├── New-SmsHyperVSnapshot.ps1
│       └── Write-SmsLog.ps1
```

## Function contracts

### Coordinator: `public/New-SmsSnapshot.ps1`

```powershell
function New-SmsSnapshot {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$VMName,

        [Parameter(Mandatory, Position = 1)]
        [string]$PurposeTag,

        [Parameter(Mandatory, Position = 2)]
        [string]$Description,

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30
    )
}
```

Design note: `-PurposeTag` intentionally avoids `[ValidateSet(...)]` in the Coordinator so Core / Policy (`New-SmsSnapshotName.ps1`) remains the single source of truth for approved tags and can report structured `[InvalidPurposeTag]` violations testable without the Coordinator.

Flow:
1. Enforce `$ErrorActionPreference = 'Stop'`.
2. Call Adapter `Get-SmsHyperVSnapshot -VMName $VMName` (also validates VM existence before policy evaluation).
3. Evaluate Core / Policy `Test-SmsCreatePolicy`.
4. If `-not $decision.Allowed`: log `WARN` with structured codes and throw terminating error.
5. For any advisory `Warnings`: log `WARN` and emit `Write-Warning`.
6. Under `$PSCmdlet.ShouldProcess`: call Adapter `New-SmsHyperVSnapshot`, enrich record via Core `ConvertTo-SmsEnrichedSnapshotRecord`, log `INFO`, and emit `SnapshotRecord` to pipeline.

### Adapter: `private/adapters/New-SmsHyperVSnapshot.ps1`

1. Call `Assert-SmsHyperVModule`.
2. Call `Hyper-V\Checkpoint-VM -Name $VMName -SnapshotName $SnapshotName -Passthru -ErrorAction Stop` (with `Get-VMSnapshot` fallback if `-Passthru` returns `$null`).
3. Log `DEBUG` and return plain `SnapshotRecord` mapped from `CreationTime`.

## Error taxonomy (F02)

| Failure | Layer | Code / Mechanism | User sees |
|---|---|---|---|
| VM missing | Adapter (`Get-SmsHyperVSnapshot`) | Terminating error | Clear message naming missing VM |
| Blank or invalid `VMName` | Core (`Test-SmsCreatePolicy`) | `[MissingVMName]` / `[InvalidVMName]` | Exact rule failure |
| Unapproved `PurposeTag` | Core (`Test-SmsCreatePolicy`) | `[InvalidPurposeTag]` | List of approved tags |
| Invalid `Description` | Core (`Test-SmsCreatePolicy`) | `[InvalidDescription]` | Length/character requirements |
| Duplicate snapshot name | Core (`Test-SmsCreatePolicy`) | `[DuplicateSnapshotName]` | Collision error; nothing created |
| Hyper-V checkpoint failure | Adapter (`New-SmsHyperVSnapshot`) | Terminating error | Underlying Hyper-V error |

## Verification gate

1. Pester unit tests (`Core.Policy.Tests.ps1`): tag taxonomy, slug generation/truncation, `__` delimiter ban, duplicate blocking, stale advisory warning.
2. Pester Coordinator tests (`Coordinator.Flow.Tests.ps1`): invalid tag blocked without Adapter write, duplicate blocked without Adapter write, `-WhatIf` honored, `INFO`/`WARN` logging verified.
3. Live check against `testsnapshotmgr` via `02-AFrame/Demo-AFrame.ps1`.
