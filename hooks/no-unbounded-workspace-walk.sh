#!/usr/bin/env bash
# Claude Code PreToolUse hook (matcher: Bash). Denies a command that walks a
# WORKSPACE ROOT with no depth bound.
#
# Why: a workspace root such as ~/code often holds dozens of checkouts, each
# with build trees (target/, node_modules/, .venv/) of hundreds of thousands of
# files. An agent that needs one config file reaches for
#     find ~/code -name settings.toml
# or, inside a Python heredoc,
#     (Path.home() / "code").rglob("settings.toml")
# The walk takes minutes, the tool call times out, and the timeout reads as a
# product failure. The cost is extra rewrite rounds and stale failure reports.
#
# Two shapes are denied:
#   1. `find` / `fd` / `tree` / recursive `grep` whose root is a workspace root
#      and whose command carries no -maxdepth / --max-depth / -d N / -L N.
#   2. A Python recursive walk (`.rglob(`, `os.walk(`, `glob("**")`) anywhere in
#      the command, heredoc bodies included, together with a workspace root,
#      `Path.home()` or `expanduser(` in the same command.
#
# Workspace roots (first match wins):
#   1. AGENT_GUARDS_WORKSPACE_ROOTS   colon-separated list of directories
#   2. ${XDG_CONFIG_HOME:-$HOME/.config}/agent-guards/workspace-roots
#                                     one directory per line, # comments allowed
#   3. defaults: $HOME/code $HOME/src $HOME/projects $HOME/repos
# A leading ~ or $HOME in a configured root is expanded. A root matches only as
# the walk's own root (with or without a trailing slash), not its children.
#
# Escape hatch: put "# walk-ok: <reason>" in the command.
# Disable: add "no-unbounded-workspace-walk" to AGENT_GUARDS_DISABLE.
set -u

disabled=",$(printf '%s' "${AGENT_GUARDS_DISABLE:-}" | tr -d '[:space:]'),"
case "$disabled" in *",no-unbounded-workspace-walk,"*) exit 0 ;; esac

input="$(cat)" || exit 0
command -v jq >/dev/null 2>&1 || exit 0

cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null || echo "")"
[ -n "$cmd" ] || exit 0

case "$cmd" in
  *"walk-ok:"*) exit 0 ;;
esac

home="${HOME:-}"
[ -n "$home" ] || exit 0

# ---- Resolve the workspace roots ------------------------------------------
raw_roots=()
conf="${XDG_CONFIG_HOME:-$home/.config}/agent-guards/workspace-roots"
if [ -n "${AGENT_GUARDS_WORKSPACE_ROOTS:-}" ]; then
  IFS=':' read -r -a raw_roots <<<"$AGENT_GUARDS_WORKSPACE_ROOTS"
elif [ -f "$conf" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"
    line="$(printf '%s' "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    [ -n "$line" ] && raw_roots+=("$line")
  done <"$conf"
else
  raw_roots=("$home/code" "$home/src" "$home/projects" "$home/repos")
fi

roots_alt=""
for r in ${raw_roots[@]+"${raw_roots[@]}"}; do
  [ -n "$r" ] || continue
  case "$r" in
    \~) r="$home" ;;
    \~/*) r="$home/${r#\~/}" ;;
    '$HOME') r="$home" ;;
    '$HOME/'*) r="$home/${r#\$HOME/}" ;;
  esac
  while [ "${#r}" -gt 1 ] && [ "${r%/}" != "$r" ]; do r="${r%/}"; done
  # The home directory itself is the no-home-root-scan guard's job.
  [ "$r" = "$home" ] && continue
  esc="$(printf '%s' "$r" | sed -e 's/[][\.*^$+?(){}|]/\\&/g')"
  if [ -z "$roots_alt" ]; then roots_alt="$esc"; else roots_alt="$roots_alt|$esc"; fi
done
[ -n "$roots_alt" ] || exit 0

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

# Normalize so "$HOME", '$HOME', $HOME, ${HOME} and ~ all compare as one
# literal path. Every copy goes through the same pipeline, so no copy gains or
# loses a line.
normalize() {
  printf '%s' "$1" | tr -d '"'"'" \
    | sed -e "s#[$]{HOME}#$home#g" -e "s#[$]HOME#$home#g" -e "s#~/#$home/#g" \
          -e "s#\([[:space:]]\)~\([[:space:]]\)#\1$home\2#g" \
          -e "s#\([[:space:]]\)~\$#\1$home#"
}

# ---- Shape 2: a recursive Python walk --------------------------------------
# Checked on the RAW command, because a heredoc body is exactly where an inline
# Python walk lives.
walk_re='\.rglob\(|os\.walk\(|\.glob\([^)]*\*\*|glob\.i?glob\([^)]*\*\*'
hint_re="Path\\.home\\(\\)|expanduser\\(|${roots_alt}"
if printf '%s' "$cmd" | grep -qE "$walk_re" && normalize "$cmd" | grep -qE "$hint_re"; then
  emit_deny "BLOCKED: a recursive Python walk over a workspace root or the home directory.

rglob / os.walk / glob('**') from a workspace root crosses every checkout and
its build trees. It can take minutes, the tool call times out, and the timeout
reads as a product failure.

Resolve the file with a bounded lookup instead:
  locate-file --name <file> --env <VAR> \\
    --candidate <known path> --root <one repo> --maxdepth 3
or accept the path as an explicit --flag or environment variable.

If the walk is deliberate, bound it and say why:
  <your command>  # walk-ok: <reason>"
fi

# ---- Shape 1: an unbounded find / fd / tree / grep -r ----------------------
# Heredoc bodies are removed first: a body is data the command writes, not a
# path it walks.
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

# A quote- and comment-blanked copy of the same text. Only the SCANNER regex
# reads it; the ROOT and DEPTH regexes read the original.
#
# Why: "find" and "tree" are ordinary English words. Prose in a commit message
# or a note ("could not find the file in ~/code") must not count as a walk.
# The asymmetry matters: a real hazard quotes the PATH far more often than the
# scanner (find "$HOME/code" -name x), so blanking before the ROOT match would
# turn the main true positive into a false negative.
#
# `&`, `|` and `;` are never blanked, so the segment split below lands on the
# same offsets in both copies and the two streams stay aligned line for line.
blanked="$(printf '%s' "$stripped" | awk '
  function emit(c) { out = out c }
  BEGIN { q = 0 }
  {
    out = ""; incomment = 0; n = length($0)
    for (i = 1; i <= n; i++) {
      c = substr($0, i, 1)
      if (c == "&" || c == "|" || c == ";") { emit(c); continue }
      if (incomment) { emit(" "); continue }
      if (q == 0) {
        if (c == "\\") { emit(c); i++; if (i <= n) emit(substr($0, i, 1)); continue }
        if (c == "\047") { emit(" "); q = 1; continue }
        if (c == "\"") { emit(" "); q = 2; continue }
        if (c == "#" && (i == 1 || substr($0, i - 1, 1) ~ /[ \t]/)) { incomment = 1; emit(" "); continue }
        emit(c); continue
      }
      if (q == 1) {
        if (c == "\047") { q = 0 }
        emit(" "); continue
      }
      if (c == "\\") { emit(" "); i++; if (i <= n) emit(" "); continue }
      if (c == "\"") { q = 0 }
      emit(" ")
    }
    print out
  }
')"

# A wrapper that takes a command as a STRING argument runs what it is handed,
# so inside one the quotes are not prose: `bash -c "find ~/code -name x"` must
# stay denied.
exec_wrapper_re='(^|[[:space:]])(eval|(ba|z|k|da)?sh([[:space:]]+-[A-Za-z]+)*[[:space:]]+-[A-Za-z]*c)([[:space:]]|$)'

probe="$(normalize "$stripped")"
probe_blank="$(normalize "$blanked")"

# Recursive grep is included because grep has no depth flag at all; the
# bounded form is `rg --max-depth N` or a bounded `find`. rg itself is not
# matched.
scanner_re='(^|[[:space:]])(sudo[[:space:]]+)?(time[[:space:]]+)?((find|bfs|fd|tree)[[:space:]]|(/usr/bin/)?e?grep[[:space:]]+(--recursive|-[a-zA-Z]*[rR][a-zA-Z]*)[[:space:]])'
roots_re="(^|[[:space:]])(${roots_alt})/?([[:space:]]|\$)"
depth_re='-maxdepth|--max-depth|(^|[[:space:]])-(d|L)[[:space:]]*[0-9]'

# One segment per simple command, so a bounded find on one side of a pipe does
# not excuse an unbounded one on the other.
segment() { printf '%s\n' "$1" | sed -e 's/&&/\n/g' -e 's/||/\n/g' -e 's/|/\n/g' -e 's/;/\n/g'; }
segs_o="$(segment "$probe")"
segs_b="$(segment "$probe_blank")"

# If the two copies disagree on the segment count, the pairing is meaningless:
# read the scanner off the original, which over-denies rather than under-denies.
if [ "$(printf '%s\n' "$segs_b" | wc -l)" != "$(printf '%s\n' "$segs_o" | wc -l)" ]; then
  segs_b="$segs_o"
fi

hit=""
while IFS= read -r bseg && IFS= read -r oseg; do
  sseg="$bseg"
  if printf '%s' "$oseg" | grep -qE "$exec_wrapper_re"; then
    sseg="$oseg"
  fi
  printf '%s' "$sseg" | grep -qE "$scanner_re" || continue
  printf '%s' "$oseg" | grep -qE "$roots_re" || continue
  printf '%s' "$oseg" | grep -qE -- "$depth_re" && continue
  hit="$oseg"
  break
done < <(paste -d '\n' <(printf '%s\n' "$segs_b") <(printf '%s\n' "$segs_o"))

if [ -n "$hit" ]; then
  emit_deny "BLOCKED: unbounded walk of a workspace root:
  $hit

A workspace root holds many checkouts and their build trees. A depth-free walk
can take minutes, the tool call times out, and the timeout reads as a product
failure.

Bound it:
  find <root> -maxdepth 3 -name <file>
  fd --max-depth 3 <file> <root>
  rg --max-depth 3 --max-filesize 1M <pattern> <root>   (grep has NO depth flag)
or resolve the file without a walk:
  locate-file --name <file> --env <VAR> --candidate <known path> \\
    --root <one repo> --maxdepth 3

If the full walk is deliberate, say why:
  <your command>  # walk-ok: <reason>

Workspace roots come from AGENT_GUARDS_WORKSPACE_ROOTS, or
\${XDG_CONFIG_HOME:-~/.config}/agent-guards/workspace-roots."
fi

exit 0
