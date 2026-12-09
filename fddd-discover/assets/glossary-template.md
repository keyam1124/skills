# Glossary: <context>

## Bounded Context
- **Scope**: <responsibilities and consistency boundaries owned by this context>
- **Out of Scope**: <responsibilities not handled here and boundaries with other contexts>
- **Directory Layout**:
  - Pure Core: `<context>/` (Write side: commands, events, state transitions; Read side: derived views)
  - Imperative Shell: `<shell-dir>/` (persistence, ID/time, external I/O)

## Ubiquitous Language

| Term | Definition | Notes / Aliases |
| --- | --- | --- |
| `<Term>` | <exact meaning within this context> | `[NEEDS DECISION: ...]` |
