# `02-AFrame/` — Pure A-Frame PowerShell Module

This folder implements **F01 (List)**, **F02 (Create)**, and **F03 (Delete)** as a **Pure A-Frame** PowerShell 7 module: **Coordinators** orchestrate between pure **Core / Policy** functions and **Adapter** wrappers around a shared plain **Data Model**, with zero interfaces (`0` classes).

---

## Architecture & Flow

```mermaid
flowchart LR
    subgraph APP["APP: Coordinator (public/)"]
        coord["Get-SmsSnapshot\nNew-SmsSnapshot\nRemove-SmsSnapshot\n(Read -> Policy -> Act -> Log)"]
    end

    subgraph CORE["CORE: Rules & Contracts (private/core/)"]
        dm["New-SmsSnapshotRecord\nData Model: SnapshotRecord (UTC)"]
        rules["Get-SmsSnapshotStatus\nNew-SmsSnapshotName / ConvertFrom-*\nTest-SmsCreatePolicy\nTest-SmsDeleteSafety"]
    end

    subgraph INFRA["INFRA: Adapters (private/adapters/)"]
        hv["Get-SmsHyperVSnapshot (CIM + Get-VM)\nNew-SmsHyperVSnapshot (Checkpoint-VM)\nRemove-SmsHyperVSnapshot (CIM GUID -> -Id)\nAssert-SmsHyperVModule"]
        log["Write-SmsLog\n02-AFrame/logs/snapshotmanager.log\n(Warns on I/O error)"]
    end

    coord --> rules
    coord --> dm
    coord --> hv
    coord --> log
    rules --> dm
    hv -->|"maps vendor -> Data Model"| dm
```

```text
02-AFrame/
├── README.md
├── SnapShotManager.psd1                 # Exports ONLY the 3 public Coordinator functions
├── SnapShotManager.psm1                 # Dot-sources Core, Adapters, Public
├── Demo-AFrame.ps1                      # Live Hyper-V walkthrough against testsnapshotmgr
├── public/                              # Coordinator layer
│   ├── Get-SmsSnapshot.ps1              # F01 Coordinator
│   ├── New-SmsSnapshot.ps1              # F02 Coordinator
│   └── Remove-SmsSnapshot.ps1           # F03 Coordinator
├── private/
│   ├── core/                            # Data Model + pure Core / Policy (zero I/O, zero mocks)
│   │   ├── New-SmsSnapshotRecord.ps1
│   │   ├── Get-SmsSnapshotStatus.ps1
│   │   ├── New-SmsSnapshotName.ps1
│   │   ├── ConvertFrom-SmsSnapshotName.ps1
│   │   ├── Test-SmsCreatePolicy.ps1
│   │   └── Test-SmsDeleteSafety.ps1
│   └── adapters/                        # Hyper-V\* cmdlets, CIM reads, file logging
│       ├── Assert-SmsHyperVModule.ps1
│       ├── Get-SmsHyperVSnapshot.ps1
│       ├── New-SmsHyperVSnapshot.ps1
│       ├── Remove-SmsHyperVSnapshot.ps1
│       └── Write-SmsLog.ps1
└── tests/
    ├── Core.Policy.Tests.ps1            # Pure Core unit tests (dot-sources private/core only)
    └── Coordinator.Flow.Tests.ps1       # Coordinator flow tests (mocked Adapters)
```

---

## What This Implementation Proves (and Its Honest Cost)

- **Zero-mock Core tests:** `Core.Policy.Tests.ps1` dot-sources `private/core/` alone and verifies every lifecycle boundary, tag rule, duplicate check, wildcard ban, child-chain block, and active-delete guard in milliseconds without Hyper-V.
- **Vendor quirks absorbed in one place:** PowerCLI `Get-VM` shadowing, `.CreationTime` mapping, and PowerShell 7's in-process `Get-VMSnapshot -VMName` stale cache are all fixed strictly inside `private/adapters/` with zero changes to Core or Coordinators.
- **Honest cost:** Coordinator flow tests (`Coordinator.Flow.Tests.ps1`) still rely on Pester `Mock -ModuleName SnapShotManager` on private Adapter functions because there are no **Port / Interface** contracts to inject offline stand-ins.

---

## Run & Test

```powershell
# 1. Run Pester 5 unit & Coordinator tests (no Hyper-V required)
Import-Module Pester -MinimumVersion 5.0 -Force
Invoke-Pester -Path '.\02-AFrame\tests' -Output Detailed

# 2. Validate module manifest & export boundary
Test-ModuleManifest -Path '.\02-AFrame\SnapShotManager.psd1'

# 3. Run live Hyper-V verification against VM 'testsnapshotmgr'
.\02-AFrame\Demo-AFrame.ps1
```

---

## Lab Progression

**Previous:** [01-Script/README.md](../01-Script/README.md) | **Next:** [03-Hexagonal/README.md](../03-Hexagonal/README.md) | **Shared Architecture:** [docs/Architecture.md](../docs/Architecture.md) | **Curriculum:** [Chapter 05: A-Frame vs. Hexagonal](../docs/references/05-codebase-architectures-a-frame-vs-hexagonal.md)
