# claude-workflow-hook

Automatic Claude Code project bootstrapping that survives handoff to cloud, mobile, or other machines.

**Template repo:** `dirixtom/claude-workflow-hook` — the single source of truth for `templates/CLAUDE.md` and `templates/settings.json`.

## How it works

1. **SessionStart hook** (`~/.claude/hooks/bootstrap-project.sh`, installed on each of your computers): when you open a git repo that has no `CLAUDE.md`, it injects instructions telling Claude to fetch the templates from this repo, tailor `CLAUDE.md` to the project (strip irrelevant sections, add stack/build/test info discovered from the codebase), write a project-appropriate `.claude/settings.json`, and offer to commit both.
2. **Committed config as handoff vehicle**: once `CLAUDE.md` and `.claude/settings.json` are committed, every environment that clones the repo — cloud, mobile, another laptop — picks them up automatically. Nothing machine-local is required after that.
3. **`/sync-claude-config` slash command**: manual trigger for environments without the hook (cloud/mobile) and for merging template updates into repos that already have a `CLAUDE.md`.

### Template fetch transports

Both the hook and the slash command try three transports in order, so they work whether or not the `gh` CLI exists:

| Order | Transport | Where it applies |
|---|---|---|
| a | `gh api` | Local machines with authenticated `gh` |
| b | `mcp__github__get_file_contents` | Cloud, mobile and web sessions, which have the GitHub MCP server but no `gh` CLI |
| c | Local clone of this repo | Fallback when neither is reachable |

For (b), the schema is loaded on demand via `ToolSearch` (`select:mcp__github__get_file_contents`); if the session reports this repo out of scope, it is attached with `mcp__claude-code-remote__add_repo` and retried. Bootstrapping is only skipped when all three fail, and Claude reports which ones it tried.

## Install (once per computer)

```bash
git clone https://github.com/dirixtom/claude-workflow-hook.git
cd claude-workflow-hook
bash install.sh
```

Requires `gh` (authenticated) and `python3`. The installer is idempotent — safe to re-run.

On first run it also imports your existing `~/.claude/CLAUDE.md` and `~/.claude/settings.json` into `templates/`. **Review `templates/settings.json` before pushing** — remove secrets or machine-specific paths.

### Updating an existing install

Not everything in this repo propagates the same way, which matters when you change it:

| You changed | How it reaches your machines |
|---|---|
| `templates/*` | Instantly — templates are fetched from GitHub at bootstrap/sync time, so nothing to reinstall |
| `hooks/bootstrap-project.sh`, `commands/sync-claude-config.md` | **Per computer:** `git pull && bash install.sh` — `install.sh` copies these into `~/.claude/`, so machines keep running the old copy until you re-run it |

Cloud, mobile and web sessions are never stale: they read the templates and the sync instructions straight from the repo, so they pick up changes on the next run.

## Usage

| Scenario | What to do |
|---|---|
| New or unconfigured project (local) | Nothing — open it in Claude Code, the hook bootstraps it |
| Existing projects in bulk | `bash scripts/batch-bootstrap.sh ~/Development/git-personal` |
| Cloud / mobile / no hook installed | Run `/sync-claude-config` in the project (needs the command installed, or just paste its instructions) — it falls back to the GitHub MCP server where `gh` is absent |
| Project already has CLAUDE.md, template changed | `/sync-claude-config` merges template updates, keeping project-specific content |
| Update the template | Edit `templates/*`, commit, push — all future bootstraps/syncs use it, no reinstall needed |
| Update the hook or slash command | Edit, commit, push — then `git pull && bash install.sh` on each computer (see [Updating an existing install](#updating-an-existing-install)) |

## Repo layout

```
hooks/bootstrap-project.sh    SessionStart hook (installed to ~/.claude/hooks/)
commands/sync-claude-config.md  Slash command (installed to ~/.claude/commands/)
templates/CLAUDE.md           Master CLAUDE.md template (created by install.sh)
templates/settings.json       Master settings template (created by install.sh)
scripts/batch-bootstrap.sh    One-time bootstrap of all existing repos
install.sh                    Idempotent installer
```

## Notes

- Settings precedence: `~/.claude/settings.json` (user) < `.claude/settings.json` (project, committed) < `.claude/settings.local.json` (machine-local, gitignored). Arrays like `permissions.allow` are merged, so project settings only need project-specific rules.
- The bootstrap instructions explicitly tell Claude to strip the SessionStart hook itself from project settings, so the hook never duplicates into repos.
- The hook only fires in git repos without a `CLAUDE.md`; configured projects are untouched.
- The `Verification` section of `templates/CLAUDE.md` states the rules in prose. The skills and the PreToolUse hook that enforce them (`.claude/one-way-doors.json`) live in the private `ai-trust` plugin: `claude plugin marketplace add dirixtom/ai-trust`, then `claude plugin install ai-trust@dirixtom`.
- `install.sh` needs `gh` and `python3`. The slash command needs neither, and the hook needs only `python3` (see below) — it is not `gh`-bound, since it falls back to the GitHub MCP server. Only the installer itself requires `gh`, to create and push this repo.
- **Editing the hook's `CONTEXT`:** it lives in a quoted heredoc in `hooks/bootstrap-project.sh` and `python3`'s `json.dumps` builds the payload, so the text needs no escaping — quotes, backslashes, backticks, `$VAR`, `$(...)` and newlines are all safe literals, and a malformed hook response is not possible. Three rules:
  - Reference the repo via the `{{REPO}}` / `{{REPO_OWNER}}` / `{{REPO_NAME}}` placeholders rather than shell variables — they are substituted at emit time, and a quoted heredoc will not expand a shell variable anyway.
  - Keep the heredoc **quoted** (`<<'EOF'`). Unquoting it reintroduces shell interpolation over prose full of `$`, backticks and `$(...)`.
  - Read it with `IFS= read -r -d '' CONTEXT <<'EOF' || true`. **Never assign it via `CONTEXT="$(cat <<'EOF' ... )"`** — that form is what the hook used until `ec47230`, and it does not parse under bash 3.2, which is what macOS ships as `/bin/bash` and what the shebang resolves to. bash 3.2 scans `$( )` for the closing paren while tracking quote state, without knowing a quoted heredoc body is literal, so a single apostrophe in the prose (`the user's task`) sent it past the closing paren and the hook died with a syntax error before emitting anything — silently, on every macOS session. `read` involves no command substitution, so the body can contain any character. Check with `/bin/bash -n hooks/bootstrap-project.sh`, not a newer bash.

  If `python3` is missing the hook exits silently rather than emit invalid JSON.
