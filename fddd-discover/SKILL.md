---
name: fddd-discover
license: MIT
description: Discovery phase of functional DDD. Use to run event storming, separate bounded contexts, organize ubiquitous language and Claims (verifiable business assertions such as invariants and business rules), and create or update docs/domain/<ctx>/{glossary.md,events.md,claims.yml}. Triggers on "domain modeling", "identify events", "define bounded contexts", "organize invariants", "ドメインモデリング", "イベントを洗い出して", "Bounded Contextを決めたい", "不変条件を整理して", etc. Do not use for simple Q&A, general requirement notes, bug fixes on existing code, type implementation, running formal verification, or code review.
---

# Domain Discovery, Boundary Design, and Verifiable Glossary Creation

Before implementation or type design, organize domain vocabulary, consistency boundaries, and Claims into primary artifacts on disk. Limit upfront confirmation to branching decisions that risk major rework.

For script paths, `scripts/...` is relative to this skill's directory, and `<skill-name>/scripts/...` (for example, `<fddd-discover>/scripts/check_claims.sh`) is relative to that skill's directory. Run both with the repository root as the working directory.

## Standing Mandates

1. **Separate high-rework issues from details:** Mark only issues where choosing differently would force rebuilding types, event contracts, and the formal model—or issues affecting external contracts and compatibility—as `blocking`. For details that can be decided from existing conventions or sensible defaults, provisionally adopt the recommended option as an `assumption` in `events.md` and proceed.
2. **Single bundled Decision Brief:** Present the full draft based on existing contracts (boundaries, terms, events, Claims) together with any `blocking` issues needing a decision (both options, recommended option, impact) in one batch. Also list provisionally adopted details, and once the human's answers are reflected in the three files, proceed directly to downstream phases.
3. **No silent resolution; make assumptions explicit:** AI must not silently lean toward one side on `blocking` contradictions or ambiguities. Explicitly record provisionally adopted details under `assumption` in `events.md` and under Assumptions in the final report.
4. **Avoid over-modeling:** If simple CRUD does not justify the investment of DDD or formal verification, state so candidly and propose a lightweight design.

## Procedure

1. **Check existing contracts:** Review persistence formats, API schemas, existing design documents, and workflow rules (`AGENTS.md`, etc.). If the project has a dedicated decision record destination (ADR, issue, decision-recording command, etc.), record `blocking` questions and answers there and leave only the decision ID reference in `docs/` (do not ask the same question twice).
2. **Identify bounded contexts:**
   - Partition contexts by **ubiquitous language** (where the same term has the same meaning) and **consistency boundaries** (where strong consistency holds within a single transaction or single event stream).
   - Do not forcibly split concepts that share the same consistency boundary and language into separate contexts. Only create parallel contexts at clear seams such as separate lifecycles, update cadences, or external system synchronization.
   - Within a context, also lay out physical directory boundaries for the **Write side** (state transitions), **Read side** (derived models such as list views and reports), and **I/O shell** (persistence and external communication) at this stage.
3. **Record events and commands (required):**
   - Name domain events in past tense (e.g., `OrderPlaced`) and commands in imperative form (e.g., `PlaceOrder`).
   - Create `docs/domain/<ctx>/events.md` using `assets/events-template.md` (if no events exist, explicitly write `N/A` with the reason).
4. **Record glossary and Claims:**
   - Define the ubiquitous language and directory boundaries in `docs/domain/<ctx>/glossary.md` using `assets/glossary-template.md`.
   - List Claims (verifiable business assertions backed by types, formal verification, or tests: invariants, business rules, reachability, permissions, etc.) in `docs/domain/<ctx>/claims.yml` using `assets/claims-template.yml`, assigning a verification `category` to each. Reference them across phases by their `CLM-`-prefixed Claim ID to distinguish them from domain terms like insurance claims. When finished, run `scripts/check_claims.sh docs/domain/<ctx>/claims.yml` to verify structure, blockers, and formal-verification coverage:
     - `type-enforced`: Properties statically enforceable by the type system (ADTs, newtypes, state-transition signatures)
     - `formal-check`: Properties verified by formal verification, such as multi-step transitions, concurrency conflicts, retries, idempotency, and cross-aggregate rules
     - `test-enforced`: Properties better suited to unit, PBT, or integration testing than types or formal models
     - `undecided`: Open business decisions awaiting human choice (`blocking: true` only when major rework depends on it)
5. **Organize directory layout:**
   - Name the pure core directory after the context (e.g., `<ctx>/`) rather than a technical layer (such as `domain/`), and do not let pure derived models (such as read views) float outside the core.
   - Consolidate the I/O shell in a shell directory such as `adapters/`, and avoid leaving stray top-level files or `*Service` types.

## Output Artifacts and Status Management

- `docs/domain/<ctx>/glossary.md` — Ubiquitous language and boundary definitions
- `docs/domain/<ctx>/events.md` — Commands, past-tense events, Write/Read boundaries, and hotspots (severity: `blocking` / `assumption` / `resolved`)
- `docs/domain/<ctx>/claims.yml` — Claim list (schema and validation rules follow `assets/claims-template.yml` and `scripts/check_claims.sh`). Soundness of specification changes is checked via Git diff and independent `fddd-review`.
- **Template markers:** `[NEEDS DECISION]` = undecided point awaiting a human decision (tracked by a `blocking`/`undecided` Claim or hotspot); `[ASSUMED]` = provisional assumption adopted to proceed.

## Pass Gate and Return Paths

- **Pass criteria:** Zero `blocking` hotspots and zero `blocking: true` `undecided` Claims, with `scripts/check_claims.sh` returning `gate` = `PASS`. For every `formal-check` Claim with `status: verified`, `scripts/check_claims.sh` also requires `PASS` or `PASS_SIMULATION` in the coverage file located using the lookup order in its header (overridable via `--coverage <path>`). If there are zero `blocking` issues, proceed directly to the next phase; if there were `blocking` issues, proceed as soon as the human's answers are reflected in the three files.
- **Upstream return source:** Return to this skill to update the three files and confirm with the human only when a downstream phase hits an emergency brake condition (a specification contradiction causing major rework, an external contract change, or a constraint downgrade). Category adjustments (reclassifying between `type-enforced`, `test-enforced`, and `formal-check`) or wording refinements that do not weaken a Claim's `statement` are updated in the current phase.
