#!/bin/bash
# SessionStart hook: detect projects without Claude config and instruct Claude
# to scaffold CLAUDE.md + .claude/settings.json from the remote template repo.
# Installed to ~/.claude/hooks/ by install.sh from https://github.com/dirixtom/claude-workflow-hook

DIR="${CLAUDE_PROJECT_DIR:-$PWD}"

# Already bootstrapped? Stay silent.
if [ -f "$DIR/CLAUDE.md" ] || [ -f "$DIR/.claude/CLAUDE.md" ]; then
  exit 0
fi

# Only bootstrap real git repos, not scratch folders.
if [ ! -d "$DIR/.git" ]; then
  exit 0
fi

REPO="dirixtom/claude-workflow-hook"
REPO_OWNER="${REPO%%/*}"
REPO_NAME="${REPO##*/}"
export REPO REPO_OWNER REPO_NAME

# python3 builds the JSON payload below (see the emit step) so this text needs no
# escaping. It is a quoted heredoc, so nothing here is interpreted by the shell:
# quotes, backslashes, backticks, $VAR and newlines are all safe literals.
# Repo references use {{REPO}} / {{REPO_OWNER}} / {{REPO_NAME}}, substituted at
# emit time. Do not switch this to an unquoted heredoc.
#
# Read the body with `read` rather than CONTEXT="$(cat <<'EOF' ... )": macOS ships
# bash 3.2, whose $( ) scanner tracks quote state without understanding that a
# quoted heredoc body is literal. The apostrophe in "the user's task" below left
# it mid-string, so it ran past the closing paren and the hook aborted with a
# syntax error on every macOS session. `read` uses no command substitution, so
# the body may contain any character. `read -d ''` stops at EOF and returns 1,
# hence the `|| true`.
IFS= read -r -d '' CONTEXT <<'EOF' || true
BOOTSTRAP REQUIRED: This project has no CLAUDE.md or .claude/settings.json. Before starting the user's task, scaffold them from the template repo.

Step 1: fetch templates/CLAUDE.md from {{REPO}} using whichever transport works in this environment, in order:
  (a) gh CLI: gh api -H 'Accept: application/vnd.github.raw' repos/{{REPO}}/contents/templates/CLAUDE.md
  (b) GitHub MCP server, for cloud, mobile and web sessions that have no gh CLI: call mcp__github__get_file_contents with owner: {{REPO_OWNER}}, repo: {{REPO_NAME}}, path: templates/CLAUDE.md. Load its schema first via ToolSearch "select:mcp__github__get_file_contents" if needed, and if the repo is reported out of scope add it via mcp__claude-code-remote__add_repo with owner: {{REPO_OWNER}}, repo: {{REPO_NAME}} and retry.
  (c) a local clone of {{REPO}} if one exists on this machine: read from its templates directory.

Step 2: inspect this codebase (stack, package manager, build/test/lint commands, folder structure) and write ./CLAUDE.md based on the template. Remove sections irrelevant to this repo and add a project-specific section with the info you discovered. Keep the Git Workflow, Verification, Routines and scheduled tasks, Session naming and Compact Instructions sections verbatim: they are workflow rules that apply to every repo, never project-specific, so they are never the ones to strip.

Step 3: fetch templates/settings.json from {{REPO}} the same way and write .claude/settings.json. Strip machine-specific entries (absolute paths, the SessionStart bootstrap hook itself) and keep only project-relevant permissions and hooks.

Step 4: show the user both files for review and offer to commit them so other machines and cloud sessions pick them up.

Only skip bootstrapping if every transport in Step 1 fails - then tell the user which ones you tried and why each failed.
EOF
# `read` keeps the heredoc's trailing newline; the old $(cat ...) stripped it.
CONTEXT="${CONTEXT%$'\n'}"
export CONTEXT

# Emit the SessionStart payload. json.dumps handles all escaping, so a malformed
# hook response is not possible regardless of what CONTEXT contains. install.sh
# already hard-requires python3; if it is missing anyway, stay silent rather than
# risk emitting invalid JSON into the session.
command -v python3 >/dev/null 2>&1 || exit 0

python3 -c '
import json, os

context = os.environ["CONTEXT"]
for token in ("REPO", "REPO_OWNER", "REPO_NAME"):
    context = context.replace("{{" + token + "}}", os.environ[token])

print(json.dumps({"hookSpecificOutput": {
    "hookEventName": "SessionStart",
    "additionalContext": context,
}}))
'
exit 0
