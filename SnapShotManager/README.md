# SnapShotManager — Software Architecture Lab

`SnapShotManager` implements the **same** Hyper-V snapshot manager (F01 List, F02 Create, F03 Delete) three different ways — **inline script**, **Pure A-Frame**, and **Pure Hexagonal (Ports & Adapters)** — alongside the upstream product/design docs and curriculum chapters that explain every boundary.

---

## Guided 5-Step Walkthrough (Start Here)

If you are opening this repository for the first time, follow these five steps in order:

1. **Understand the workflow (`Idea -> Code`):** Read [00 — From Idea to Architecture & Code](docs/references/00-from-idea-to-code.md) to see how product goals become backlog items, feature specs, and engineering designs.
2. **See the spec before the code:** Skim [Product Goals](docs/product.md), [Backlog & Use Cases](docs/features/00-backlog.md), and one complete feature slice ([F03 Overview](docs/features/F03-delete-snapshot/feature-overview.md) -> [F03 Engineering Design](docs/features/F03-delete-snapshot/engineering-design.md)).
3. **See why an inline script hurts:** Open [01-Script/README.md](01-Script/README.md) and [SnapShotManager.ps1](01-Script/SnapShotManager.ps1) to inspect real failure modes (PowerCLI `Get-VM` collision, `.CreateTime` typo, duplicated logging, missing safety gates).
4. **Study Pure A-Frame (`0` interfaces):** Read [02-AFrame/README.md](02-AFrame/README.md) and run its 40 Pester tests (`Core.Policy.Tests.ps1` with zero mocks + `Coordinator.Flow.Tests.ps1`).
5. **Study Pure Hexagonal (`Ports & Adapters`):** Read [03-Hexagonal/README.md](03-Hexagonal/README.md) and run `Demo-Hexagonal.ps1 -Offline` + its 19 zero-mock Pester tests (`InMemoryAdapters.ps1`), then compare both styles in [Chapter 05](docs/references/05-codebase-architectures-a-frame-vs-hexagonal.md).

---

## 3-Stage Comparison

| Dimension | [`01-Script/`](01-Script/README.md) | [`02-AFrame/`](02-AFrame/README.md) | [`03-Hexagonal/`](03-Hexagonal/README.md) |
|---|---|---|---|
| **Where Core / Policy lives** | Inline inside `if/elseif` branches | `private/core/` (pure functions, zero interfaces) | `core/domain/` + `core/usecases/` |
| **Who owns the workflow?** | One top-to-bottom script | **Coordinator** (`public/*.ps1`) | **Core UseCases** (`core/usecases/SnapshotUseCases.ps1`) |
| **Port / Interface count** | `0` | `0` | `2` (`IHyperVSnapshotPort`, `ILogPort`) |
| **Offline testing style** | Untestable without Hyper-V | Core runs directly; Coordinator uses Pester `Mock` | Injects `InMemorySnapshotAdapter` & `InMemoryLogAdapter` (**0 mocks**) |
| **Honest cost** | Fragile, duplicated, hard to test | Module manifest + Adapter translation layer | Extra `Ports.ps1`, UseCase orchestration, `class` & factory boilerplate |

---

## Quick Start

### `02-AFrame/` (Pure A-Frame)

```powershell
Import-Module Pester -MinimumVersion 5.0 -Force
Invoke-Pester -Path '.\02-AFrame\tests' -Output Detailed
Test-ModuleManifest -Path '.\02-AFrame\SnapShotManager.psd1'
.\02-AFrame\Demo-AFrame.ps1
```

### `03-Hexagonal/` (Ports & Adapters)

```powershell
Import-Module Pester -MinimumVersion 5.0 -Force
Invoke-Pester -Path '.\03-Hexagonal\tests' -Output Detailed
Test-ModuleManifest -Path '.\03-Hexagonal\SnapShotManager.Hexagonal.psd1'
.\03-Hexagonal\Demo-Hexagonal.ps1 -Offline   # Zero Hyper-V required
.\03-Hexagonal\Demo-Hexagonal.ps1            # Live Hyper-V against testsnapshotmgr
```

---

## Documentation Map

- **Curriculum (`00`–`07`):** [docs/references/README.md](docs/references/README.md)
- **Implementation Guides:** [01-Script](01-Script/README.md) | [02-AFrame](02-AFrame/README.md) | [03-Hexagonal](03-Hexagonal/README.md)
- **Product & Shared Invariants:** [Product Goals](docs/product.md) | [Shared Architecture & Policy Catalog](docs/Architecture.md) | [Raw Origin Notes](docs/thoughts.md)
- **Feature Specs & Designs:** [Backlog & Use Cases](docs/features/00-backlog.md) | [F01 List](docs/features/F01-list-snapshots/engineering-design.md) | [F02 Create](docs/features/F02-create-snapshot/engineering-design.md) | [F03 Delete](docs/features/F03-delete-snapshot/engineering-design.md)
