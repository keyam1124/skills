# Events & Flows: <context>

## Write Side (Commands → Events)

State `N/A (<reason>)` if the context has no events.

| Command (Imperative) | Precondition / State | Event (Past Tense) | Failure Cases |
| --- | --- | --- | --- |
| `<DoSomething>` | `<Open>` | `<SomethingDone>` | `<ErrorCase>` |

## Read Side (Derived Views)
- `<ViewName>`: <inputs and derived output>

## Hotspots (Open Issues & Assumptions)

If the project has a dedicated decision record destination (ADR, issue, decision-recording command, etc.), record `blocking` issues there and leave only the ID reference here. Severity is `blocking` (involves major rework or external contracts; requires upfront confirmation) / `assumption` (recommended option provisionally adopted to proceed; presented in the final report) / `resolved`.

| Hotspot ID | Severity | Topic & Options (Option A vs Option B / Recommended) | Impact | Decision Ref |
| --- | --- | --- | --- | --- |
| `HS-001` | `blocking` | `[NEEDS DECISION]` <issue, options, and recommendation> | <impact scope> | `-` |
| `HS-002` | `assumption` | `[ASSUMED]` <adopted default option and rationale> | <impact scope> | `-` |
