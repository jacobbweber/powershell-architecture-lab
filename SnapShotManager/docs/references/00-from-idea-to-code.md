# 00 — From Idea to Architecture & Code

## Why This Crash Course Exists

Jumping straight from a rough problem (*"manage Hyper-V snapshots safely"*) to writing code creates the exact failure modes visible in `01-Script/`: missing business rules, vendor types leaking everywhere, and untestable branches.

Before choosing folders or writing PowerShell, every real feature moves through five lightweight stages. Skipping an upstream stage pushes ambiguity downstream where it costs ten times more to fix.

---

## The 5-Step Pipeline

```mermaid
flowchart LR
    subgraph WHAT["Stages 1-3: Architecture-Agnostic (What)"]
        s1["1. Product\nWhy & Scope\ndocs/product.md"]
        s2["2. Backlog & Use Cases\nWhat & Risk Order\ndocs/features/00-backlog.md"]
        s3["3. Feature Overview\nAcceptance Criteria\nF0X/feature-overview.md"]
        s1 --> s2 --> s3
    end

    subgraph HOW["Stages 4-5: Architecture & Code (How)"]
        s4["4. Engineering Design\nArchitecture & Contracts\nF0X/engineering-design.md"]
        s5["5. Code & Tests\nImplementation & Pester\n02-AFrame/ or 03-Hexagonal/"]
        s4 --> s5
    end

    s3 --> s4
```

---

## Failure-First Stage Map

| Stage | Artifact in This Repo | What It Decides | What Breaks If You Skip It |
|---|---|---|---|
| **1. Product** | [docs/product.md](../product.md) | Problem statement, DBA persona, In-Scope vs. Out-of-Scope, success measures | Scope creeps into schedulers, GUIs, or multi-hypervisor abstractions nobody asked for |
| **2. Backlog & Use Cases** | [00-backlog.md](../features/00-backlog.md) | Feature list, risk-based ordering (`List` -> `Create` -> `Delete`), locked global rules, `UC-01`–`UC-08` | You build destructive deletes before proving real Hyper-V read shapes (`CreationTime` vs. `CreateTime`) |
| **3. Feature Overview** | [F03 feature-overview.md](../features/F03-delete-snapshot/feature-overview.md) | User story, Given/When/Then acceptance criteria, feature-level boundaries | Ambiguous "done" criteria; safety gates like wildcard bans get forgotten or built inconsistently |
| **4. Engineering Design** | [F03 engineering-design.md](../features/F03-delete-snapshot/engineering-design.md) | **Where architecture enters:** **Data Model** fields, **Core / Policy** rules, **Adapter** signatures, error codes, verification gate | Vendor cmdlet quirks leak into rules, tests require live VMs, and functions duplicate validation |
| **5. Code & Tests** | [02-AFrame/](../../02-AFrame/README.md) & [03-Hexagonal/](../../03-Hexagonal/README.md) | Clean module implementation + automated Pester 5 verification | Implementation drifts from design or silently breaks on edge cases |

---

## Where Architecture Enters (The Key Boundary)

- **Stages 1–3 are architecture-agnostic.** They describe *what the user needs* and *what rules must hold*, with zero mention of PowerShell modules, classes, or CIM queries.
- **Stage 4 (`engineering-design.md`) is the bridge to code.** This is where you pick an architecture style (**Pure A-Frame** vs. **Pure Hexagonal**) and design **Inside-Out** ([Chapter 06](./06-blank-screen-inside-out-thinking-order.md)):
  1. **Core / Policy** rules (pure decisions)
  2. **Data Model** (plain records crossing boundaries)
  3. **Adapter** (+ **Port / Interface** if Hexagonal)
  4. **Coordinator** (or **Core UseCase** in Hexagonal)
- **Stage 5** implements those locked contracts once in code and proves them with fast unit tests.

---

- **Reading Path:** **Next:** [Chapter 01: Why Architecture Matters & 4 Building Blocks](./01-why-architecture-matters-and-four-building-blocks.md) | **Index:** [Curriculum Reference Map](./README.md)
