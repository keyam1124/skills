#!/usr/bin/env bash
# Heuristic scan for delta/history-relative wording and removed-feature negations
# in evergreen Markdown docs and instruction files (SKILL.md, AGENTS.md, README, docs/).
#
# Usage:
#   scan_delta.sh [--all] [--exclude <glob>]... [<path>...]
#
# Options:
#   --all             Include CHANGELOG*.md (excluded by default)
#   --exclude <glob>  Exclude matching filename glob (repeatable)
#
# Exit codes:
#   0 -> Scan completed (hits are printed as candidates; review each in context)
#   2 -> Invalid arguments or missing target path

set -u

include_all=0
extra_excludes=()
paths=()

while [ $# -gt 0 ]; do
  case "$1" in
    --all)
      include_all=1
      shift
      ;;
    --exclude)
      if [ $# -lt 2 ] || [ -z "$2" ]; then
        printf 'error: --exclude requires a filename glob\n' >&2
        exit 2
      fi
      extra_excludes+=("$2")
      shift 2
      ;;
    -h|--help)
      sed -n '2,15p' "$0"
      exit 0
      ;;
    *)
      paths+=("$1")
      shift
      ;;
  esac
done
[ ${#paths[@]} -eq 0 ] && paths=(.)

for p in "${paths[@]}"; do
  if [ ! -e "$p" ]; then
    printf 'error: path does not exist: %s\n' "$p" >&2
    exit 2
  fi
done

exclude_args=(
  --exclude-dir=target
  --exclude-dir=node_modules
  --exclude-dir=.git
  --exclude-dir=.venv
)
if [ "$include_all" -eq 0 ]; then
  exclude_args+=(--exclude='CHANGELOG*.md')
fi
for g in "${extra_excludes[@]+"${extra_excludes[@]}"}"; do
  exclude_args+=(--exclude="$g")
done

pattern='廃止|以前は|変更前|旧仕様|旧形式|から変更|の代わりに|なくなった|削除した|不要になった|は持たず|は持たない|を挟まない|\b(no longer|previously|used to|replaced by|deprecated|formerly|anymore|no more|instead of|(was|were|has been|have been) (removed|renamed|dropped))\b'

hits=$(grep -rnHE --include='*.md' "${exclude_args[@]}" -e "$pattern" "${paths[@]}" 2>/dev/null || true)

if [ -n "$hits" ]; then
  n=$(printf '%s\n' "$hits" | wc -l | tr -d ' ')
  printf '== DOC-DELTA: delta or removed-feature phrasing candidates (%s)\n%s\n\n%s candidate(s) found.\n' "$n" "$hits" "$n"
else
  printf '0 candidate(s) found.\n'
fi
exit 0
