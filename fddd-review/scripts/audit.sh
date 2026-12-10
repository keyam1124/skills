#!/usr/bin/env bash
# Heuristic audit for constraint evasion, purity violations, structural
# antipatterns, and verification files changed by the diff.
#
# Usage:
#   audit.sh [--core <dir>]... [--diff <git-ref>] [<path>...]
#
# Exit codes:
#   0 -> Scan completed (hits are printed as candidates; read each before acting)
#   2 -> Invalid arguments or unreadable/missing target path (audit could not run)

set -u

core_dirs=()
paths=()
diff_base=""

while [ $# -gt 0 ]; do
  case "$1" in
    --core)
      if [ $# -lt 2 ] || [ -z "$2" ]; then
        printf 'error: --core requires a directory path\n' >&2
        exit 2
      fi
      core_dirs+=("$2")
      shift 2
      ;;
    --diff)
      if [ $# -lt 2 ] || [ -z "$2" ]; then
        printf 'error: --diff requires a git ref\n' >&2
        exit 2
      fi
      diff_base="$2"
      shift 2
      ;;
    -h|--help)
      sed -n '2,11p' "$0"
      exit 0
      ;;
    *)
      paths+=("$1")
      shift
      ;;
  esac
done
[ ${#paths[@]} -eq 0 ] && paths=(.)

for p in "${core_dirs[@]+"${core_dirs[@]}"}" "${paths[@]}"; do
  if [ ! -e "$p" ]; then
    printf 'error: path does not exist: %s\n' "$p" >&2
    exit 2
  fi
done
if [ -n "$diff_base" ] && ! git rev-parse --verify -q "$diff_base^{commit}" >/dev/null 2>&1; then
  printf 'error: --diff base is not a commit: %s\n' "$diff_base" >&2
  exit 2
fi

file_count=$(find "${paths[@]}" -type f \
  \( -name '*.rs' -o -name '*.ts' -o -name '*.tsx' -o -name '*.go' -o -name '*.py' -o -name '*.lean' -o -name '*.v' -o -name '*.dfy' -o -name '*.qnt' \) \
  -not -path '*/target/*' -not -path '*/node_modules/*' -not -path '*/.git/*' 2>/dev/null | wc -l | tr -d ' ')
printf 'scanned_files: %s\n' "$file_count"

total=0
report() { # id, description, pattern, dirs...
  local id="$1" desc="$2" pattern="$3"; shift 3
  local out
  out=$(grep -rnHE \
    --exclude-dir=target --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=.venv \
    --include='*.rs' --include='*.ts' --include='*.tsx' --include='*.go' --include='*.py' \
    --include='*.lean' --include='*.dfy' --include='*.qnt' \
    -e "$pattern" "$@" 2>/dev/null || true)
  if [ -n "$out" ]; then
    local n
    n=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
    total=$((total + n))
    printf '\n== %s: %s (%s)\n%s\n' "$id" "$desc" "$n" "$out"
  fi
}

report_core() { # id, description, pattern, dirs...
  local id="$1" desc="$2" pattern="$3"; shift 3
  local out
  out=$(grep -rnHE \
    --exclude-dir=target --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=.venv \
    --exclude-dir=tests --exclude-dir=test \
    --exclude='*_test.rs' --exclude='test_*.rs' --exclude='*_tests.rs' --exclude='tests.rs' \
    --include='*.rs' --include='*.ts' --include='*.tsx' --include='*.go' --include='*.py' \
    -e "$pattern" "$@" 2>/dev/null || true)
  if [ -n "$out" ]; then
    local n
    n=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
    total=$((total + n))
    printf '\n== %s: %s (%s)\n%s\n' "$id" "$desc" "$n" "$out"
  fi
}

report_proof() { # id, description, pattern, dirs...
  local id="$1" desc="$2" pattern="$3"; shift 3
  local out
  out=$(grep -rnHE \
    --exclude-dir=target --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=.venv \
    --include='*.lean' --include='*.v' --include='*.dfy' \
    -e "$pattern" "$@" 2>/dev/null || true)
  if [ -n "$out" ]; then
    local n
    n=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
    total=$((total + n))
    printf '\n== %s: %s (%s)\n%s\n' "$id" "$desc" "$n" "$out"
  fi
}

if [ ${#core_dirs[@]} -gt 0 ]; then
  report_core A1 "time / randomness / id generation in core" \
    'Utc::now|Local::now|SystemTime::now|Instant::now|Ulid::new|Uuid::new_v4|rand::|Date\.now|new Date\(|Math\.random|time\.Now\(|datetime\.now|uuid4\(' "${core_dirs[@]}"
  report_core A2 "I/O, env, process or stdout in core" \
    'std::fs|std::net|std::env|std::process|std::io::(stdin|stdout|stderr)|File::|OpenOptions|println!|eprintln!|print!|dbg!|\bfetch\(|os\.Open|os\.Getenv|\bopen\(' "${core_dirs[@]}"
  report_core A9 "panic / stub paths in core (review non-test lines)" \
    '\.unwrap\(\)|\.expect\(|panic!|unreachable!|todo!|unimplemented!' "${core_dirs[@]}"
  report_core A10 "type-erased or string errors in core" \
    'anyhow|Box<dyn (std::error::)?Error|Result<[^>]*, *String>' "${core_dirs[@]}"
  report_core A8 "wildcard match arms in core (tests excluded)" '^[[:space:]]*_ =>' "${core_dirs[@]}"
else
  printf 'note: no --core given; purity rules A1/A2/A9/A10 and core wildcard rule A8 skipped\n'
fi

# Constraint-evading behavior is defined in one place:
# fddd-type-model/references/boundary-defense.md section 3.
# CE covers the patterns a line scan can detect; the review checklist covers the rest.
report CE "constraint-evading suppressions" \
  '#!?\[(allow|expect)\(|cfg_attr\(.*allow|@ts-ignore|@ts-expect-error|@ts-nocheck|eslint-disable|biome-ignore|\bas any\b|# *type: *ignore|# *noqa|//nolint|-Wno-incomplete-patterns' "${paths[@]}"
report_proof CE-PROOF "proof escapes in proof files" \
  '\b(sorry|admit)\b|\{:(verify false|axiom)\}' "${paths[@]}"
report A6 "public bool fields (state flag candidates)" 'pub(\(crate\))? [a-z_]+: bool' "${paths[@]}"
report A21 "stringly-typed kinds / states" \
  'pub (kind|status|state|type_|category): String|\.(kind|status|state) == "' "${paths[@]}"
report A23 "non_exhaustive or untagged enums" 'non_exhaustive|serde\(untagged' "${paths[@]}"
report A14 "public functions taking &mut (excluding &mut self)" 'pub fn [a-z_0-9]+(<[^>]*>)?\([^)]*[^e][^l][^f]&mut |pub fn [a-z_0-9]+(<[^>]*>)?\([^)]*: &mut ' "${paths[@]}"
report A16 "role-based or vague names" \
  '(struct|enum|trait|mod|fn|class) [A-Za-z_]*(Service|Manager|Helper|Util|Utils|Processor|Info)\b|mod (types|utils|helpers|models|services)\b' "${paths[@]}"

if [ -n "$diff_base" ]; then
  diff_files=$(
    {
      git diff --relative --name-only "$diff_base"...HEAD -- "${paths[@]}" 2>/dev/null
      git diff --relative --name-only HEAD -- "${paths[@]}" 2>/dev/null
    } | sort -u | grep -E '\.(rs|ts|tsx|go|py|lean|v|dfy|qnt)$' || true
  )
  diff_hits=$(
    if [ -n "$diff_files" ]; then
      {
        git diff -U0 "$diff_base"...HEAD -- $diff_files 2>/dev/null
        git diff -U0 HEAD -- $diff_files 2>/dev/null
      } | grep -E '^\+[^+]' | grep -E '#!?\[(allow|expect)\(|@ts-ignore|@ts-expect-error|eslint-disable|\bas any\b|# *type: *ignore|# *noqa|//nolint|todo!'
    fi || true
  )
  if [ -n "$diff_hits" ]; then
    n=$(printf '%s\n' "$diff_hits" | wc -l | tr -d ' ')
    total=$((total + n))
    printf '\n== DIFF-CE: newly added constraint-evading lines since %s (%s)\n%s\n' "$diff_base" "$n" "$diff_hits"
  fi

  diff_proof=$(
    {
      git diff -U0 "$diff_base"...HEAD -- '*.lean' '*.v' '*.dfy' 2>/dev/null
      git diff -U0 HEAD -- '*.lean' '*.v' '*.dfy' 2>/dev/null
    } | grep -E '^\+[^+]' | grep -E '\b(sorry|admit)\b|\{:(verify false|axiom)\}' || true
  )
  if [ -n "$diff_proof" ]; then
    n=$(printf '%s\n' "$diff_proof" | wc -l | tr -d ' ')
    total=$((total + n))
    printf '\n== DIFF-PROOF: newly added proof escapes since %s (%s)\n%s\n' "$diff_base" "$n" "$diff_proof"
  fi

  # List verification files changed by the branch or the working tree, so a
  # reviewer can spot edits to gates, evidence, fixtures, and claims.
  verify_files=$(
    {
      git diff --relative --name-only "$diff_base"...HEAD 2>/dev/null
      git diff --relative --name-only HEAD 2>/dev/null
      git ls-files --others --exclude-standard 2>/dev/null
    } | sort -u | grep -E '(^|/)(scripts/|evals/|tests/fixtures/|fixtures/)|(^|/)(coverage|claims)\.yml$|(^|/)tests/test_[^/]+$|\.(golden|snap)$' \
      | grep -vE '(__pycache__|\.pyc$)' || true
  )
  n=$(printf '%s\n' "$verify_files" | sed '/^$/d' | wc -l | tr -d ' ')
  printf '\n== VERIFY-FILES: changed verification files since %s (%s)\n' "$diff_base" "$n"
  if [ -n "$verify_files" ]; then
    printf '%s\n' "$verify_files"
  else
    printf '(none)\n'
  fi
fi

printf '\n%s candidate(s) found.\n' "$total"
exit 0
