# PBT × EBT Hybrid Verification, Golden Compatibility, and Conformance Checking

## 1. Division of Roles

| Test Kind | What It Protects | Authoring Standard |
| --- | --- | --- |
| **PBT** (`proptest`, etc.) | Invariants over arbitrary inputs and event sequences | Verify with generated inputs that e.g. `fold` never panics on any event sequence and `evolve` after `decide` never introduces inconsistency |
| **EBT** (acceptance / unit) | Business scenarios, boundary values, and counterexamples found in formal verification | Fixed IDs, fixed timestamps, zero I/O, pinning expected state and error variants 1-to-1 |
| **Golden tests** | Backward compatibility of persistence formats and API schemas | Load fixed fixture → verify projection/state → re-serialize and assert byte-for-byte equality with the original file |
| **Shell tests** | Persistence, concurrent writes, and external I/O effects | Verify actual side effects—concurrent writes, recovery from failures, etc.—against temporary directories or test stores |

## 2. Conformance Verification (Connecting Specs and Implementation)

- **Transition matching:** Replay traces emitted by the model against the implementation from the same initial state, checking accept/reject outcomes and next state at each step. Document the scope of states and operations compared.
- **Property matching:** Across I/O boundaries where internal model steps cannot be driven directly, reproduce scenarios reachable in the model against real files or stores and check the same externally observable invariants. For example, for prohibiting double payment, verify that "paying an already-paid order is rejected and recorded payments do not increase." The guarantee covers only the tested scenarios and properties.
- Update tests and golden fixtures (when needed) in the same PR whenever the specification changes.
