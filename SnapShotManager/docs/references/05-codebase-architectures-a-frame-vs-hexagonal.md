# 05 — Codebase Architectures: A-Frame, Hexagonal & The Pragmatic Hybrid

## Evaluation Criteria

Chapters `01`–`04` established the **4 fixed building blocks** (`Data Model`, `Adapter`, `Core / Policy`, `Coordinator`) and **Tactical Design** (how to split functions *inside* `Core / Policy`).

Now let's zoom out to the whole codebase:
- **Design (Micro):** How you organize functions and `Data Models` *inside* one box (`Policy.ps1` or `Adapters.ps1`).
- **Architecture (Macro):** The project-wide rule deciding **which layer is allowed to call which layer** to keep `Core / Policy` isolated from external `Adapters`.

Choosing between **Pure A-Frame**, **Pure Hexagonal (Ports & Adapters)**, and the **Enterprise Hybrid (Macro A-Frame + Selective Adapter Interface)** is **not** a matter of personal taste—it comes down to three concrete criteria in your scenario:
1. **Can inputs be loaded before `Core / Policy` decides, or must `Core / Policy` trigger conditional external calls *mid-rule*?**
2. **How effortless do you want `Core / Policy` unit tests to be (`0` fake classes vs. fake adapters)?**
3. **Do you need to test or dry-run your `Coordinator` offline without hitting slow or dangerous live servers?**

---

## Comparison Matrix

| Criterion | **1. Pure A-Frame** | **2. Pure Hexagonal (Ports & Adapters)** | **3. Enterprise Hybrid (Macro A-Frame + Selective Interface)** |
| :--- | :--- | :--- | :--- |
| **Core Dependency Rule** | `Core / Policy` **never** calls an `Adapter` (zero interfaces in `Core`). `Coordinator` loads data, asks `Core / Policy`, then acts via `Adapter`. | `Core / Policy` owns the workflow and calls external actions **mid-rule** through `Port / Interface` contracts. | **Macro = A-Frame:** `Core / Policy` stays 100% pure (zero interfaces). **Micro:** Selective interfaces sit *only* between `Coordinator` and risky external `Adapters`. |
| **Where Interfaces Live** | Nowhere (`0` interfaces) | Around **every** external dependency (`IVCenterPort`, `IDatabasePort`, `ICsvPort`) | **Only** on external/slow third-party APIs (`IVCenterClient`, `IVaultClient`); **none** on local CSV or test `DbContext` |
| **Testing `Core / Policy`** | Plain `Data Models` in, plain decisions out (**zero fakes/mocks!**) | Requires passing `FakeAdapter` classes implementing every `Port` | Plain `Data Models` in, plain decisions out (**zero fakes/mocks!**) |
| **Testing `Coordinator` Offline** | Hard (calls real `Adapters` directly) | Easy (`Coordinator` is only ~6 lines of wiring) | Easy (pass `FakeVCenterClient` + real local CSV / test DB) |
| **When to Pick It** | Small-to-medium scripts where `Policy.ps1` unit tests are enough | `Core / Policy` must conditionally query an external API mid-rule across massive datasets | **Default for multi-integration apps & production tools (~80–90% of real systems)** |

### Side-by-Side Dependency Shapes

```text
1. PURE A-FRAME                         2. PURE HEXAGONAL                        3. ENTERPRISE HYBRID (Macro A-Frame + Micro Interface)

        Coordinator                             Coordinator (wiring only)                        Coordinator
         /       \                               │                 │                            /     │     \
        v         v                              v                 v                           v      │      v
    Adapters   Core/Policy                   Adapters ──► [Port/Interface] ◄── Core/Policy  Core/Policy│  Local DB/CSV Adapter
  (Never touch each other!)                               (Core calls mid-step)            (0 ifaces!) │  (No interface needed)
                                                                                                       v
                                                                                              [IExternalApiClient]
                                                                                                 /            \
                                                                                            LiveClient     FakeClient
```

---

## Tradeoffs & Recommendation

### What Concrete Scenario Forces Moving From A-Frame to Hexagonal?

Start with our A-Frame VM Snapshot Cleaner from [Chapter 01: Why Architecture Matters & 4 Building Blocks](./01-why-architecture-matters-and-four-building-blocks.md) (`10,000` VM snapshots in vCenter; delete snapshots older than `14` days without a `keep` tag). Now add **one new requirement**:

> *"Only delete an expired snapshot if **Veeam Backup Server** confirms that VM had a successful backup last night."*

- **Why strict up-front A-Frame hurts here:** `Coordinator.ps1` would have to query Veeam for **all `10,000` VMs up front** before calling `Policy.ps1`—even though only **`12`** snapshots are older than 14 days! That wastes `9,988` slow HTTP calls.
- **How a Hexagonal `Port / Interface` solves it:** Define `IBackupCheckerPort` and pass it into `Core / Policy` so `Core / Policy` checks `AgeDays -gt 14` **first** in memory, and reaches out to Veeam **only for the `12` matching VMs**:

```powershell
# Ports.ps1 — PORT / INTERFACE (Method contract only; zero Veeam URLs)
class IBackupCheckerPort {
    [bool] HasRecentBackup([string]$VmName) { throw 'Must be implemented by an Adapter' }
}

# Adapters.ps1 — Real Veeam Adapter + Offline Fake Adapter
class VeeamBackupAdapter : IBackupCheckerPort {
    [bool] HasRecentBackup([string]$VmName) {
        $res = Invoke-RestMethod -Uri "https://veeam.local/api/backups/$VmName"
        return ($res.lastRunSuccess -eq $true)
    }
}
class FakeBackupAdapter : IBackupCheckerPort {
    [bool] HasRecentBackup([string]$VmName) { return $true }
}

# Policy.ps1 — CORE / POLICY (Checks fast in-memory rules first; calls Port ONLY for the ~12 matches!)
function Select-SafeExpiredSnapshots (
    [Snapshot[]]$Snapshots,
    [IBackupCheckerPort]$BackupChecker,
    [int]$MaxAgeDays = 14
) {
    foreach ($snap in $Snapshots) {
        if ($snap.AgeDays -gt $MaxAgeDays -and -not $snap.HasKeepTag) {
            if ($BackupChecker.HasRecentBackup($snap.VmName)) {
                $snap
            }
        }
    }
}
```

### Practical Rule of Thumb for Real Codebases
1. **Default to A-Frame (`Coordinator -> Adapter / Core / Policy`)** so `Core / Policy` stays 100% pure with zero interfaces and zero-mock unit tests.
2. **Add selective `Port / Interface` contracts ONLY between `Coordinator` and external third-party `Adapters`** (like vCenter, HashiCorp Vault, Okta, Active Directory) when you need offline `Fake` / `DemoMode` testing—never wrap local files or EF Core `DbContext` in unnecessary repository interfaces.
3. **Reach for Pure Hexagonal inside `Core / Policy` only when** up-front data loading is impossible or prohibitively expensive (like the `10,000`-VM conditional lookup above).

- **Reading Path:** **Previous:** [Chapter 04: Splitting Core Into Focused Policy Functions](./04-splitting-core-into-focused-policy-functions.md) | **Next:** [Chapter 06: Blank-Screen Inside-Out Thinking Order](./06-blank-screen-inside-out-thinking-order.md) | **Index:** [Curriculum Reference Map](./README.md)

