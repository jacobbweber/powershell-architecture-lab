# 04 — Tactical Design: Splitting Core Into Focused Policy Functions

## Everyday Scenario & Why a Plain Script Hurts

Chapters `01`–`03` separated **`Adapters`** (outside I/O) from **`Core / Policy`** (pure rules) using plain **`Data Models`**. Now let's zoom *inside* `Policy.ps1` (`Core / Policy`).

On **Week 1**, your snapshot rule is 5 lines (`$_.AgeDays -gt 14 -and -not $_.HasKeepTag`). **Keep it as one single function!** Splitting 5 lines of code into four tiny files "just in case" adds clutter with zero benefit.

By **Month 3**, however, four completely different operational rules have landed on your desk:
1. **Tier Retention Policy:** `Dev` snapshots expire after `3` days; `Prod` snapshots expire after `14` days.
2. **Tag Exemption Policy:** Skip any snapshot tagged `keep` or `legal-hold`.
3. **Maintenance Window Policy:** Never delete `Prod` database snapshots during the Friday `22:00–05:00` backup window.
4. **Blast-Radius Cap Policy:** Delete at most `25` snapshots per hourly run so storage queues never saturate.

**Why one giant `Core / Policy` function hurts:**
When all four rules sit tangled inside one 250-line nested `if / else` loop, changing the Friday backup window risks introducing a bug into the `Dev` vs. `Prod` retention day math, and unit-testing one rule forces you to set up test data for all four rules at once.

---

## Visual Mental Models

While **Architecture** organizes the whole codebase (`Coordinator`, `Adapters`, `Core / Policy`), **Tactical Design** is how you organize functions *inside* one layer.

To decide whether `Policy.ps1` should be 1 function or 4 focused functions, ask **one question**:

> **"Which rules here change for independent reasons?"**

- Tier retention changes when storage capacity policies change.
- Tag exemptions change when compliance/legal teams add a protected tag.
- Blackout windows change when DBA backup schedules shift.
- Blast-radius caps change when SAN array throughput limits change.

Four independent reasons to change = **four focused functions inside `Core / Policy`**, passing plain **`Data Models`** down a clean pipeline:

```text
Inside Policy.ps1 (Core / Policy — still 100% pure, zero external I/O!):

  Snapshot[] (Input Data Model)
        │
        v
┌───────────────────────────────────┐
│ 1. Test-SnapshotPastRetention     │  <-- Rule: 3 days (Dev) vs. 14 days (Prod)
└───────────────────────────────────┘
        │
        v
┌───────────────────────────────────┐
│ 2. Test-SnapshotExemptByTag       │  <-- Rule: 'keep' or 'legal-hold' tags
└───────────────────────────────────┘
        │
        v
┌───────────────────────────────────┐
│ 3. Test-InAllowedDeletionWindow   │  <-- Rule: DBA backup blackout check
└───────────────────────────────────┘
        │
        v
┌───────────────────────────────────┐
│ 4. Select-CappedSnapshotBatch     │  <-- Rule: Take oldest N up to MaxPerRun (25)
└───────────────────────────────────┘
        │
        v
  Snapshot[] (Approved batch returned to Coordinator)
```

```powershell
# Policy.ps1 — CORE / POLICY (Focused pure helpers composed cleanly)

function Get-RetentionLimitDays ([string]$Environment) {
    if ($Environment -eq 'Prod') { return 14 }
    return 3
}

function Test-SnapshotExemptByTag ([string[]]$Tags) {
    return ($Tags -contains 'keep') -or ($Tags -contains 'legal-hold')
}

function Select-ApprovedSnapshotsForDeletion {
    param(
        [Snapshot[]]$Snapshots,
        [int]$MaxDeletionsPerRun = 25
    )

    $eligible = foreach ($snap in $Snapshots) {
        $maxAge = Get-RetentionLimitDays -Environment $snap.Environment
        if ($snap.AgeDays -gt $maxAge -and -not (Test-SnapshotExemptByTag -Tags $snap.Tags)) {
            $snap
        }
    }

    return @($eligible | Sort-Object AgeDays -Descending | Select-Object -First $MaxDeletionsPerRun)
}
```

---

## How the Boundaries Differ

| Approach Inside `Core / Policy` | What It Looks Like | When It Helps vs. Hurts |
| :--- | :--- | :--- |
| **Premature Splitting** *(Too Early)* | Creating 6 files and helper classes on Day 1 for a single 10-line `if` check | **Hurts:** Forces readers to jump across 6 files to understand one simple rule |
| **Giant Monolith Function** *(Too Late)* | One 300-line function mixing retention math, timezone windows, regex parsing, and batch caps | **Hurts:** Editing timezone math breaks batch capping; unit tests require dozens of combinations |
| **Split by Independent Reason to Change** *(Right-Sized)* | Start as 1 function; extract a pure helper function each time a **separately changing rule** arrives | **Helps:** Each rule can be read in 10 lines and unit-tested in isolation with zero mocks |

---

## Quick Takeaway & Related Notes

- **5-Second Anchor:** Start `Core / Policy` as **one simple function**, and split out focused helper functions **only when rules change for independent reasons**—keeping plain **`Data Models`** flowing in and out.
- **Reading Path:** **Previous:** [Chapter 03: Solid Boundaries vs. Leaky Seams](./03-solid-boundaries-vs-leaky-seams.md) | **Next:** [Chapter 05: Codebase Architectures (A-Frame vs. Hexagonal)](./05-codebase-architectures-a-frame-vs-hexagonal.md) | **Index:** [Curriculum Reference Map](./README.md)

