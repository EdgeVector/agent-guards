#!/usr/bin/env bash
# Claude Code PreToolUse hook (matcher: Bash). Denies a command that walks the
# HOME ROOT itself, filesystem root `/` or any ancestor directory of `$HOME`,
# or that reads one of the macOS privacy-protected personal folders (Desktop,
# Documents, Downloads, Pictures, Movies, Music).
#
# Why: on macOS those folders are protected by TCC. A walk such as
#     find "$HOME" -maxdepth 4 -type d -name artifacts
# or a whole-disk search such as
#     find / -type d -name "some_crate*"
# descends into `$HOME` and those personal folders, and macOS shows one privacy
# prompt per protected folder. The command then BLOCKS until a person clicks
# the prompt. In an unattended agent run nobody is there, so the run looks hung
# for many minutes. Even where no prompt appears, walking `/` or `$HOME` is
# slow and never how a dependency or source file should be located.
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

home="${HOME:-}"
[ -n "$home" ] || exit 0
home="${home%/}"
[ -n "$home" ] || exit 0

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

escape_ere() {
  printf '%s' "$1" | sed -e 's/[][\.*^$+?(){}|]/\\&/g'
}

home_esc="$(escape_ere "$home")"

# Collect strict ancestors of $home above it (e.g. parent dir of $home and `/`)
# dynamically so no machine-specific paths appear in source.
anc_core="/+|/\\."
py_anc_core="/+"
cur="$home"
while [ -n "$cur" ] && [ "$cur" != "/" ]; do
  cur="$(dirname "$cur")"
  [ -n "$cur" ] || break
  if [ "$cur" != "/" ]; then
    cur_esc="$(escape_ere "$cur")"
    anc_core="${anc_core}|${cur_esc}(/+|/\\.)?"
    py_anc_core="${py_anc_core}|${cur_esc}/?"
  fi
done

# Check raw command (including heredocs) for recursive Python walks rooted at
# `/`, an ancestor of `$HOME`, or `$HOME` itself.
py_walk_re='\.rglob\(|os\.walk\(|\.glob\([^)]*\*\*|glob\.i?glob\([^)]*\*\*'
py_root_re="Path\\([[:space:]]*\\\\?['\"](${py_anc_core}|${home_esc}/?)\\\\?['\"][[:space:]]*\\)|os\\.walk\\([[:space:]]*\\\\?['\"](${py_anc_core}|${home_esc}/?)\\\\?['\"]|glob\\.i?glob\\([[:space:]]*\\\\?['\"](${py_anc_core}|${home_esc})/\\*\\*"
if printf '%s' "$cmd" | grep -qE "$py_walk_re" && printf '%s' "$cmd" | grep -qE "$py_root_re"; then
  emit_deny "BLOCKED: recursive Python walk from /, an ancestor of $home, or $home itself.

Walking from / or above $home descends into $home/Desktop, $home/Documents, and
$home/Downloads, triggering macOS TCC privacy prompts and blocking unattended
runs.

Scope the lookup to code or package-cache directories instead:
  find $home/code -maxdepth 4 -name '<what>'
  find \${CARGO_HOME:-$home/.cargo}/registry/src -maxdepth 4 -name '<what>'"
fi

# A heredoc BODY is data the command writes, not a path it reads. A report that
# only NAMES a protected folder must not be denied. Drop every heredoc body
# before matching shell commands, and keep the command lines around it.
stripped="$(printf '%s' "$cmd" | awk '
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

# Expand $HOME / ${HOME} / ~ to the literal $home path while preserving quotes
# so quoted regexes such as `grep -nE '/|needle' file` never look like `/` + `|`.
hline="$(printf '%s' "$stripped" | sed \
  -e "s#\${HOME}#$home#g" -e "s#\$HOME#$home#g" -e "s#~/#$home/#g" \
  -e "s#\"~\"#\"$home\"#g" -e "s#'~'#'$home'#g" \
  -e "s#\([[:space:]]\)~\([[:space:]]\)#\1$home\2#g" \
  -e "s#\([[:space:]]\)~\$#\1$home#" \
  -e "s#^~\([[:space:]/]\)#$home\1#" -e "s#^~\$#$home#")"

anchor='(^|[;&|(]|&& |\| |(^|[^[:alnum:]_])(do|then|else|elif)[[:space:]])'
prefix="${anchor}[[:space:]]*(sudo[[:space:]]+)?(time[[:space:]]+)?"
flag_seq='([[:space:]]+-[^[:space:]]+)*'
pat_arg="(\"[^\"]*\"|'[^']*'|[^-[:space:]][^[:space:]]*)"
trail='([[:space:]]|[;&|)]|/\*|$)'

home_tok="(\"${home_esc}/?\"|'${home_esc}/?'|${home_esc}/?)"
anc_tok="(\"(${anc_core})\"|'(${anc_core})'|(${anc_core}))"

home_scanners='(find|bfs|fd|du|ncdu|tree|rg|ag|grep|ls|wc|shasum)'
home_pat_scanners='(fd|rg|ag|grep|egrep|fgrep)'
anc_walk_scanners='(find|bfs|fd|du|ncdu|tree|rg|ag)'
anc_pat_scanners='(fd|rg|ag)'

# 1. A scanner pointed at the home ROOT itself.
if printf '%s' "$hline" | grep -qE "${prefix}${home_scanners}${flag_seq}[[:space:]]+${home_tok}${flag_seq}${trail}" \
  || printf '%s' "$hline" | grep -qE "${prefix}${home_pat_scanners}${flag_seq}[[:space:]]+${pat_arg}${flag_seq}[[:space:]]+${home_tok}${flag_seq}${trail}"; then
  emit_deny "BLOCKED: do not walk the home root ($home).

On macOS, ~/Desktop, ~/Documents, ~/Downloads and the Photos library are
privacy-protected. A walk of the home root raises a privacy prompt and BLOCKS
until a person answers it, so an unattended run looks hung. Elsewhere it is
still a slow walk of everything you own.

Scope the walk to the code or package-cache directory you need instead:
  find $home/code -maxdepth 4 -name '<what>'
  find \${CARGO_HOME:-$home/.cargo}/registry/src -maxdepth 4 -name '<what>'
  find $home/.config $home/.local/share -maxdepth 3 -name '<what>'

If you truly need the whole home tree, prune the protected folders and say why:
  find $home -maxdepth 4 \\( -path '$home/Desktop' -o -path '$home/Documents' \\
    -o -path '$home/Downloads' -o -path '$home/Pictures' -o -path '$home/Movies' \\
    -o -path '$home/Music' -o -path '$home/Library' \\) -prune -o -print \\
    2>/dev/null   # home-scan-ok: <reason>"
fi

# 2. A recursive walker pointed at `/` or any strict ancestor of `$home` (which
#    descends into `$home` and its macOS TCC-protected personal folders).
if printf '%s' "$hline" | grep -qE "${prefix}${anc_walk_scanners}${flag_seq}[[:space:]]+${anc_tok}([[:space:]]|[;&|)]|$)" \
  || printf '%s' "$hline" | grep -qE "${prefix}${anc_pat_scanners}${flag_seq}[[:space:]]+${pat_arg}${flag_seq}[[:space:]]+${anc_tok}([[:space:]]|[;&|)]|$)" \
  || printf '%s' "$hline" | grep -qE "${prefix}(/usr/bin/)?e?grep${flag_seq}[[:space:]]+(--recursive|-[a-zA-Z]*[rR][a-zA-Z]*)${flag_seq}[[:space:]]+${pat_arg}${flag_seq}[[:space:]]+${anc_tok}([[:space:]]|[;&|)]|$)" \
  || printf '%s' "$hline" | grep -qE "${prefix}ls${flag_seq}[[:space:]]+-[a-zA-Z]*R[a-zA-Z]*${flag_seq}[[:space:]]+${anc_tok}([[:space:]]|[;&|)]|$)"; then
  emit_deny "BLOCKED: do not walk filesystem root (/) or an ancestor of $home.

Walking / or a parent directory of $home descends into $home/Desktop,
$home/Documents, and $home/Downloads. On macOS that raises TCC privacy prompts
and blocks unattended workers, while scanning the entire disk.

Scope the lookup to code or package-cache directories instead:
  find $home/code -maxdepth 4 -name '<what>'
  find \${CARGO_HOME:-$home/.cargo}/registry/src \${CARGO_HOME:-$home/.cargo}/git/checkouts -maxdepth 4 -name '<what>'
  find $home/.config $home/.local/share -maxdepth 4 -name '<what>'

If a bounded root check is deliberate and prunes $home, explain why:
  <your command>   # home-scan-ok: <reason>"
fi

# 3. Any direct reference to a protected personal folder.
probe="$(printf '%s' "$hline" | tr -d '"'"'")"
hit="$(printf '%s' "$probe" | grep -oE "${home_esc}/(Desktop|Documents|Downloads|Pictures|Movies|Music)" | head -1)"
if [ -n "$hit" ]; then
  emit_deny "BLOCKED: $hit is a macOS privacy-protected folder.

Reading it from an agent shell raises a privacy prompt and blocks the command
until a person clicks it. Agent work rarely belongs there.

Use a workspace path or a scratch directory instead. If the user explicitly
asked for a file in that folder, say so in the command:
  <your command>  # home-scan-ok: the user asked for this file"
fi

exit 0
