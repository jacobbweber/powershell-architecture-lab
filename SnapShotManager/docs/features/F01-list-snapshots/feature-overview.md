# F01: List Snapshots

## Summary

As the DBA (me), I want to list snapshots per VM — with VM name, snapshot name,
creation time, size, and a computed status (active / stale / ready-to-delete) —
so I can see what exists and why without inspecting Hyper-V by hand.

## User story

> As the DBA, I run a list command and immediately see every snapshot, which VM
> it belongs to, when it was taken, and whether policy says it is stale.

## Acceptance criteria (Given / When / Then)

| # | Given | When | Then |
|---|---|---|---|
| 1 | A VM with snapshots exists | I list snapshots for that VM | Each snapshot shows VM name, snapshot name, created time, and status |
| 2 | No VM name is given | I list all snapshots | Results are grouped by VM |
| 3 | A snapshot is older than the staleness threshold (Core rule) | It is listed | Its status is `stale`, not just a raw timestamp |
| 4 | The VM does not exist | I list its snapshots | A terminating error surfaces with a clear message; nothing is silently empty |
| 5 | Any list runs | It completes | An INFO log line is written to the log file |

## Out of scope for F01

- Sorting/filtering beyond VM grouping (defer until we see the real data shapes).
- Any write operation.

## Layer mapping (A-Frame)

| Layer | Responsibility |
|---|---|
| Public | Accept VM name (optional), format output |
| Core | Status classification rules (active/stale/ready-to-delete) — pure, testable |
| Adapters | Call `Get-VMSnapshot` / `Get-VM`, translate vendor objects to plain records |

## Resolved decisions

- **Staleness threshold:** 7 days, one global rule in Core (not per-tag). Decided 2026-12-07.
- **Purpose-tag decoding in list:** deferred — list shows the raw snapshot name; decoding is an F02/F03 concern once the name format is locked.

## Stage 4: Engineering design

Locked — see `engineering-design.md` in this folder.