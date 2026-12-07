# 02 — Separation of Concerns: Keeping UI, Rules, Data & APIs Apart

## Everyday Scenario & Why a Plain Script Hurts

Continuing from [Chapter 01: Why Architecture Matters & 4 Building Blocks](./01-why-architecture-matters-and-four-building-blocks.md): suppose your team loves the VM Snapshot Cleaner so much that it grows into a shared operational tool with four distinct jobs:
1. **Screen / CLI (`UI / Entrypoint`):** Parameters, interactive prompts (`Read-Host`), or a web dashboard button that triggers a cleanup run and formats a color-coded table for humans.
2. **Rules (`Core / Policy`):** Snapshots older than 14 days without a `keep` tag are eligible, capped at 20 deletions per run.
3. **Saved History (`Data Storage Adapter`):** Reading and writing an audit history table in PostgreSQL (or a local `.csv` log) so operators know what was deleted last week.
4. **Outside Services (`External API Adapter`):** Calling vCenter to list/delete snapshots and posting a summary to a Microsoft Teams webhook.

In a rushed **all-in-one function**, all four jobs get stirred together in 180 lines: it runs `Read-Host` mid-function, executes SQL queries right next to retention math, calls `Invoke-RestMethod` against vCenter and Teams inside the `if` block, and prints `Write-Host -ForegroundColor Green` everywhere:

```text
[ Read-Host / HTML UI  +  SQL Audit Query  +  Retention Rules  +  vCenter & Teams APIs ]
                         (All mixed inside one giant function)
```

**Why it hurts on Day 2:**
Those four concerns change at **four different speeds, for four completely unrelated reasons**:
- Running the tool unattended from a scheduled job hangs forever because `Read-Host` (`UI`) was buried inside a backend function.
- Moving audit history from `.csv` to PostgreSQL (`Data Storage Adapter`) forces you to edit the same function that deletes vCenter snapshots.
- Microsoft Teams changing its webhook JSON schema (`External API Adapter`) risks breaking your snapshot retention rules (`Core / Policy`).

---

## Visual Mental Models

**Separation of Concerns** means grouping code by **which kind of change it owns**, so UI/CLI presentation, pure rules, data storage, and third-party APIs live in separate files and only meet through a **`Coordinator`**:

```text
                  [ UI / CLI ENTRYPOINT ]
          (CLI parameters, Read-Host, Blazor page)
                            │
                            │  1. Plain request ("Run cleanup for Cluster-A")
                            v
                     [ COORDINATOR ]               <-- Sequences steps; owns zero SQL, HTTP, or UI formatting
                    /       │       \
        2. Load    /        │        \  3. Evaluate rules (Plain Data Models in -> Decisions out)
        history   /         │         \
                 v          │          v
    [ DATA STORAGE ADAPTER ]│    [ CORE / POLICY ] <-- Pure retention & cap rules
      (PostgreSQL / CSV)    │    (Zero SQL, zero HTTP, zero Write-Host / Read-Host!)
                            │
                            │  4. Delete snapshots & post Teams summary
                            v
               [ EXTERNAL API ADAPTERS ]
              (vCenter PowerCLI, Teams HTTP)
```

Notice what this layout enforces using our **4 fixed terms**:
- **`UI / CLI Entrypoint`** sits *above* the `Coordinator`: it gathers user input or renders screens, hands plain parameters to the `Coordinator`, and displays the returned `Data Model`.
- **`Data Storage Adapter`** and **`External API Adapters`** are both **`Adapters`** (left leg of the A-Frame), separated from each other because database schemas change independently from vCenter or Teams APIs.
- **`Core / Policy`** (right leg of the A-Frame) never touches `Read-Host`, `Write-Host`, SQL queries, or `Invoke-RestMethod`.

---

## How the Boundaries Differ

Use this table as a quick audit whenever you aren't sure where a line of PowerShell or C# belongs:

| Concern | Role in Our 4 Fixed Terms | What Changes It | Red Flag (Another Concern Leaked In!) |
| :--- | :--- | :--- | :--- |
| **UI / CLI Presentation** | Sits *above* `Coordinator` (Host / Entrypoint) | Changing CLI flags, switching from console colors to a web page, or scheduling unattended runs | Running `Read-Host` or formatting HTML/console colors inside an `Adapter` or `Core / Policy` |
| **Business / Ops Rules** | **`Core / Policy`** | Changing retention days, tag exemptions, naming prefixes, or safety caps | Seeing `Invoke-RestMethod`, `Get-VM`, SQL queries, or `Export-Csv` inside `Policy.ps1` |
| **Data Persistence** | **`Adapter`** *(Storage)* | Changing CSV columns, SQL table names, or moving from JSON files to PostgreSQL | Embedding business `if/else` retention rules inside a storage write function |
| **Third-Party Integrations** | **`Adapter`** *(External API)* | Vendor changing REST endpoints, auth tokens, PowerCLI cmdlets, or webhook payloads | Letting raw vendor SDK types or HTTP status codes leak into `Core / Policy` or `UI` |

```powershell
# Clean CLI Entrypoint (Run-CleanupCli.ps1) — handles human I/O ONLY, then calls Coordinator:
param([Parameter(Mandatory)][string]$ClusterName)

$summary = Invoke-SnapshotCleanup -ClusterName $ClusterName   # <-- Calls Coordinator; zero Write-Host inside!
Write-Host "Completed $($summary.ClusterName): Deleted $($summary.DeletedCount) snapshot(s)." -ForegroundColor Green
```

Because `Invoke-SnapshotCleanup` (`Coordinator`) returns a plain summary `Data Model` instead of calling `Read-Host` or `Write-Host`, the exact same `Coordinator` can now be called from an interactive terminal, a nightly scheduled task, or a web button without changing a single line!

---

## Quick Takeaway & Related Notes

- **5-Second Anchor:** Keep **human screens/prompts (`UI / CLI`)**, **pure decisions (`Core / Policy`)**, **saved state (`Data Storage Adapter`)**, and **outside services (`External API Adapter`)** separate so changing one never breaks the others—and see [Chapter 01: Why Architecture Matters & 4 Building Blocks](./01-why-architecture-matters-and-four-building-blocks.md) next for why separate files *still* break if vendor types leak across them.
- **Reading Path:** **Previous:** [Chapter 01: Why Architecture Matters & 4 Building Blocks](./01-why-architecture-matters-and-four-building-blocks.md) | **Next:** [Chapter 03: Solid Boundaries vs. Leaky Seams](./03-solid-boundaries-vs-leaky-seams.md) | **Index:** [Curriculum Reference Map](./README.md)

