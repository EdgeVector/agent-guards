#!/usr/bin/env bash
# Claude Code PreToolUse hook (matcher: Bash). Denies a command whose OUTPUT
# REDIRECT target is in the same directory as a GLOB argument read in the same
# command, and whose name the glob would match. That is the shape that lets
# `cat` read its own output while it writes it.
#
# Why:
#   { cat <<F ...; cat /tmp/notes_*.md; } > /tmp/notes_final_$$.md
# The `{ ... } > file` group creates or truncates the redirect target BEFORE
# the inner glob expands. When the target's name also matches the glob, the
# command reads from a file that is also its own stdout, and the file grows
# without end. One such scratch file grew to tens of gigabytes in minutes and
# nearly filled the volume, which takes down every process that shares it.
#
# Detects: a `>` / `>>` redirect target and a glob argument (contains `*` or
# `?`) in the same directory, where the target's basename starts with the
# glob's literal prefix (before its first wildcard) and ends with its literal
# suffix (after its last wildcard).
#
# Escape hatch: put "# scratch-glob-ok: <reason>" in the command.
# Disable: add "scratch-glob-self-match" to AGENT_GUARDS_DISABLE.
set -u

disabled=",$(printf '%s' "${AGENT_GUARDS_DISABLE:-}" | tr -d '[:space:]'),"
case "$disabled" in *",scratch-glob-self-match,"*) exit 0 ;; esac

input="$(cat)" || exit 0
command -v jq >/dev/null 2>&1 || exit 0

cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null || echo "")"
[ -n "$cmd" ] || exit 0

case "$cmd" in
  *"scratch-glob-ok:"*) exit 0 ;;
esac

emit_deny() {
  local reason="$1"
  jq -n --arg r "$reason" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: $r
    }
  }' 2>/dev/null && exit 0
  printf '%s\n' "$reason" >&2
  exit 2
}

# Redirect targets: a `>` or `>>` NOT immediately preceded by a digit or `&`
# (so 2> and &> fd redirects are skipped), then optional whitespace, an
# optional opening quote, and the path token.
targets="$(printf '%s' "$cmd" \
  | grep -oE '([^0-9&[:alnum:]]|^)>{1,2}[[:space:]]*"?[^ "'"'"'|&;<>]+' \
  | sed -E 's/^.?>{1,2}[[:space:]]*"?//' \
  | sed -E 's/[;|&(){}[:space:]]+$//')"

# Glob arguments: whitespace-delimited tokens that contain both a `/` and a
# glob metacharacter, quotes stripped.
globs="$(printf '%s\n' "$cmd" | sed -E 's/[[:space:];|&(){}<>]+/\n/g' | grep -E '/' | grep -E '[*?]' | tr -d "\"'")"

[ -n "$targets" ] && [ -n "$globs" ] || exit 0

while IFS= read -r target; do
  [ -n "$target" ] || continue
  case "$target" in */*) : ;; *) continue ;; esac
  t_dir="${target%/*}"
  t_base="${target##*/}"
  while IFS= read -r glob; do
    [ -n "$glob" ] || continue
    g_dir="${glob%/*}"
    [ "$g_dir" = "$t_dir" ] || continue
    g_base="${glob##*/}"
    prefix="${g_base%%[*?]*}"
    suffix="${g_base##*[*?]}"
    case "$t_base" in
      "$prefix"*"$suffix")
        emit_deny "BLOCKED: the output redirect target may match a glob read in the same command:
  redirect target: $target
  glob argument:   $glob

The \`{ ... } > file\` group creates or truncates the redirect target BEFORE the
inner glob expands. If the target's name also matches that glob, the command
reads from a file that is also its own stdout, and the file grows without end.

Use a fresh scratch directory per run, so no read glob can match a write target:
  workdir=\$(mktemp -d \"\${TMPDIR:-/tmp}/scratch.XXXXXX\")
  # write new files under \$workdir; glob only the old files

If this is deliberate and safe, say why:
  <your command>  # scratch-glob-ok: <reason>"
        ;;
    esac
  done <<<"$globs"
done <<<"$targets"

exit 0
