# F03 Engineering Design: Delete Snapshot

Stage 4 artifact. Complete contract for `Remove-SmsSnapshot` (**Coordinator**), `Test-SmsDeleteSafety` (**Core / Policy**), and `Remove-SmsHyperVSnapshot` (**Adapter**).

## Locked decisions (from backlog & F03 overview)

- Wildcards (`*`, `?`, `[`, `` ` ``) are banned in `-SnapshotName`.
- Exact snapshot name match is mandatory.
- Deleting a parent snapshot that has child checkpoints is blocked (`HasChildSnapshots`); `-IncludeAllChildSnapshots` is out of scope.
- Deleting an `active` snapshot (`< 7` days old) is blocked unless `-Force` (`-AllowActiveDelete`) is explicitly passed.
- Coordinator declares `SupportsShouldProcess` with `ConfirmImpact = 'High'`.

## Verified environment facts (2026-12-07)

- `Hyper-V\Remove-VMSnapshot` accepts `-VMName <string> -Name <string> -Confirm:$false`.
- `VMSnapshot` exposes `Id`, `ParentSnapshotId`, and `ParentSnapshotName`, which `Get-SmsHyperVSnapshot` maps into plain `SnapshotRecord` fields so Core can inspect checkpoint chains without vendor types.

## Component Blueprint (A-Frame)

```mermaid
flowchart LR
    subgraph APP["APP: Coordinator"]
        coord["Remove-SmsSnapshot\nConfirmImpact = High\nRead -> Safety Gate -> Delete -> Log -> DeleteResult"]
    end

    subgraph CORE["CORE: Rules & Contracts"]
        dm["New-SmsSnapshotRecord\nData Model: SnapshotRecord (UTC)"]
        safety["Test-SmsDeleteSafety\nBans wildcards, exact match\nBlocks child chains\nBlocks active unless -Force"]
        status["Get-SmsSnapshotStatus\nLifecycle age check"]
    end

    subgraph INFRA["INFRA: Hyper-V & Log Adapters"]
        read["Get-SmsHyperVSnapshot\nHyper-V\\Get-VM + CIM read"]
        del["Remove-SmsHyperVSnapshot\nCIM GUID -> Get-VMSnapshot -Id\n-> Remove-VMSnapshot"]
        log["Write-SmsLog\nUTC INFO/WARN/DEBUG log\nWarns on I/O error"]
    end

    coord --> read
    coord --> safety
    coord --> del
    coord --> log
    safety --> status
    safety --> dm
    read -->|"maps CIM -> Data Model"| dm
```

## Data contracts (Core / Policy & Coordinator)

### `SnapShotManager.DeleteSafetyResult` (returned by `Test-SmsDeleteSafety`)

| Field | Type | Notes |
|---|---|---|
| `Allowed` | `[bool]` | `$true` only when `Violations.Count -eq 0` |
| `TargetSnapshot` | `[object]` | Matched `SnapshotRecord` (or `$null`) |
| `Status` | `[string]` | Target lifecycle status (`active`, `stale`, `ready-to-delete`, or `''`) |
| `Violations` | `[object[]]` | Array of `{ Code; Message }` objects |
| `Warnings` | `[string[]]` | Non-blocking warnings (e.g., `-Force` active deletion notice) |

### `SnapShotManager.DeleteResult` (emitted by `Remove-SmsSnapshot`)

| Field | Type | Notes |
|---|---|---|
| `VMName` | `[string]` | Target VM name |
| `SnapshotName` | `[string]` | Exact removed snapshot name |
| `Removed` | `[bool]` | `$true` when Adapter completed removal |
| `PreviousStatus` | `[string]` | Lifecycle status prior to removal |
| `Forced` | `[bool]` | Whether `-Force` was used |

## File plan (implemented paths in `02-AFrame/`)

```text
02-AFrame/
├── public/
│   └── Remove-SmsSnapshot.ps1
├── private/
│   ├── core/
│   │   ├── Get-SmsSnapshotStatus.ps1
│   │   └── Test-SmsDeleteSafety.ps1
│   └── adapters/
│       ├── Assert-SmsHyperVModule.ps1
│       ├── Get-SmsHyperVSnapshot.ps1
│       ├── Remove-SmsHyperVSnapshot.ps1
│       └── Write-SmsLog.ps1
```

## Function contracts

### Core / Policy: `private/core/Test-SmsDeleteSafety.ps1`

Pure function. Check order:
1. `MissingVMName` if `$VMName` is blank.
2. `MissingSnapshotName` if `$SnapshotName` is blank.
3. `WildcardNotAllowed` if `$SnapshotName -match '[\*\?\[\]`]'` (evaluated even if `$ExistingSnapshots` is empty).
4. Lookup exact name match in `$ExistingSnapshots` (`$_.Name -eq $SnapshotName`). If absent -> `SnapshotNotFound`.
5. Compute `$status` via `Get-SmsSnapshotStatus`.
6. Scan `$ExistingSnapshots` for any child referencing `ParentSnapshotName -eq $target.Name` or `ParentSnapshotId -eq $target.Id`. If found -> `HasChildSnapshots`.
7. If `$status -eq 'active'`:
   - Without `-AllowActiveDelete`: add `ActiveSnapshotProtected` violation citing age, threshold, and `-Force`.
   - With `-AllowActiveDelete`: add advisory warning recording deliberate `-Force` removal.

### Coordinator: `public/Remove-SmsSnapshot.ps1`

1. Enforce `$ErrorActionPreference = 'Stop'`.
2. Read `$existing = @(Get-SmsHyperVSnapshot -VMName $VMName)` via Adapter.
3. Call Core `Test-SmsDeleteSafety -AllowActiveDelete:$Force`.
4. If `-not $safety.Allowed`: log `WARN` and throw combined violation text.
5. Emit/log any advisory warnings.
6. Under `$PSCmdlet.ShouldProcess("$VMName/$SnapshotName", 'Remove Hyper-V snapshot')`:
   - Call Adapter `Remove-SmsHyperVSnapshot -VMName $VMName -SnapshotName $SnapshotName`.
   - Log `INFO` with VM, snapshot name, `PreviousStatus`, and `Forced`.
   - Emit `SnapShotManager.DeleteResult`.

### Adapter: `private/adapters/Remove-SmsHyperVSnapshot.ps1`

1. Call `Assert-SmsHyperVModule`.
2. Execute `Hyper-V\Remove-VMSnapshot -VMName $VMName -Name $SnapshotName -Confirm:$false -ErrorAction Stop`.
3. Log `DEBUG`.

## Error taxonomy (F03)

| Failure | Layer | Code / Mechanism | User sees |
|---|---|---|---|
| VM missing | Adapter (`Get-SmsHyperVSnapshot`) | Terminating error | Clear message naming missing VM |
| Wildcard in name | Core (`Test-SmsDeleteSafety`) | `[WildcardNotAllowed]` | Exact naming requirement |
| Snapshot absent | Core (`Test-SmsDeleteSafety`) | `[SnapshotNotFound]` | Exact missing name and VM |
| Child checkpoint exists | Core (`Test-SmsDeleteSafety`) | `[HasChildSnapshots]` | Child names blocking removal |
| Active snapshot without `-Force` | Core (`Test-SmsDeleteSafety`) | `[ActiveSnapshotProtected]` | Age, threshold, and `-Force` instruction |
| Hyper-V delete failure | Adapter (`Remove-SmsHyperVSnapshot`) | Terminating error | Underlying Hyper-V error |

## Verification gate

1. Pester unit tests (`Core.Policy.Tests.ps1`): stale/ready-to-delete allowed, active blocked without `-AllowActiveDelete`, active allowed with `-AllowActiveDelete`, wildcards rejected on empty lists, missing snapshot rejected, parent-child chain blocked by name and by ID.
2. Pester Coordinator tests (`Coordinator.Flow.Tests.ps1`): wildcard/active blocked before Adapter runs, `-Force` removal succeeds, stale removal succeeds without `-Force`, `-WhatIf` honored, `INFO`/`WARN` logging verified.
3. Live check against `testsnapshotmgr` via `02-AFrame/Demo-AFrame.ps1`.
