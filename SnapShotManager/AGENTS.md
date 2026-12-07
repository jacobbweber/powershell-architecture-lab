# AGENTS.md

## Purpose

SnapShotManager is a practice project for learning PowerShell module structure using A-Frame architecture. Keep the code simple and the layers clearly separated.

## Environment

- PowerShell 7.x or later
- Module manifest: `*.psd1`
- Module file: `*.psm1`

## Rules

- **Public/** holds only public functions. They accept parameters and coordinate the flow.
- **Private/Core/** holds pure policy rules. Use plain objects only. No vendor calls, no I/O.
- **Private/Adapters/** holds vendor and I/O code. This is where Hyper-V, storage, and notification calls live.
- Flow direction is fixed: Public API → Core policy → Adapter execution.
- The module manifest loads both Private/ and Public/, but exports Public/ only.
- Do not move logic upward: adapters never call public functions, and core never imports vendor types.

## Where things belong

| Content | Location |
|---|---|
| Product goals, scope, success measures | `docs/product.md` |
| Architecture, layer rules, A-Frame pattern | `docs/Architecture.md` |
| Raw design notes and open questions | `docs/thoughts.md` |
| Feature backlog and ordering | `docs/features/00-backlog.md` |
| Per-feature specs (overview + design) | `docs/features/F0X-<slug>/` |
| Public function source (A-Frame) | `02-AFrame/public/` |
| Policy rules source (A-Frame) | `02-AFrame/private/core/` |
| Adapter source (A-Frame) | `02-AFrame/private/adapters/` |
| Hexagonal Core (Domain, Ports, UseCases) | `03-Hexagonal/core/` |
| Hexagonal Adapters (Driven & Driving) | `03-Hexagonal/adapters/` |
| Curriculum reference lessons (`01`–`07`) | `docs/references/` |