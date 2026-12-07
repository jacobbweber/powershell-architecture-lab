# Thoughts

## The exercise

Write the tool three times: first as one inline script, then as an A-Frame module, then Hexagonal. The goal is to see the difference between a single script and an organized architecture — the trade-offs, benefits, and drawbacks of each. Keep the product simple so the phases are easy to see: product goal → features → slices → engineering design → implementation.

## Current Focus (organized by intent)

### 1. Setup (done / in progress)

- [x] Scaffold the module folders and boilerplate.
- [x] Review the product goals and scope (`docs/product.md`).

### 2. Decompose (the "what")

The chain I'm working out is:

```
Product goal → Epic → Features → Slices → Engineering design → Implementation
```

My current understanding, cleaned up:

- An **epic** is a collection of related features. Here: **Snapshot Management**.
- **Features** are the user-facing capabilities inside it:
  - Create snapshot
  - List snapshots
  - Delete snapshot
- **Slices** break a feature into thin steps. For "create snapshot":
  - Validate input
  - Create snapshot
  - Log snapshot creation
- **Engineering design** breaks a slice into concrete decisions. For "validate input":
  - Check if the VM exists
  - Check if the snapshot name is valid
  - Check if a description and purpose tag are provided
- **Implementation** turns those decisions into code that lives in the right layer (Public → Core → Adapters).

### 3. The meta-question (why this exercise matters)

How do I turn product goals into features, then epics, then slices, then engineering design and implementation? What engineering artifacts bridge the gap between an epic and its tasks — and what kind of design doc or logical mapping do I hand off to an AI?

The deeper question: **if humans no longer primarily read or write code, how do they communicate and comprehend at a level above it?** This exercise is my working answer: the decomposition chain is the communication protocol, and the code is just the last mile.

> Notes: Matt Pocock's 'Skills' and "The Art of Product Management" and the "Product Management for AI" course are good references for this kind of thinking. As well as 'SuperPowers' another well established framework.

## Next Steps

Ordered by where they fit in the chain:

- [ ] Pick one feature (start with **Create Snapshot**) and write it as a single inline script in `01-Script/`. No structure yet. Note what hurts.
- [ ] Define the core data structures (plain objects: VM name, snapshot name, description, purpose tag, status) in `private/core/`.
- [ ] Implement adapter interfaces in `private/adapters/` (thin wrappers over Hyper-V cmdlets).
- [ ] Create public API methods in `public/` that wire policy to adapters.
- [ ] Write unit tests for the core policy rules.
- [ ] Write the A-Frame version in `02-AFrame/` and compare: what did the structure buy me, and what did it cost?