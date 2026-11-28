# agent-guards

Guards, helpers and skills for AI coding agents. Each guard came from a real
failure that kept coming back when the rule lived only in a prompt. A check at
the point where the command runs stopped it.

- **Guards** are Claude Code `PreToolUse` hooks on the Bash tool. A guard
  denies a known-bad command before it runs and hands the agent the fixed form
  in the denial, so the agent can rewrite it in the same turn. Guards never
  stop the session, and they fail open (no `jq`, bad input: allow).
- **Helpers** are three small commands the guards point to.
- **Skills** are six working procedures in `SKILL.md` form.

Nothing here needs a database, a service, or an account. It needs `bash`,
`jq` and `python3`.

## Guards

| Guard | Stops | Why |
|---|---|---|
| `no-home-root-scan` | `find`, `du`, `rg`, `grep -r`, `ls` ... pointed at `$HOME` itself, or any read of `~/Desktop`, `~/Documents`, `~/Downloads`, `~/Pictures`, `~/Movies`, `~/Music` | On macOS those folders are privacy-protected. The walk raises a privacy prompt and **blocks until a person clicks it**, so an unattended run looks hung for many minutes, and the prompts return after every agent update. |
| `no-unbounded-workspace-walk` | `find` / `fd` / `tree` / `grep -r` over a workspace root with no depth limit, and a Python `rglob` / `os.walk` / `glob("**")` over a workspace root or the home directory | A workspace root with many checkouts and their build trees takes minutes to walk. The tool call times out and the timeout reads as a product failure. |
| `unsafe-inline-json` | `<cmd> --json 2>&1 \| jq`, the same merge through a file a later parser reads, and inline `node -e` / `python -c` JSON parsing | A warning on stderr becomes byte 1 of the parser input and `jq` fails with `Invalid numeric literal`. Nested shell quoting around inline parsers breaks in ways that are hard to see. |
| `scratch-glob-self-match` | A redirect target in the same directory as a glob read in the same command, when the glob matches the target: `{ cat /tmp/n_*.md; } > /tmp/n_all.md` | The redirect creates the target before the glob expands, so the command reads its own output and the file grows without end. One such file grew to tens of gigabytes in minutes and nearly filled the disk. |
| `shell-lint` | The portability and shell traps listed below | Each rule is a command shape that fails in a known way, often silently. |

### shell-lint rules

`bin/shell-lint --list-rules` prints them. Every rejection prints the reason
and the fix.

| Rule | What fails |
|---|---|
| `spin-wait` | `read -t N < /dev/zero` as a delay returns at once and spins a core |
| `heredoc-backticks` | an unquoted heredoc (`<<EOF`) runs the backticks in a Markdown body |
| `dquote-backticks` | ``-m "...`x`..."`` or ``--body "...`x`..."`` runs `x` before the CLI sees the text |
| `jq-optional-call` | jq 1.7 rejects `match(..)?.string` and `(.a)?.b` |
| `jq-escaped-quote` | a double-quoted jq program with `\"` can lose the backslash in a tool-call transport |
| `awk-match-array` | BSD awk and mawk have no `match(s, /re/, arr)` |
| `printf-dash` | `printf '- x'` reads `-` as an option |
| `mktemp-suffix` | `mktemp x.XXXXXX.json`: X's that are not last never substitute |
| `home-root-scan` | the same check as the `no-home-root-scan` guard, for harnesses without hooks |
| `sed-inplace` (macOS) | `sed -i 's/a/b/' f` takes the script as a backup extension |
| `date-nanos` (macOS) | `date +%s%3N` prints a literal `N` |
| `stat-local-zulu` (macOS) | `stat -t '%FT%TZ'` prints local time with a literal `Z` |
| `bin-path` (macOS) | `/bin/sed`, `/bin/mktemp` ... do not exist |
| `seq-empty-range` (macOS) | `seq 1 0` counts down, so a zero-iteration loop runs twice |
| `zsh-status` (zsh) | `status` is read-only in zsh |
| `zsh-mapfile` (zsh) | zsh has no `mapfile` / `readarray` |
| `zsh-word-split` (zsh) | `for x in $VAR` does not split in zsh |
| `zsh-cond-flag-expansion` (zsh) | `${v:+--flag "$x"}` stays one word in zsh |

macOS rules run when `uname` says Darwin (override with
`AGENT_GUARDS_PLATFORM=macos|linux`). zsh rules run when `$SHELL` is zsh
(override with `AGENT_GUARDS_SHELL=bash|zsh`).

## Helpers

| Command | Does |
|---|---|
| `json-capture <file> [--] <cmd> ...` | Runs the command with stdout to `<file>` and stderr to `<file>.err`, prints whether stdout parsed as JSON, and exits with the command's status. The safe replacement for `--json 2>&1`. |
| `json-get .path[0].field` | Prints one field from JSON on stdin, without `jq`. |
| `locate-file --name F [--env VAR] [--candidate P]... [--root D]... [--maxdepth N]` | Finds one file by environment variable, then fixed candidates, then a search bounded by depth and wall-clock time. Refuses the home directory as a root. |

With the Claude Code plugin enabled, `bin/` is on the Bash tool's `PATH`, so
the agent can call these by name.

## Skills

| Skill | Use it to |
|---|---|
| `diagram` | Draw a technical black-and-white line diagram in hand-written SVG, then render it and look. |
| `eli5` | Explain the real current state of a design, PR or error in plain English, grounded in the code first. |
| `incident-analysis` | Write an evidence-backed Five Whys incident analysis. |
| `wait-merge` | Wait for a PR to merge by reading its state, not a watcher's exit code. |
| `review-doc` | Review a technical document in three passes: logic, prose, diagrams. |
| `fix-it` | Find and land the producer-side fix that stops a whole class of defect. |

In Claude Code, plugin skills are namespaced: `/agent-guards:diagram`.

## Install

### Claude Code

```
/plugin marketplace add EdgeVector/agent-guards
/plugin install agent-guards@agent-guards
```

Or from a shell:

```bash
claude plugin marketplace add EdgeVector/agent-guards
claude plugin install agent-guards@agent-guards
```

The repository is private for now, so the clone uses your own git
credentials for GitHub.

### Codex, OpenCode, Factory and other harnesses

```bash
git clone https://github.com/EdgeVector/agent-guards.git
cd agent-guards
./install.sh --dry-run     # show what it would do
./install.sh
```

`install.sh` symlinks the skills into each skills folder that already exists
(`${CODEX_HOME:-~/.codex}/skills`, `~/.config/opencode/skills`,
`~/.config/opencode/skill`, `~/.factory/skills`, `~/.agents/skills`, plus any
`--skills-dir DIR`), and symlinks the three helpers into `~/.local/bin`
(`--bin-dir DIR` to change it). It never overwrites a file or a foreign link,
running it again changes nothing, and `./install.sh --uninstall` removes only
its own links.

The hooks are Claude Code specific. In another harness, run the lint program
on a command before you run the command:

```bash
printf '%s' "$cmd" | /path/to/agent-guards/bin/shell-lint --shell bash
# exit 0: run it; exit 2: do not run it (the reason and the fix are on stderr)
```

## Configuration

### Workspace roots

`no-unbounded-workspace-walk` treats these directories as workspace roots
(first match wins):

1. `AGENT_GUARDS_WORKSPACE_ROOTS`, a colon-separated list:
   `export AGENT_GUARDS_WORKSPACE_ROOTS="$HOME/code:$HOME/work:/srv/repos"`
2. `${XDG_CONFIG_HOME:-~/.config}/agent-guards/workspace-roots`, one directory
   per line, `#` comments allowed, `~` expanded.
3. The defaults: `~/code`, `~/src`, `~/projects`, `~/repos`.

A root matches only as the walk's own root. `find ~/code -name x` is denied;
`find ~/code/one-repo -name x` is allowed.

For Claude Code, set the variable in the `env` block of `settings.json`.

### Escape hatches

When a flagged shape is what you mean, say why on the same command:

| Guard | Phrase |
|---|---|
| `no-home-root-scan` | `# home-scan-ok: <reason>` |
| `no-unbounded-workspace-walk` | `# walk-ok: <reason>` |
| `unsafe-inline-json` (merged-stream check) | `# json-guard-ok: <reason>` |
| `scratch-glob-self-match` | `# scratch-glob-ok: <reason>` |
| `shell-lint` | `# shell-lint-ok: <reason>` (`home-root-scan` also takes `# home-scan-ok:`) |

### Disable one guard or one rule

Set `AGENT_GUARDS_DISABLE` to a comma-separated list of guard names, or
`shell-lint:<rule>` for a single lint rule. In Claude Code, put it in the
`env` block of `~/.claude/settings.json`:

```json
{
  "env": {
    "AGENT_GUARDS_DISABLE": "scratch-glob-self-match,shell-lint:jq-escaped-quote"
  }
}
```

To turn everything off, disable the plugin in the `/plugin` panel, or run
`claude plugin disable agent-guards@agent-guards`.

## Development

CI (`ci-required`) runs `bash -n` and `shellcheck` on every shell file,
compiles the Python helpers, checks the plugin JSON files, and rejects
machine-specific home paths. `claude plugin validate .` checks the plugin and
marketplace manifests locally.

## License

Apache-2.0. See [LICENSE](LICENSE).
