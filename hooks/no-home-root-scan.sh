#!/usr/bin/env bash
# Claude Code PreToolUse hook (matcher: Bash). Denies a command that walks the
# HOME ROOT itself, or that reads one of the macOS privacy-protected personal
# folders (Desktop, Documents, Downloads, Pictures, Movies, Music).
#
# Why: on macOS those folders are protected by TCC. A walk such as
#     find "$HOME" -maxdepth 4 -type d -name artifacts
# descends into them, and macOS shows one privacy prompt per protected folder.
# The command then BLOCKS until a person clicks the prompt. In an unattended
# agent run nobody is there, so the run looks hung for many minutes. When the
# agent binary is ad-hoc signed or updated often, a granted permission does
# not survive the next version and the prompts come back. Even where no prompt
# appears, a walk of the whole home directory is slow and rarely what the
# agent needs.
#
# Escape hatch: put "# home-scan-ok: <reason>" in the command.
# Disable: add "no-home-root-scan" to AGENT_GUARDS_DISABLE (comma-separated).
set -u

disabled=",$(printf '%s' "${AGENT_GUARDS_DISABLE:-}" | tr -d '[:space:]'),"
case "$disabled" in *",no-home-root-scan,"*) exit 0 ;; esac

input="$(cat)" || exit 0
command -v jq >/dev/null 2>&1 || exit 0

cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null || echo "")"
[ -n "$cmd" ] || exit 0

case "$cmd" in
  *"home-scan-ok:"*) exit 0 ;;
esac

# A heredoc BODY is data the command writes, not a path it reads. A report that
# only NAMES a protected folder must not be denied. Drop every heredoc body
# before matching, and keep the command lines around it.
cmd="$(printf '%s' "$cmd" | awk '
  {
    if (inbody) { if ($0 == term) { inbody = 0 } ; next }
    line = $0
    if (match(line, /<<-?[ \t]*[\047"]?[A-Za-z_][A-Za-z0-9_]*[\047"]?/)) {
      tag = substr(line, RSTART, RLENGTH)
      gsub(/^<<-?[ \t]*/, "", tag)
      gsub(/[\047"]/, "", tag)
      term = tag
      inbody = 1
    }
    print line
  }
')"

home="${HOME:-}"
[ -n "$home" ] || exit 0

# Normalize so "$HOME", '$HOME', $HOME, ${HOME} and ~ all compare as one
# literal path.
probe="$(printf '%s' "$cmd" | tr -d '"'"'" \
  | sed -e "s#[$]{HOME}#$home#g" -e "s#[$]HOME#$home#g" -e "s#~/#$home/#g" \
        -e "s#\([[:space:]]\)~\([[:space:]]\)#\1$home\2#g" \
        -e "s#\([[:space:]]\)~\$#\1$home#")"

emit_deny() {
  # Deny only. Never return "continue": false, so the agent can retry a
  # compliant form in the same turn.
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

scanner='(find|fd|du|ncdu|tree|rg|ag|grep|ls|wc|shasum)'

# 1. A scanner pointed at the home ROOT itself.
if printf '%s' "$probe" | grep -qE "(^|[;&|(]|&& |\| )[[:space:]]*(sudo[[:space:]]+)?(time[[:space:]]+)?${scanner}([[:space:]]+-[^[:space:]]+)*[[:space:]]+${home}([[:space:]]|/\*|$)"; then
  emit_deny "BLOCKED: do not walk the home root ($home).

On macOS, ~/Desktop, ~/Documents, ~/Downloads and the Photos library are
privacy-protected. A walk of the home root raises a privacy prompt and BLOCKS
until a person answers it, so an unattended run looks hung. Elsewhere it is
still a slow walk of everything you own.

Scope the walk to the root you need instead:
  find $home/code -maxdepth 4 -name '<what>'
  find $home/.config $home/.local/share -maxdepth 3 -name '<what>'

If you truly need the whole home tree, prune the protected folders and say why:
  find $home -maxdepth 4 \\( -path '$home/Desktop' -o -path '$home/Documents' \\
    -o -path '$home/Downloads' -o -path '$home/Pictures' -o -path '$home/Movies' \\
    -o -path '$home/Music' -o -path '$home/Library' \\) -prune -o -print \\
    2>/dev/null   # home-scan-ok: <reason>"
fi

# 2. Any direct reference to a protected personal folder.
hit="$(printf '%s' "$probe" | grep -oE "${home}/(Desktop|Documents|Downloads|Pictures|Movies|Music)" | head -1)"
if [ -n "$hit" ]; then
  emit_deny "BLOCKED: $hit is a macOS privacy-protected folder.

Reading it from an agent shell raises a privacy prompt and blocks the command
until a person clicks it. Agent work rarely belongs there.

Use a workspace path or a scratch directory instead. If the user explicitly
asked for a file in that folder, say so in the command:
  <your command>  # home-scan-ok: the user asked for this file"
fi

exit 0
