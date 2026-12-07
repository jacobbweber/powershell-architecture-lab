# 03 — Solid Boundaries vs. Leaky Seams: Locking Vendor Details Inside Adapters

## Everyday Scenario & Why a Plain Script Hurts

Once you split a script into separate files (`Adapters.ps1`, `Policy.ps1`, `Coordinator.ps1` from [Chapter 01: Why Architecture Matters & 4 Building Blocks](./01-why-architecture-matters-and-four-building-blocks.md) and [Chapter 01: Why Architecture Matters & 4 Building Blocks](./01-why-architecture-matters-and-four-building-blocks.md)), a subtle trap appears:

> **Moving code into separate files does NOT automatically create a real boundary.**

Suppose `Adapters.ps1` fetches snapshots from vCenter's REST API and returns the **raw REST response directly** into `Policy.ps1`:

```powershell
# LEAKY ADAPTER: Just passes raw vendor JSON straight out the door!
function Get-VCenterSnapshotsLeaky ([hashtable]$AuthHeader) {
    return (Invoke-RestMethod -Uri "https://vcenter.local/api/v2/snapshots" -Headers $AuthHeader).data.snap_items
}

# VICTIM POLICY: Forced to know vCenter REST API v2's exact JSON property names & date format!
function Select-ExpiredSnapshotsLeaky ($RawItems) {
    $RawItems | Where-Object {
        $_.meta.created_epoch_ms -lt 1700000000000 -and $_.custom_attrs.tag_list -notcontains 'keep'
    }
}
```

**Why it hurts on Day 2:**
Look closely at `Select-ExpiredSnapshotsLeaky` above. Even though it lives in `Policy.ps1` and has zero `Invoke-RestMethod` calls, **vCenter's REST JSON schema leaked straight across the doorway**:
- When you upgrade vCenter (or switch `Adapters.ps1` from REST API to VMware PowerCLI `Get-Snapshot`), `.meta.created_epoch_ms` and `.custom_attrs.tag_list` disappear—and **`Policy.ps1` crashes anyway!**
- You paid the cost of creating separate files, yet 1 vendor API change still broke multiple files.

---

## Visual Mental Models

A **Solid Boundary** requires two things:
1. **Locked inside the `Adapter`:** Every changeable vendor detail (URLs, auth tokens, retries, SDK types like `VMware.VimAutomation.ViCore.Impl.V1.Inventory.DatastoreImpl`, raw JSON keys like `created_epoch_ms`, or SQL column names).
2. **At the seam (`Data Model`):** A plain data object defined in **your application's own terms**—never in the vendor's dialect.

### 1. Leaky Seam ("Separate Files, Shared Vendor Secrets")

```text
┌────────────────────────────┐   Raw REST JSON / PowerCLI SDK object   ┌────────────────────────────┐
│       Adapters.ps1         │ ──────────────────────────────────────► │         Policy.ps1         │
│  (Knows vCenter REST v2)   │                                         │  (ALSO forced to know      │
└────────────────────────────┘                                         │   vCenter REST v2 keys!)   │
                                                                       └────────────────────────────┘
                         Result: 1 vendor API change = 2+ broken files
```

### 2. Solid Boundary ("Vendor Details Locked Inside, Plain Data Model at the Seam")

```text
┌────────────────────────────┐        Plain Data Model:                ┌────────────────────────────┐
│       Adapters.ps1         │   Snapshot(Id, VmName, AgeDays, ...)    │         Policy.ps1         │
│                            │ ──────────────────────────────────────► │                            │
│ [Locked inside: REST URLs, │                                         │ [Zero clue whether data    │
│  tokens, created_epoch_ms, │                                         │  came from REST, PowerCLI, │
│  or PowerCLI SDK objects]  │                                         │  Hyper-V, or a test array] │
└────────────────────────────┘                                         └────────────────────────────┘
                     Result: Swap REST -> PowerCLI = 0 changes outside Adapters.ps1
```

```powershell
# SOLID ADAPTER: Translates vendor JSON into our plain Snapshot Data Model BEFORE returning!
function Get-VCenterSnapshots ([hashtable]$AuthHeader, [datetime]$NowUtc) {
    $resp = Invoke-RestMethod -Uri "https://vcenter.local/api/v2/snapshots" -Headers $AuthHeader
    foreach ($item in $resp.data.snap_items) {
        $createdUtc = [DateTimeOffset]::FromUnixTimeMilliseconds($item.meta.created_epoch_ms).UtcDateTime
        [Snapshot]@{
            Id         = [string]$item.snap_uuid
            VmName     = [string]$item.vm_display_name
            AgeDays    = ($NowUtc - $createdUtc).Days
            HasKeepTag = ($item.custom_attrs.tag_list -contains 'keep')
        }
    }
}
```

---

## How the Boundaries Differ

Run **The 10-Second Swap Test** on every function boundary in your codebase:

> *"If I replaced the external tool inside `Adapters.ps1` tomorrow (e.g., vCenter REST -> PowerCLI, or CSV -> PostgreSQL), would `Policy.ps1` or `Coordinator.ps1` have to change even a single property name?"*

If the answer is **Yes**, you have a **Leaky Seam**. If the answer is **No**, you have a **Solid Boundary**:

| Boundary Seam | Leaky Seam *(Fake Separation)* | Solid Boundary *(True Isolation)* |
| :--- | :--- | :--- |
| **External API `Adapter` -> `Coordinator` / `Core`** | Returns raw `Invoke-RestMethod` JSON or live PowerCLI `VirtualMachineImpl` objects | Maps vendor fields inside `Adapter` and returns a plain **`Data Model`** (`[Snapshot]`, C# `record`) |
| **Database `Adapter` -> `UI / CLI`** | Exposes raw database table entities or SQL column names directly to API responses | Projects database rows into a clean UI-safe **`Data Model`** / DTO |
| **Auth / Error Handling in `Adapter`** | Lets raw vendor stack traces or secret tokens bubble straight up to user screens | Catches vendor HTTP `401`/`403` inside `Adapter` and returns a sanitized status or typed app exception |

---

## Quick Takeaway & Related Notes

- **5-Second Anchor:** Separate files only protect you when **raw vendor JSON, SDK objects, and database quirks stop at the `Adapter` door** and cross over strictly as plain **`Data Models`**.
- **Reading Path:** **Previous:** [Chapter 02: Separation of Concerns](./02-separation-of-concerns-ui-rules-data-and-apis.md) | **Next:** [Chapter 04: Splitting Core Into Focused Policy Functions](./04-splitting-core-into-focused-policy-functions.md) | **Index:** [Curriculum Reference Map](./README.md)

