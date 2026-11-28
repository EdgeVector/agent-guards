#!/usr/bin/env bash
# Install agent-guards for harnesses other than Claude Code (Codex, OpenCode,
# Factory, or any tool that reads <skills-dir>/<name>/SKILL.md).
#
# Claude Code users: install the plugin instead (see README.md). It wires the
# hooks for you; this script does not touch ~/.claude.
#
# What it does, and nothing else:
#   1. For each known skills folder that ALREADY EXISTS, symlink each skill
#      from this checkout into it:  <skills-dir>/<name> -> <repo>/skills/<name>
#        ${CODEX_HOME:-~/.codex}/skills
#        ~/.config/opencode/skills   ~/.config/opencode/skill
#        ~/.factory/skills
#        ~/.agents/skills
#      plus any folder given with --skills-dir.
#   2. Symlink the three helpers into the bin folder (default ~/.local/bin,
#      created if missing): json-capture, json-get, locate-file.
#
# It never overwrites: a path that exists and is not already our link is
# skipped with a warning. Running it again changes nothing. --uninstall
# removes only links that point into this checkout.
#
# The hooks are Claude Code specific. Other harnesses can run the lint program
# directly before a command:  printf '%s' "$cmd" | <repo>/bin/shell-lint
# (exit 2 means "do not run it"; the reason is on stderr).
#
# Usage: ./install.sh [--dry-run] [--uninstall] [--skills-dir DIR]... [--bin-dir DIR]
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dry_run=0
uninstall=0
bin_dir="${HOME}/.local/bin"
extra_dirs=()

usage() {
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    --uninstall) uninstall=1; shift ;;
    --skills-dir)
      [ "$#" -ge 2 ] || { usage >&2; exit 64; }
      extra_dirs+=("$2"); shift 2 ;;
    --bin-dir)
      [ "$#" -ge 2 ] || { usage >&2; exit 64; }
      bin_dir="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "install.sh: unknown argument: $1" >&2; usage >&2; exit 64 ;;
  esac
done

run() {
  if [ "$dry_run" -eq 1 ]; then
    printf '  (dry run) %s\n' "$*"
  else
    "$@"
  fi
}

# link SRC DEST: create DEST -> SRC unless something else is already there.
link() {
  local src="$1" dest="$2" current
  if [ -L "$dest" ]; then
    current="$(readlink "$dest")"
    if [ "$current" = "$src" ]; then
      printf '  ok       %s (already linked)\n' "$dest"
      return 0
    fi
    printf '  SKIP     %s is a link to %s; leaving it alone\n' "$dest" "$current" >&2
    return 0
  fi
  if [ -e "$dest" ]; then
    printf '  SKIP     %s already exists and is not our link; leaving it alone\n' "$dest" >&2
    return 0
  fi
  run ln -s "$src" "$dest"
  printf '  linked   %s -> %s\n' "$dest" "$src"
}

# unlink_ours DEST SRC: remove DEST only when it is our link to SRC.
unlink_ours() {
  local src="$1" dest="$2"
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
    run rm "$dest"
    printf '  removed  %s\n' "$dest"
  fi
}

skill_dirs=(
  "${CODEX_HOME:-$HOME/.codex}/skills"
  "$HOME/.config/opencode/skills"
  "$HOME/.config/opencode/skill"
  "$HOME/.factory/skills"
  "$HOME/.agents/skills"
)
if [ "${#extra_dirs[@]}" -gt 0 ]; then
  skill_dirs+=("${extra_dirs[@]}")
fi

helpers=(json-capture json-get locate-file)

skills=()
for d in "$repo"/skills/*/; do
  [ -f "$d/SKILL.md" ] || continue
  name="$(basename "$d")"
  skills+=("$name")
done

echo "agent-guards: $repo"

echo "Skills:"
found_dir=0
for dir in "${skill_dirs[@]}"; do
  if [ ! -d "$dir" ]; then
    printf '  absent   %s (not created; make it first if that harness should get the skills)\n' "$dir"
    continue
  fi
  found_dir=1
  for name in "${skills[@]}"; do
    if [ "$uninstall" -eq 1 ]; then
      unlink_ours "$repo/skills/$name" "$dir/$name"
    else
      link "$repo/skills/$name" "$dir/$name"
    fi
  done
done
[ "$found_dir" -eq 1 ] || echo "  no skills folder found; nothing linked"

echo "Helpers:"
if [ "$uninstall" -eq 1 ]; then
  for h in "${helpers[@]}"; do
    unlink_ours "$repo/bin/$h" "$bin_dir/$h"
  done
else
  if [ ! -d "$bin_dir" ]; then
    run mkdir -p "$bin_dir"
    printf '  created  %s\n' "$bin_dir"
  fi
  for h in "${helpers[@]}"; do
    link "$repo/bin/$h" "$bin_dir/$h"
  done
  case ":${PATH:-}:" in
    *":$bin_dir:"*) ;;
    *) printf '  note     %s is not on PATH; add it to use the helpers by name\n' "$bin_dir" ;;
  esac
fi

echo "Done."
