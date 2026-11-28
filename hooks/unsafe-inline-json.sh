#!/usr/bin/env bash
# Claude Code PreToolUse hook (matcher: Bash). Denies two JSON-handling shapes
# that agents write often and that fail often:
#
#   1. A machine-readable JSON stream with stderr merged into it before a
#      parser reads it:   <cmd> --json 2>&1 | jq .
#      A warning or progress line becomes byte 1 of the parser input, and jq
#      fails with "Invalid numeric literal". The agent then debugs the wrong
#      thing.
#   2. Inline JSON parsing through shell-quoted programs:
#      node -e '...JSON.parse...', python -c '...json.loads...', or a Python
#      f-string with a ["..."] index inside -c. The nested quoting breaks in
#      ways that are hard to see.
#
# The merged-stream check is STATEMENT-SCOPED. An earlier version grepped the
# whole command for three independent signals and ANDed them, with nothing
# tying the redirect to the command that produced the JSON and nothing telling
# shell syntax from prose. A safe script that silenced one command and, further
# down, wrote JSON to a file with stderr kept separate was denied anyway.
#
# Now heredoc bodies, comments and quoted strings are removed first, the input
# is split into statements, and a statement is only a hit when the merged
# stream IS the machine-readable stream and a parser actually consumes it -- in
# the same pipeline, or through a file that a later parser reads.
#
# Escape hatch: put "# json-guard-ok: <reason>" in the command (merged-stream
# check only).
# Disable: add "unsafe-inline-json" to AGENT_GUARDS_DISABLE.
set -u

disabled=",$(printf '%s' "${AGENT_GUARDS_DISABLE:-}" | tr -d '[:space:]'),"
case "$disabled" in *",unsafe-inline-json,"*) exit 0 ;; esac

input="$(cat)" || exit 0
command -v jq >/dev/null 2>&1 || exit 0
command -v awk >/dev/null 2>&1 || exit 0

tool="$(printf '%s' "$input" | jq -r '.tool_name // ""' 2>/dev/null || echo "")"
[ "$tool" = "Bash" ] || exit 0

cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null || echo "")"
[ -n "$cmd" ] || exit 0

emit_deny() {
  # Deny the tool call and surface the reason, but never halt the session:
  # "continue": false ends the whole agent turn on every violation. Deny alone
  # lets the agent retry a compliant form.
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

# Remove heredoc bodies and comments so document text is never read as shell
# syntax. mode=strip also blanks quoted-string contents, for matchers that only
# need command position; mode=keep preserves them, for matchers whose true
# positive lives inside the quotes (node -e "...JSON.parse...").
sanitize() {
  awk -v mode="$1" -v SQ="'" -v DQ='"' '
  function isword(ch) { return ch ~ /[A-Za-z0-9_]/ }
  {
    line = $0
    if (hd) {
      t = line
      sub(/^[ \t]+/, "", t)
      sub(/[ \t]+$/, "", t)
      if (t == hdword) { hd = 0; hdword = "" }
      print ""
      next
    }
    out = ""
    n = length(line)
    i = 1
    pending = ""
    while (i <= n) {
      c = substr(line, i, 1)
      if (q == 1) {
        if (c == SQ) q = 0
        out = out (mode == "strip" ? " " : c)
        i++
        continue
      }
      if (q == 2) {
        if (c == "\\") {
          out = out (mode == "strip" ? "  " : c substr(line, i + 1, 1))
          i += 2
          continue
        }
        if (c == DQ) q = 0
        out = out (mode == "strip" ? " " : c)
        i++
        continue
      }
      if (c == "\\") {
        out = out c substr(line, i + 1, 1)
        i += 2
        continue
      }
      if (c == "#" && (i == 1 || substr(line, i - 1, 1) ~ /[ \t;&|(]/)) break
      if (c == SQ) { q = 1; out = out (mode == "strip" ? " " : c); i++; continue }
      if (c == DQ) { q = 2; out = out (mode == "strip" ? " " : c); i++; continue }
      if (c == "<" && substr(line, i + 1, 1) == "<") {
        if (substr(line, i + 2, 1) == "<") { out = out "   "; i += 3; continue }
        j = i + 2
        if (substr(line, j, 1) == "-") j++
        while (substr(line, j, 1) == " " || substr(line, j, 1) == "\t") j++
        qc = ""
        ch = substr(line, j, 1)
        if (ch == SQ || ch == DQ) { qc = ch; j++ }
        w = ""
        while (j <= n) {
          ch = substr(line, j, 1)
          if (isword(ch)) { w = w ch; j++ } else break
        }
        if (qc != "" && substr(line, j, 1) == qc) j++
        if (w != "") { pending = w; out = out " "; i = j; continue }
        out = out "  "
        i += 2
        continue
      }
      out = out c
      i++
    }
    print out
    if (pending != "") { hd = 1; hdword = pending }
  }
  '
}

# Report a genuinely merged machine-readable stream. Prints
# "<kind>\001<statement>" for the first hit, nothing when the input is clean.
analyze_merged() {
  awk '
  function trim(x) { sub(/^[ \t]+/, "", x); sub(/[ \t]+$/, "", x); return x }
  function is_parser(seg) {
    return seg ~ /^[ \t]*(jq|json-get)([ \t]|$)/
  }
  function has_parser(seg) {
    return seg ~ /(^|[ \t;&|\/])(jq|json-get)([ \t]|$)/
  }
  { all = all $0 "\n" }
  END {
    gsub(/&>>/, " __MERGE_OUT__ ", all)
    gsub(/&>/, " __MERGE_OUT__ ", all)
    gsub(/2>&1/, " __MERGE_ERR__ ", all)
    gsub(/>&/, " __REDIR_FD__ ", all)
    gsub(/&&/, "\001", all)
    gsub(/\|\|/, "\001", all)
    gsub(/;/, "\001", all)
    gsub(/\n/, "\001", all)
    gsub(/&/, "\001", all)
    ns = split(all, stmts, "\001")
    pcount = 0
    for (s = 1; s <= ns; s++) {
      st = stmts[s]
      if (st !~ /__MERGE_ERR__/ && st !~ /__MERGE_OUT__/) continue
      if (st !~ /--json/) continue
      # The merged stream feeds a parser directly, in this pipeline.
      np = split(st, segs, "|")
      for (p = 2; p <= np; p++) {
        if (is_parser(segs[p])) {
          printf "pipe\001%s\n", trim(st)
          exit
        }
      }
      # Otherwise remember where the merged JSON lands. /dev/null has no
      # consumer, so silencing a command is never a hit.
      t2 = st
      gsub(/>>/, " __GTGT__ ", t2)
      gsub(/>/, " __GT__ ", t2)
      nt = split(t2, toks, /[ \t]+/)
      for (k = 1; k <= nt; k++) {
        if (toks[k] == "__GT__" || toks[k] == "__GTGT__" || toks[k] == "__MERGE_OUT__") {
          f = toks[k + 1]
          if (f != "" && f != "/dev/null") { pcount++; poison[pcount] = f }
        }
      }
    }
    if (pcount == 0) exit
    # A later parser reading one of those files gets the warnings too.
    for (s = 1; s <= ns; s++) {
      st = stmts[s]
      if (!has_parser(st)) continue
      t2 = st
      gsub(/>>/, " __GTGT__ ", t2)
      gsub(/>/, " __GT__ ", t2)
      nt = split(t2, toks, /[ \t]+/)
      for (k = 1; k <= nt; k++) {
        for (p = 1; p <= pcount; p++) {
          if (toks[k] == poison[p]) {
            printf "file\001%s\n", trim(st)
            exit
          }
        }
      }
    }
  }
  '
}

syntax_only="$(printf '%s' "$cmd" | sanitize strip)"
command_pos="$(printf '%s' "$cmd" | sanitize keep)"

matches_node_json=0
matches_python_json=0
matches_python_fstring_index=0

if printf '%s' "$command_pos" | grep -qE '(^|[[:space:];&|])node[[:space:]]+(-[[:alnum:]]*[e][[:alnum:]]*|-e)[[:space:]]' \
  && printf '%s' "$command_pos" | grep -q 'JSON\.parse'; then
  matches_node_json=1
fi

if printf '%s' "$command_pos" | grep -qE '(^|[[:space:];&|])python3?[[:space:]]+(-[[:alnum:]]*[c][[:alnum:]]*|-c)[[:space:]]' \
  && printf '%s' "$command_pos" | grep -qE 'json\.loads?\('; then
  matches_python_json=1
fi

if printf '%s' "$command_pos" | grep -qE '(^|[[:space:];&|])python3?[[:space:]]+(-[[:alnum:]]*[c][[:alnum:]]*|-c)[[:space:]]' \
  && printf '%s' "$command_pos" | grep -qE 'f["'\''][^"'\'']*\[\\?["'\''][^"'\'']+\\?["'\'']\]'; then
  matches_python_fstring_index=1
fi

# Audited escape hatch: a reason is required.
#   <command> --json 2>&1 | jq .   # json-guard-ok: <why the merge is correct>
merged_hit=""
if ! printf '%s' "$cmd" | grep -qE 'json-guard-ok:[[:space:]]*[^[:space:]]'; then
  merged_hit="$(printf '%s' "$syntax_only" | analyze_merged)"
fi

if [ -n "$merged_hit" ]; then
  merged_kind="${merged_hit%%$'\001'*}"
  merged_stmt="${merged_hit#*$'\001'}"
  if [ "$merged_kind" = "pipe" ]; then
    merged_how="that merged stream is piped straight into a JSON parser"
  else
    merged_how="that merged stream is written to a file a later JSON parser reads"
  fi
  emit_deny "BLOCKED: stderr is being merged into machine-readable JSON before parsing.

Matched statement: $merged_stmt

It carries --json and merges stderr into stdout, and $merged_how. Warnings or progress text then become byte 1 of the parser input, and jq fails with 'Invalid numeric literal'.

Keep the streams separate: write stdout to the JSON pipe or file and stderr to its own file (or leave stderr visible).

Easiest fix, capture then parse:
  json-capture \"\${TMPDIR:-/tmp}/data.json\" -- <command> --json
  jq . \"\${TMPDIR:-/tmp}/data.json\"
json-capture writes stdout to the file and stderr to <file>.err, reports whether the capture parsed, and exits with the command's status.

Or by hand: <command> --json >data.json 2>command.err; jq . data.json

Only this statement was matched; a merged redirect on another command in the same script is not a hit. If the merge really is correct here, add a reason: # json-guard-ok: <why>"
fi

if [ "$matches_node_json" -eq 0 ] && [ "$matches_python_json" -eq 0 ] && [ "$matches_python_fstring_index" -eq 0 ]; then
  exit 0
fi

emit_deny "BLOCKED: unsafe inline JSON parsing in Bash.

This command uses node -e / python -c with JSON.parse, json.load/json.loads, or a fragile f-string [\"...\"] index. The nested shell quoting breaks in ways that are hard to see.

Easiest fix, capture then parse with jq:
  json-capture \"\${TMPDIR:-/tmp}/data.json\" -- <command> --json
  jq . \"\${TMPDIR:-/tmp}/data.json\"

For one field: <command> --json | json-get .field
For richer parsing, write a small .py file in a scratch directory and run the file. Avoid -c / -e JSON quoting."
