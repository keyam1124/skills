#!/usr/bin/env bash
# Link every skill in this repository into the user-level skill directories.
#
# Usage: ./install.sh [--uninstall]
#   ~/.agents/skills/<name>  -> <this repo>/<name>     (read by Codex, Pi and other harnesses)
#   ~/.claude/skills/<name>  -> ../../.agents/skills/<name>   (read by Claude Code)
# A skill is a top-level directory with a SKILL.md. Existing entries that are not
# links into this repository are left untouched and reported; the script then exits 1.
# --uninstall removes only the links that point into this repository.
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd -P)"
AGENTS="$HOME/.agents/skills"
CLAUDE="$HOME/.claude/skills"
mode=install
case "${1:-}" in
  '') ;;
  --uninstall) mode=uninstall ;;
  *) echo "usage: $0 [--uninstall]" >&2; exit 2 ;;
esac

conflict=0
mkdir -p "$AGENTS" "$CLAUDE"
for skill in "$REPO"/*/SKILL.md; do
  name="$(basename "$(dirname "$skill")")"
  # Each pair: link path, target to write, physical directory the link must resolve to.
  for pair in "$AGENTS/$name|$REPO/$name" "$CLAUDE/$name|../../.agents/skills/$name"; do
    link="${pair%%|*}" target="${pair#*|}"
    ours=0
    if [ -L "$link" ] && [ "$(cd "$link" 2>/dev/null && pwd -P)" = "$REPO/$name" ]; then
      ours=1
    fi
    if [ "$mode" = uninstall ]; then
      if [ "$ours" = 1 ]; then rm "$link"; echo "removed $link"; fi
      continue
    fi
    if [ "$ours" = 1 ]; then
      continue
    elif [ -e "$link" ] || [ -L "$link" ]; then
      echo "skip $link: exists and does not point to $REPO/$name" >&2
      conflict=1
    else
      ln -s "$target" "$link"
      echo "linked $link -> $target"
    fi
  done
done
exit "$conflict"
