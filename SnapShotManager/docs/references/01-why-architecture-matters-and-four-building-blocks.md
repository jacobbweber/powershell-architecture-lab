# 01 — Why Architecture Matters & The 4 Core Building Blocks

## Everyday Scenario & Why a Plain Script Hurts

Every infrastructure engineer and developer starts the exact same way: writing a **single top-to-bottom script** that connects to a system, loops through items, checks a few `if` conditions, and runs an action.

For example, suppose you write a single script `Clean-Snapshots.ps1` to delete VM snapshots older than 14 days unless they have a `keep` tag:

```powershell
# Clean-Snapshots.ps1 — Single linear script (API calls + rules + deletes mixed together)
$rawSnapshots = Invoke-RestMethod -Uri "https://vcenter.local/api/snapshots" -Headers $AuthHeader

foreach ($item in $rawSnapshots.value) {
    $ageDays = ((Get-Date) - [datetime]$item.created_at).Days
    if ($ageDays -gt 14 -and ($item.tags -notcontains 'keep')) {
        Invoke-RestMethod -Method Delete -Uri "https://vcenter.local/api/snapshots/$($item.id)" -Headers $AuthHeader
    }
}
```

### When Is a Plain Script Totally Fine?
If a script is **under ~50 lines, runs once as a throwaway task, and its rules won't keep evolving**, stop right there—a single linear script is the right tool. Do not add architecture where you don't need it.

### When Does a Plain Script Start Hurting?
The pain starts on **Day 2**, as soon as the script becomes real operational software that your team maintains:
1. **You cannot test your rules safely offline:** If a teammate adds a rule (*"Never delete snapshots on SQL cluster VMs during patching week"*), there is **no way to test that `if` logic without connecting to a live vCenter API** and risking real snapshot deletions.
2. **Changing the external tool breaks your rules:** Notice `$item.created_at` and `$item.tags` from the raw REST JSON are tangled directly inside your retention math. Switching from REST to VMware PowerCLI (`Get-Snapshot`) forces you to rewrite your business rules.
3. **Growing features turn into fragile 500-line loops:** Adding CSV reports, database logging, and a web UI on top of this single loop makes every edit dangerous.

---

## Visual Mental Models

**Software Architecture** simply means deciding up front **how to keep your pure rules separated from external system calls** so you can test rules offline in milliseconds and swap external APIs without breaking your logic.

Almost every clean script, background worker, or enterprise application is built from **4 fixed literal building blocks**:

| Fixed Term | Literal Job | What Causes It to Change |
| :--- | :--- | :--- |
| **1. `Data Model`** | Plain data structure (`class`, `[PSCustomObject]`, or C# `record`) holding field names and types only. Runs **zero** logic and makes **zero** external calls. | Changes only when the plain facts passed between parts of your app change. |
| **2. `Adapter`** | Thin functions or classes that talk to the outside world—REST APIs, PowerCLI, databases, files, Vault. Translates messy vendor data into your plain `Data Models`. | Changes when an external vendor API, SDK, or storage format changes. |
| **3. `Core / Policy`** | Pure in-memory functions (`if / else`, filtering, naming rules, math) operating strictly on `Data Models`. Contains **zero** API, database, file, or live clock calls. | Changes when your operational or business rules change. |
| **4. `Coordinator`** | Top-level workflow function that runs the steps in chronological order (`Load via Adapter -> Decide via Core / Policy -> Act via Adapter`). | Changes when the overall high-level step sequence changes. |

Here is how those 4 building blocks fit together in our default pattern (**A-Frame Architecture**, named after the shape of the letter **A**):

```text
                  Coordinator.ps1  (Invoke-SnapshotCleanup)
                      /                               \
                     v                                 v
               Adapters.ps1                        Policy.ps1
        (External API / File / DB)            (Pure Core / Policy Rules)
                     \                                 /
                      \------>   Models.ps1   <-------/
                             (Plain Data Models)
```

Notice the one rule that makes the whole thing work: **`Adapters.ps1` (left leg) and `Policy.ps1` (right leg) never call each other.** Only `Coordinator.ps1` talks to both, passing plain `Data Models` between them.

---

## How the Boundaries Differ

Look at our exact same `Clean-Snapshots.ps1` script reorganized into those 4 files:

```text
snapshot-cleaner/
├── Models.ps1        # 1. Data Model     (plain fields + types only)
├── Adapters.ps1      # 2. Adapter        (vCenter REST calls only; zero retention rules)
├── Policy.ps1        # 3. Core / Policy  (pure retention rules; zero REST calls)
└── Coordinator.ps1   # 4. Coordinator    (runs Adapter -> Core / Policy -> Adapter)
```

```powershell
# 1. Models.ps1 — DATA MODEL (Plain fields + types only; runs nothing)
class Snapshot {
    [string] $Id
    [string] $VmName
    [int]    $AgeDays
    [bool]   $HasKeepTag
}

# 2. Adapters.ps1 — ADAPTER (Talks to vCenter API & translates JSON into plain Snapshot Data Models)
function Get-VCenterSnapshots ([hashtable]$AuthHeader, [datetime]$NowUtc) {
    $raw = Invoke-RestMethod -Uri "https://vcenter.local/api/snapshots" -Headers $AuthHeader
    foreach ($item in $raw.value) {
        [Snapshot]@{
            Id         = $item.id
            VmName     = $item.vm_name
            AgeDays    = ($NowUtc - ([datetime]$item.created_at).ToUniversalTime()).Days
            HasKeepTag = ($item.tags -contains 'keep')
        }
    }
}

function Remove-VCenterSnapshot ([string]$SnapshotId, [hashtable]$AuthHeader) {
    Invoke-RestMethod -Method Delete -Uri "https://vcenter.local/api/snapshots/$SnapshotId" -Headers $AuthHeader
}

# 3. Policy.ps1 — CORE / POLICY (Pure in-memory rules; zero Invoke-RestMethod, zero live Get-Date!)
function Select-ExpiredSnapshots ([Snapshot[]]$Snapshots, [int]$MaxAgeDays = 14) {
    $Snapshots | Where-Object { $_.AgeDays -gt $MaxAgeDays -and -not $_.HasKeepTag }
}

# 4. Coordinator.ps1 — COORDINATOR (Wires the chronological sequence: Load -> Decide -> Act)
function Invoke-SnapshotCleanup ([hashtable]$AuthHeader) {
    $nowUtc       = (Get-Date).ToUniversalTime()
    $allSnapshots = @(Get-VCenterSnapshots -AuthHeader $AuthHeader -NowUtc $nowUtc)  # 1. Adapter (Load)
    $toDelete     = @(Select-ExpiredSnapshots -Snapshots $allSnapshots -MaxAgeDays 14) # 2. Core / Policy (Decide)

    foreach ($snap in $toDelete) {
        Remove-VCenterSnapshot -SnapshotId $snap.Id -AuthHeader $AuthHeader          # 3. Adapter (Act)
    }
}
```

Look at what you immediately gained:
- You can now test `Select-ExpiredSnapshots` (`Policy.ps1`) on any laptop in **2 milliseconds with 3 fake `[Snapshot]` objects in memory**—zero vCenter server, zero credentials, zero risk of deleting a real VM snapshot.
- If vCenter's REST API changes tomorrow (or you replace REST with PowerCLI `Get-Snapshot`), you edit **only `Adapters.ps1`**. `Policy.ps1` does not change a single line.

---

## Quick Takeaway & Related Notes

- **5-Second Anchor:** Separate **plain facts (`Data Model`)**, **outside I/O (`Adapter`)**, **pure in-memory decisions (`Core / Policy`)**, and **step sequencing (`Coordinator`)** whenever a script's rules need safe offline testing or long-term maintenance.
- **Reading Path:** **Previous:** [Chapter 00: From Idea to Architecture & Code](./00-from-idea-to-code.md) | **Next:** [Chapter 02: Separation of Concerns](./02-separation-of-concerns-ui-rules-data-and-apis.md) | **Index:** [Curriculum Reference Map](./README.md)

