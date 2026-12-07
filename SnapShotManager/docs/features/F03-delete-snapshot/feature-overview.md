# F03: Delete Snapshot

## Summary

As the DBA, I want to delete a snapshot only through a deliberate, named
action protected by Core / Policy safety gates, so I never lose rollback points
to wildcards, mistaken deletion of fresh checkpoints, or broken checkpoint chains.

## User story

> As the DBA, I delete a snapshot by naming it exactly; Core / Policy refuses
> wildcards, blocks deletion of active snapshots unless I pass `-Force`, blocks
> deleting parent snapshots with dependent children, and logs every removal.

## Acceptance criteria (Given / When / Then)

| # | Given | When | Then |
|---|---|---|---|
| 1 | A `stale` or `ready-to-delete` snapshot exists with an exact name | I delete by exact name | Snapshot is removed; `INFO` log written; `DeleteResult` emitted |
| 2 | I pass a wildcard (`*`, `?`, `[`, `` ` ``) in `-SnapshotName` | I attempt deletion | Terminating error `[WildcardNotAllowed]` before Adapter runs |
| 3 | The named snapshot does not exist on the VM | I attempt deletion | Terminating error `[SnapshotNotFound]`; nothing removed |
| 4 | The target snapshot has dependent child checkpoints (`ParentSnapshotName` / `ParentSnapshotId`) | I attempt deletion | Terminating error `[HasChildSnapshots]`; parent-child chain stays untouched |
| 5 | The target snapshot status is `active` (`< 7` days old) and `-Force` is NOT passed | I attempt deletion | Terminating error `[ActiveSnapshotProtected]`; rollback point preserved |
| 6 | The target snapshot status is `active` and `-Force` IS passed | I attempt deletion | Warning logged + `Write-Warning`, snapshot removed, `INFO` log records `Forced=True` |

## Safety rules (Core / Policy)

Product.md states: *"Deleting a snapshot requires a deliberate, named action."*
All four safety gates live in **Core / Policy** (`Test-SmsDeleteSafety.ps1`) so
they are 100% unit-testable without Hyper-V:

1. **Wildcard ban (`WildcardNotAllowed`)** — evaluated before existence checks so wildcard attempts always fail with the policy reason.
2. **Exact match required (`SnapshotNotFound`)** — no partial or fuzzy matching.
3. **Checkpoint chain protection (`HasChildSnapshots`)** — blocks deleting any snapshot that another snapshot references as its parent.
4. **Active-snapshot protection (`ActiveSnapshotProtected`)** — fresh (`active`) snapshots require explicit `-Force` (`-AllowActiveDelete`); `stale` and `ready-to-delete` snapshots can be removed cleanly without `-Force`.

## Out of scope for F03

- `Hyper-V\Remove-VMSnapshot -IncludeAllChildSnapshots` (recursive chain deletion).
- Snapshot restore/apply operations (out of product scope).

## Layer mapping (A-Frame)

| Role | Responsibility |
|---|---|
| **Coordinator** (`public/Remove-SmsSnapshot.ps1`) | Accept `-VMName`, `-SnapshotName`, `-Force`; `ConfirmImpact = 'High'`; coordinate read -> safety gate -> delete -> log |
| **Core / Policy** (`private/core/Test-SmsDeleteSafety.ps1`) | Evaluate wildcard ban, existence, child chain check, and active protection — pure |
| **Adapter** (`private/adapters/Remove-SmsHyperVSnapshot.ps1`, `Write-SmsLog.ps1`) | Call `Hyper-V\Remove-VMSnapshot -Confirm:$false` after Coordinator approval; write `DEBUG`/`INFO`/`WARN` logs |

## Stage 4: Engineering design

Locked — see `engineering-design.md` in this folder.
