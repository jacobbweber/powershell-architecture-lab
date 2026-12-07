
# Product: SnapShotManager

## Goal

Build a simple PowerShell tool to create, list, and delete Hyper-V VM snapshots. It is a practice project for learning A-Frame PowerShell module structure.

## Problem

DBAs take VM snapshots during the week for backups, testing, and updates. Managing them by hand causes three problems:

- **Poor visibility:** No clear link between a VM and its snapshot, or why it exists.
- **Accidental deletion:** Unclear names lead to deleting the wrong snapshot and losing data.
- **Wasted storage:** Old snapshots are forgotten and consume disk space.

## In scope

- Create, list, and delete Hyper-V snapshots via simple commands or a menu.
- Require a description and a purpose tag on every new snapshot.
- Track snapshot status: active, stale, or ready to delete.

## Out of scope

- Non-Hyper-V platforms (VMware, cloud).
- Automated scheduling and retention policies.
- A graphical user interface.

## Success measures

- Every snapshot can be traced to its VM and purpose.
- Stale snapshots are visible without manual inspection.
- Deleting a snapshot requires a deliberate, named action.
