# Backlog: SnapShotManager

## Feature map

One epic, three features. Features are ordered by risk: the read-only feature
comes first so we learn the real data shapes before we touch anything destructive.

| ID | Feature | Risk | Order | Why this order |
|---|---|---|---|---|
| F01 | List snapshots | Read-only | 1st | Teaches us the real data shapes (VM, snapshot, timestamps) with zero risk. |
| F02 | Create snapshot | Write | 2nd | First write path. Introduces the purpose-tag taxonomy, name encoding, and logging. |
| F03 | Delete snapshot | Irreversible | 3rd | Destructive. Requires deliberate, exact naming, chain safety, and active-snapshot protection. |

Cross-cutting concerns (owned by Core / Policy and shared Adapters):

- **Purpose tag & name encoding policy** — enforced at creation (`New-SmsSnapshotName`), decoded on list (`ConvertFrom-SmsSnapshotName`), verified before delete.
- **Lifecycle status classification** — `active` / `stale` / `ready-to-delete`, decided in Core (`Get-SmsSnapshotStatus`).
- **Structured logging** — every Coordinator writes `INFO`/`WARN` and every Hyper-V Adapter writes `DEBUG` to `02-AFrame/logs/snapshotmanager.log`.

---

## Use Cases (Lab Exercise Scenarios)

These use cases make the intent of the `01-Script` vs `02-AFrame` lab concrete: every operational DBA task maps directly to a Coordinator flow and a verifiable Core / Policy rule.

| ID | Actor & Goal | Feature | Coordinator Call | Core / Policy Rule Enforced | Expected Outcome |
|---|---|---|---|---|---|
| **UC-01** | Audit all snapshots across the Hyper-V host | F01 | `Get-SmsSnapshot` | `Get-SmsSnapshotStatus` + `ConvertFrom-SmsSnapshotName` | Returns all snapshots sorted/grouped by `VMName, Created` with `Status` (`active`, `stale`, `ready-to-delete`), `PurposeTag`, `DescriptionSlug`, `IsManaged`. |
| **UC-02** | Inspect snapshot hygiene for one VM (or filter stale/ready-to-delete items) | F01 | `Get-SmsSnapshot -VMName testsnapshotmgr -Status stale` | `Get-SmsSnapshotStatus` + VM existence guard in Adapter | Returns matching enriched records; missing VM throws a terminating error rather than empty output. |
| **UC-03** | Triage legacy or manually created Hyper-V checkpoints | F01 | `Get-SmsSnapshot` | `ConvertFrom-SmsSnapshotName` fallback | Non-conforming names (e.g. `Manual Checkpoint`) do not fail parsing; marked `IsManaged = $false`, `PurposeTag = 'unmanaged'`, still classified by age. |
| **UC-04** | Take a traceable pre-change snapshot | F02 | `New-SmsSnapshot -VMName testsnapshotmgr -PurposeTag patching -Description 'Pre-CU12 update'` | `Test-SmsCreatePolicy` + `New-SmsSnapshotName` | Encodes `patching__testsnapshotmgr__<UTC>Z__pre-cu12-update`, runs `Hyper-V\Checkpoint-VM`, logs `INFO`, emits enriched record. |
| **UC-05** | Prevent undocumented or off-taxonomy snapshots | F02 | `New-SmsSnapshot -PurposeTag 'ad-hoc' -Description 'tmp'` | `Test-SmsCreatePolicy` (`InvalidPurposeTag`, `InvalidDescription`, `DuplicateSnapshotName`) | Blocked in Core before Adapter runs; logs `WARN` and throws terminating error. |
| **UC-06** | Surface stale-snapshot clutter during creation without blocking urgent work | F02 | `New-SmsSnapshot` when VM has older stale snapshots | `Test-SmsCreatePolicy` advisory warning | Creation succeeds, emits `Write-Warning` + `WARN` log noting stale count (visibility without imposing a quota). |
| **UC-07** | Block accidental deletion (wildcards, active snapshots, parent chains) | F03 | `Remove-SmsSnapshot -SnapshotName '*'` or targeting an `active` or parent snapshot | `Test-SmsDeleteSafety` (`WildcardNotAllowed`, `ActiveSnapshotProtected`, `HasChildSnapshots`) | Blocked in Core before `Hyper-V\Remove-VMSnapshot` runs; logs `WARN` and throws. |
| **UC-08** | Deliberately clean up a stale snapshot or force-remove an active snapshot | F03 | `Remove-SmsSnapshot -VMName <vm> -SnapshotName <exact>` (with `-Force` if `active`) | `Test-SmsDeleteSafety` exact match + explicit override | Removes exact checkpoint via Adapter, logs `INFO` with `PreviousStatus` and `Forced`, emits `DeleteResult`. |

---

## Locked decisions

| Decision | Value | Locked |
|---|---|---|
| Staleness threshold | `7` days (`active` -> `stale`), global Core rule | 2026-12-07 |
| Ready-to-delete threshold | `30` days (`stale` -> `ready-to-delete`), global Core rule | 2026-12-07 |
| Approved purpose tags | `backup`, `patching`, `testing`, `migration`, `rollback`, `incident` (Core taxonomy) | 2026-12-07 |
| Encoded snapshot name format | `{PurposeTag}__{VMName}__{yyyyMMddHHmmss}Z__{DescriptionSlug}` (`__` delimiter, slug `<=40` chars) | 2026-12-07 |
| Duplicate snapshot name on create | Fail loudly — terminating error (`DuplicateSnapshotName`), no auto-discrimination | 2026-12-07 |
| Active snapshot deletion | Blocked in Core unless `-Force` (`-AllowActiveDelete`) is explicitly provided | 2026-12-07 |
| Parent snapshot with children | Blocked in Core (`HasChildSnapshots`); `-IncludeAllChildSnapshots` remains out of scope | 2026-12-07 |

---

## Shared error model (applies to all features)

- All Coordinators set `$ErrorActionPreference = 'Stop'` internally; terminating errors surface to the caller.
- Policy rejections log `WARN` with structured violation codes before throwing.
- Log levels: `ERROR`, `WARN`, `INFO`, `DEBUG`. Every log line includes UTC ISO-8601 timestamp, level, function, and message.
- Only public Coordinator functions (`Get-SmsSnapshot`, `New-SmsSnapshot`, `Remove-SmsSnapshot`) are exported by `SnapShotManager.psd1`.

---

## Verified environment facts (2026-12-07)

- Hyper-V module `2.0.0.0` present alongside `VMware.VimAutomation.Core` `13.3.0.24145081`. All Hyper-V Adapter calls MUST use module qualification (`Hyper-V\Get-VM`, `Hyper-V\Get-VMSnapshot`, `Hyper-V\Checkpoint-VM`, `Hyper-V\Remove-VMSnapshot`).
- VM `testsnapshotmgr` exists (`State: Off`), and current user belongs to `BUILTIN\Hyper-V Administrators`.
- `New-VMSnapshot` does **not** exist in this module version; creation uses `Hyper-V\Checkpoint-VM -Name <vm> -SnapshotName <name> -Passthru`.
- `Hyper-V\VMSnapshot` exposes **`CreationTime`** (`System.DateTime`), NOT `CreateTime`.
- `Hyper-V\Get-VMSnapshot -VMName` caches stale results in-process after `Checkpoint-VM` in PowerShell 7; Adapters read live snapshot state via CIM `Msvm_VirtualSystemSettingData` (`root\virtualization\v2`) and remove by `Hyper-V\Get-VMSnapshot -Id`.
- None of the Hyper-V snapshot cmdlets expose a `Description` or `Tag` parameter.
