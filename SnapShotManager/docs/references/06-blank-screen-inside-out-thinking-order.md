# 06 — Blank-Screen Design Order: Inside-Out Thinking vs. Chronological Scripting

## Everyday Scenario & Why a Plain Script Hurts

Once you understand the **4 fixed building blocks** (`Data Model`, `Adapter`, `Core / Policy`, `Coordinator`) and the architectures in [Chapter 01: Why Architecture Matters & 4 Building Blocks](./01-why-architecture-matters-and-four-building-blocks.md), a practical hurdle appears the moment you open a blank editor:

> *"I can recognize the 4 pieces in finished code—but when I face a brand-new problem, **in what order do I actually start thinking and coding?**"*

Infrastructure and PowerShell scripting train your brain to think **Chronologically (`Step 1 -> Step 2 -> Step 3`)**:
> *"First, how do I connect and authenticate to the API? Next, what cmdlet or endpoint pulls the objects? Next, let me add an `if` check... Next, let me save the output."*

**Why starting at Step 1 hurts:**
- Because **"Connect to the API"** is Step 1 at runtime, you start writing **`Adapter`** code on Line 1.
- Once you are knee-deep in auth headers, tokens, SDK types, and raw JSON quirks, those vendor details take over your mental model—and you end up inventing ad-hoc strings and business `if` rules right inside the `Adapter` or `Coordinator`.

---

## Visual Mental Models

Software engineering separates **the order you design a feature** from **the order the computer executes it at runtime**:

```text
CHRONOLOGICAL SCRIPTING HABIT (Design Order = Runtime Order)
────────────────────────────────────────────────────────────
Write Connect/Auth (Adapter) ──► Write Fetch (Adapter) ──► Invent 'if' checks inline ──► Write Save/Output
(Result: Vendor API details dictate your data shapes, and rules leak everywhere)


INSIDE-OUT ENGINEERING HABIT (Design Inside-Out, Execute Chronologically)
─────────────────────────────────────────────────────────────────────────
BLANK-SCREEN THINKING ORDER (Inside-Out)              RUNTIME EXECUTION ORDER (Chronological)
1st: What DECISIONS / RULES must hold? (Core/Policy)  1st: Coordinator calls Adapter (Load)
2nd: What plain FACTS do they need?    (Data Model)   2nd: Coordinator calls Core / Policy (Decide)
3rd: What external APIs get/send them? (Adapter)      3rd: Coordinator calls Adapter (Act / Save)
4th: What order wires it together?     (Coordinator)
```

---

## How the Boundaries Differ

### The 4-Question Blank-Screen Checklist (Answer in Exact Order Before Coding)

Whenever you sit down to build a new script, feature, or work ticket, walk through these **4 questions in order**:

1. **Question 1 — `Core / Policy` (Decisions First):**
   *"Pretend someone already handed me all the data in memory. What rules, safety checks, validations, naming formulas, or calculations must hold true?"*
   - Write these first as pure functions (`Policy.ps1` or `.NET` `Core` static methods) with zero API, file, or database calls.
   - **Pure-Plumbing Check:** What if your honest answer to Question 1 is *"Almost none—this ticket is literally just 'authenticate to HashiCorp Vault and run a health check'"*? **Stop and celebrate that realization!** Knowing a slice is 90% `Adapter` prevents you (or an AI assistant) from inventing a dozen unnecessary `Core` files when all you actually need is an `Adapter`.

2. **Question 2 — `Data Model` (Plain Facts Second):**
   *"What exact plain input fields do my Question 1 rules need, and what plain decision/result fields do they return—stripped of vendor SDK objects or raw HTTP JSON?"*
   - Write those plain data structures (`Models.ps1` or C# `record` types) so `Core / Policy` and `Adapter` have an explicit, clean contract.

3. **Question 3 — `Adapter` (External World Third):**
   *"Where do those plain input facts come from in the real world (PowerCLI, REST API, SQL, Vault), and what external actions happen afterward?"*
   - Write thin wrappers (`Adapters.ps1` / `Infrastructure`) that translate vendor responses into your `Data Models`, or take your `Data Models` and trigger external commands.
   - **Selective Interface Check:** Ask once per external dependency: *"Is this external server slow, destructive, or unavailable in offline tests?"*
     - **Yes** (vCenter, HashiCorp Vault, Okta, Active Directory) → Add a selective `Port / Interface` + `Fake` class right next to that `Adapter`.
     - **No** (local `.csv` file or local test database `DbContext`) → Call it directly with zero interface ceremony.

4. **Question 4 — `Coordinator` (Chronological Wiring Last):**
   *"Now—and ONLY now—in what step-by-step runtime order do I load facts via `Adapters`, evaluate decisions via `Core / Policy`, and execute actions via `Adapters`?"*
   - Because the pieces already fit together cleanly, your `Coordinator` becomes a short, readable 20-to-40-line sequence.

---

## Quick Takeaway & Related Notes

- **5-Second Anchor:** **Design Inside-Out (`1. Core / Policy -> 2. Data Model -> 3. Adapter -> 4. Coordinator`)**, even though your program executes Chronologically (`Coordinator`: `Load -> Decide -> Act`)—and see [Chapter 01: Why Architecture Matters & 4 Building Blocks](./01-why-architecture-matters-and-four-building-blocks.md) next to watch all three architectures built file-by-file on one real PowerCLI scenario.
- **Reading Path:** **Previous:** [Chapter 05: Codebase Architectures (A-Frame vs. Hexagonal)](./05-codebase-architectures-a-frame-vs-hexagonal.md) | **Next:** [Chapter 07: Capstone Scenario Walkthrough](./07-scenario-walkthrough-powercli-datastore-decommission.md) | **Index:** [Curriculum Reference Map](./README.md)

