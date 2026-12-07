# F02: Create Snapshot

## Summary

As the DBA, I want to create a snapshot that requires an approved purpose tag and
a meaningful description, enforced by Core / Policy, so every snapshot is traceable
to its VM and why it exists.

## The purpose-tag design decision (locked)

**Verified 2026-12-07:** In Hyper-V module `2.0.0.0` on this machine:

- `New-VMSnapshot` does **not exist**.
- `Hyper-V\Checkpoint-VM` exists but has **no Description or Tag parameter** — only
  `Name`, `SnapshotName`, `AsJob`, `Passthru`, `WhatIf`, `Confirm`.
- `Hyper-V\Get-VMSnapshot` also has no Description/Tag parameter.

**Consequence & locked design:**

- The Coordinator (`New-SmsSnapshot`) accepts `-PurposeTag` and `-Description` as
  explicit parameters.
- Core / Policy enforces an approved tag taxonomy (`backup`, `patching`, `testing`,
  `migration`, `rollback`, `incident`) and description length (`5..120` chars), then
  **encodes** them into a standardized snapshot name:
  `{PurposeTag}__{VMName}__{yyyyMMddHHmmss}Z__{DescriptionSlug}` (slug max 40 chars).
- `Get-SmsSnapshot` decodes those fields back into the Data Model (`PurposeTag`,
  `DescriptionSlug`, `IsManaged`).

## User story

> As the DBA, I create a snapshot by giving it a purpose tag and a description; the
> tool enforces the naming policy, blocks duplicates, warns on stale clutter,
> creates the checkpoint, and logs the event.

## Acceptance criteria (Given / When / Then)

| # | Given | When | Then |
|---|---|---|---|
| 1 | A valid VM, approved purpose tag, and description (`5..120` chars) | I create a snapshot | A checkpoint exists with the encoded name; enriched Data Model returned; `INFO` log written |
| 2 | Purpose tag is missing, blank, or outside the approved taxonomy | I attempt creation | Terminating error `[InvalidPurposeTag]` before Adapter runs; `WARN` logged |
| 3 | Description is blank, `< 5` chars, `> 120` chars, or has no alphanumeric characters | I attempt creation | Terminating error `[InvalidDescription]` before Adapter runs; `WARN` logged |
| 4 | VM does not exist | I attempt creation | Terminating error surfaced from Adapter with clear VM name context |
| 5 | A snapshot with the same encoded name already exists on the VM | I attempt creation | Terminating error `[DuplicateSnapshotName]`; no duplicate created |
| 6 | The VM already has `stale` or `ready-to-delete` snapshots | I create a new snapshot | Creation proceeds, plus `Write-Warning` and `WARN` log surface stale count |
| 7 | Creation succeeds | It is logged | `INFO` log includes VM, encoded snapshot name, purpose tag, description, and UTC timestamp |

## Out of scope for F02

- Scheduling/automation (explicitly out of product scope).
- Quota limits blocking creation based on snapshot count (advisory stale warning only).

## Layer mapping (A-Frame)

| Role | Responsibility |
|---|---|
| **Coordinator** (`public/New-SmsSnapshot.ps1`) | Accept `-VMName`, `-PurposeTag`, `-Description`; support `-WhatIf`/`-Confirm`; coordinate read -> policy -> write -> log |
| **Core / Policy** (`private/core/New-SmsSnapshotName.ps1`, `Test-SmsCreatePolicy.ps1`) | Enforce tag taxonomy, description bounds, name encoding, duplicate check, and stale-clutter warning |
| **Adapter** (`private/adapters/Get-SmsHyperVSnapshot.ps1`, `New-SmsHyperVSnapshot.ps1`, `Write-SmsLog.ps1`) | Read existing checkpoints, call `Hyper-V\Checkpoint-VM -Passthru`, translate to `SnapshotRecord`, write logs |

## Stage 4: Engineering design

Locked — see `engineering-design.md` in this folder.
