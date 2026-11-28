#!/usr/bin/env bash
# Claude Code PreToolUse hook (matcher: Bash). Runs bin/shell-lint on the
# command and denies it when a rule matches, with the rule's fix in the denial
# so the agent can rewrite the command in the same turn.
#
# Example of the class: an agent that cannot run a foreground `sleep` writes
# `read -t 20 < /dev/zero` as a delay. It returns at once, so the wait loop
# spins one full core for minutes. See bin/shell-lint for every rule.
#
# The shell is taken from AGENT_GUARDS_SHELL, else from $SHELL: zsh turns on
# the zsh-only rules (status, mapfile, word splitting).
#
# Fails open: bad input, no jq, or no lint program means allow.
# Escape hatch: put "# shell-lint-ok: <reason>" in the command.
# Disable: add "shell-lint" to AGENT_GUARDS_DISABLE, or "shell-lint:<rule>"
# for one rule.
set -u

disabled=",$(printf '%s' "${AGENT_GUARDS_DISABLE:-}" | tr -d '[:space:]'),"
case "$disabled" in *",shell-lint,"*) exit 0 ;; esac

input="$(cat)" || exit 0
command -v jq >/dev/null 2>&1 || exit 0

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
lint="${AGENT_GUARDS_SHELL_LINT:-$here/../bin/shell-lint}"
[ -x "$lint" ] || exit 0

cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null)" || exit 0
[ -n "$cmd" ] || exit 0

shell_kind="${AGENT_GUARDS_SHELL:-}"
if [ -z "$shell_kind" ]; then
  case "${SHELL:-}" in
    */zsh|zsh) shell_kind=zsh ;;
    *) shell_kind=bash ;;
  esac
fi

reason="$(printf '%s' "$cmd" | "$lint" --shell "$shell_kind" 2>&1 >/dev/null)"
rc=$?
[ "$rc" -eq 2 ] || exit 0

jq -n --arg r "$reason" '{
  hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "deny",
    permissionDecisionReason: $r
  }
}'
exit 0
