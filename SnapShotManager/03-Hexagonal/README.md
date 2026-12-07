# `03-Hexagonal/` — Pure Hexagonal (Ports & Adapters)

This folder implements the exact same **F01 (List)**, **F02 (Create)**, and **F03 (Delete)** capabilities and business rules as `02-AFrame/`, restructured into **Pure Hexagonal (Ports & Adapters)** as taught in [Chapter 05](../docs/references/05-codebase-architectures-a-frame-vs-hexagonal.md) and [Chapter 07 (Pass 2)](../docs/references/07-scenario-walkthrough-powercli-datastore-decommission.md).

---

## Component Blueprint (Pure Hexagonal)

```mermaid
flowchart LR
    subgraph DRIVING["DRIVING ADAPTERS (adapters/driving/)"]
        cli["PublicCommands.ps1\nGet-SmsHexSnapshot\nNew-SmsHexSnapshot\nRemove-SmsHexSnapshot\n(Wires Ports -> calls UseCases)"]
    end

    subgraph CORE["CORE: DOMAIN, USECASES & PORTS (core/)"]
        uc["SnapshotUseCases.ps1\nInvoke-SmsHexListSnapshots\nInvoke-SmsHexCreateSnapshot\nInvoke-SmsHexRemoveSnapshot"]
        rules["SnapshotPolicies.ps1 + SnapshotRecord.ps1\nData Model + Lifecycle + Naming\nCreate Policy + Delete Safety Gate"]
        ports["Ports.ps1 (Port / Interface)\nIHyperVSnapshotPort\nILogPort"]
    end

    subgraph DRIVEN["DRIVEN ADAPTERS (adapters/driven/)"]
        hv["HyperVSnapshotAdapter\nHyper-V\\Get-VM + CIM\nCheckpoint-VM + Remove-VMSnapshot"]
        flog["FileLogAdapter\n03-Hexagonal/logs/\nsnapshotmanager-hex.log"]
        mem["InMemoryAdapters\nInMemorySnapshotAdapter\nInMemoryLogAdapter (Zero-Mock Tests)"]
    end

    cli --> uc
    uc --> rules
    uc --> ports
    hv -->|"implements"| ports
    flog -->|"implements"| ports
    mem -->|"implements"| ports
```

---

## How `03-Hexagonal/` Differs From `02-AFrame/`

| Dimension | `02-AFrame/` (Pure A-Frame) | `03-Hexagonal/` (Pure Hexagonal) |
|---|---|---|
| **Who owns the workflow?** | **Coordinator** (`public/*.ps1`) reads from Adapter -> asks Core / Policy -> writes to Adapter. | **Core UseCases** (`core/usecases/SnapshotUseCases.ps1`) own the entire sequence and call out mid-step through **Port / Interface** contracts (`Ports.ps1`). |
| **Where interfaces live** | Nowhere (`0` interfaces). | Explicit PowerShell `class` interfaces (`IHyperVSnapshotPort`, `ILogPort`) inside `core/ports/Ports.ps1`. |
| **Role of Public Commands** | Full Coordinator logic (read -> decide -> act -> log). | Thin **Driving Adapter** (~10 lines): binds parameters, constructs default Adapters if omitted, passes `ShouldProcess`, calls `Invoke-SmsHex*`. |
| **Offline end-to-end testing** | Uses Pester `Mock -ModuleName SnapShotManager` on private Adapter functions (`Coordinator.Flow.Tests.ps1`). | **Zero Pester `Mock` calls**: injects real `InMemorySnapshotAdapter` and `InMemoryLogAdapter` objects implementing the Ports (`Hexagonal.Tests.ps1`). |
| **Honest cost** | Minimal wiring; pure Core functions need zero fake objects. | Extra files (`Ports.ps1`, `SnapshotUseCases.ps1`, `InMemoryAdapters.ps1`, `class` boilerplate) and factory wiring. |

---

## Quick Start

### 1. Run Zero-Mock Pester 5 Tests

```powershell
Import-Module Pester -MinimumVersion 5.0 -Force
Invoke-Pester -Path '.\03-Hexagonal\tests' -Output Detailed
```

### 2. Run the Offline Demo (No Hyper-V Required)

```powershell
.\03-Hexagonal\Demo-Hexagonal.ps1 -Offline
```

### 3. Run the Live Hyper-V Demo (`testsnapshotmgr`)

```powershell
.\03-Hexagonal\Demo-Hexagonal.ps1
```

---

## Lab Progression

**Previous:** [02-AFrame/README.md](../02-AFrame/README.md) | **Shared Architecture:** [docs/Architecture.md](../docs/Architecture.md) | **Curriculum:** [Chapter 05: A-Frame vs. Hexagonal](../docs/references/05-codebase-architectures-a-frame-vs-hexagonal.md) | [Chapter 07: Capstone Scenario](../docs/references/07-scenario-walkthrough-powercli-datastore-decommission.md)
