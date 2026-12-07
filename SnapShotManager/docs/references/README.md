# Curriculum Reference Map (`docs/references/`)

These seven foundational lessons explain **why** and **how** `SnapShotManager` progresses across three implementations in this repository:

1. **`01-Script/`** — Inline single-script baseline (what breaks as soon as logic, Hyper-V cmdlets, logging, and validation share one file).
2. **`02-AFrame/`** — **Pure A-Frame** (`Coordinator -> Core / Policy & Adapter`, zero interfaces, zero-mock unit tests).
3. **`03-Hexagonal/`** — **Pure Hexagonal / Ports & Adapters** (`Driving Adapter -> Core Use Cases -> Port / Interface <- Driven Adapters`, full offline testing with in-memory adapters).

---

## Reading Order & Codebase Mapping

| Chapter | Lesson | Core Concept | Where to See It in `SnapShotManager` |
|---|---|---|---|
| **00** | [From Idea to Architecture & Code](./00-from-idea-to-code.md) | End-to-end 5-step pipeline (`Product -> Backlog -> Feature -> Engineering Design -> Code`) and where architecture enters | [product.md](../product.md), [00-backlog.md](../features/00-backlog.md), [F01..F03](../features/F03-delete-snapshot/engineering-design.md) |
| **01** | [Why Architecture Matters & The 4 Core Building Blocks](./01-why-architecture-matters-and-four-building-blocks.md) | Why flat scripts hurt on Day 2 and the 4 fixed roles (**Data Model**, **Adapter**, **Core / Policy**, **Coordinator**) | Compare [01-Script/SnapShotManager.ps1](../../01-Script/SnapShotManager.ps1) against `02-AFrame/` (`public/`, `private/core/`, `private/adapters/`) |
| **02** | [Separation of Concerns: Keeping UI, Rules, Data & APIs Apart](./02-separation-of-concerns-ui-rules-data-and-apis.md) | Separating user I/O, policy math, file logs, and vendor Hyper-V calls | [Get-SmsSnapshot.ps1](../../02-AFrame/public/Get-SmsSnapshot.ps1), [Write-SmsLog.ps1](../../02-AFrame/private/adapters/Write-SmsLog.ps1), [Get-SmsHyperVSnapshot.ps1](../../02-AFrame/private/adapters/Get-SmsHyperVSnapshot.ps1) |
| **03** | [Solid Boundaries vs. Leaky Seams](./03-solid-boundaries-vs-leaky-seams.md) | Hiding vendor schema quirks (`CreationTime`, `Hyper-V\*` qualification, CIM cache bypass) behind plain **Data Models** | [New-SmsSnapshotRecord.ps1](../../02-AFrame/private/core/New-SmsSnapshotRecord.ps1) & [Get-SmsHyperVSnapshot.ps1](../../02-AFrame/private/adapters/Get-SmsHyperVSnapshot.ps1) |
| **04** | [Tactical Design: Splitting Core Into Focused Policy Functions](./04-splitting-core-into-focused-policy-functions.md) | Splitting Core / Policy into small single-purpose pure functions | `02-AFrame/private/core/` (`Get-SmsSnapshotStatus`, `New-SmsSnapshotName`, `ConvertFrom-SmsSnapshotName`, `Test-SmsCreatePolicy`, `Test-SmsDeleteSafety`) |
| **05** | [Codebase Architectures: A-Frame, Hexagonal & The Pragmatic Hybrid](./05-codebase-architectures-a-frame-vs-hexagonal.md) | Macro dependency rules: Pure A-Frame vs. Pure Hexagonal (**Port / Interface**) vs. Pragmatic Hybrid | Side-by-side: `02-AFrame/` (no interfaces, Pester `Mock` on Coordinator) vs. `03-Hexagonal/` (`Ports.ps1` + `InMemoryAdapters.ps1`, zero `Mock` calls) |
| **06** | [Blank-Screen Design Order: Inside-Out Thinking](./06-blank-screen-inside-out-thinking-order.md) | Designing `1. Core / Policy -> 2. Data Model -> 3. Adapter (+ optional Port) -> 4. Coordinator` before writing API calls | [F01 Engineering Design](../features/F01-list-snapshots/engineering-design.md), [F02](../features/F02-create-snapshot/engineering-design.md), [F03](../features/F03-delete-snapshot/engineering-design.md) |
| **07** | [Capstone Scenario: PowerCLI Walkthrough in 3 Passes](./07-scenario-walkthrough-powercli-datastore-decommission.md) | Multi-step infrastructure workflow built in A-Frame, Pure Hexagonal, and Hybrid | Compare `02-AFrame/` (Pass 1) and `03-Hexagonal/` ([Ports.ps1](../../03-Hexagonal/core/ports/Ports.ps1), [SnapshotUseCases.ps1](../../03-Hexagonal/core/usecases/SnapshotUseCases.ps1), [InMemoryAdapters.ps1](../../03-Hexagonal/adapters/driven/InMemoryAdapters.ps1)) |
