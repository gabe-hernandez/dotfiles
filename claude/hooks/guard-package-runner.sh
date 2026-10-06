#!/usr/bin/env bash
# PreToolUse(Bash) hook: in a pnpm repo, deny `npx …` / `yarn …` and point at
# the pnpm form. Memory alone didn't stop it (claude-pattern-audit: 179 npx
# eslint calls in 30 days).

set -uo pipefail

input=$(cat)
# Drop quoted strings so patterns and messages that mention npx don't trip it.
cmd=$(jq -r '.tool_input.command // ""' <<<"$input" | sed -E "s/'[^']*'//g; s/\"[^\"]*\"//g")
cwd=$(jq -r '.cwd // ""' <<<"$input")

runner=$(grep -oE '(^|[;&|(][[:space:]]*)([A-Z_]+=[^[:space:]]+[[:space:]]+)*(npx|yarn)[[:space:]]' <<<"$cmd" |
  grep -oE '(npx|yarn)[[:space:]]$' | head -1 | tr -d '[:space:]')
[ -z "$runner" ] && exit 0

root=$(git -C "${cwd:-.}" rev-parse --show-toplevel 2>/dev/null) || exit 0
[ -f "$root/pnpm-lock.yaml" ] || exit 0

reason="This is a pnpm repo — don't use $runner. Use: 'pnpm --dir <frontend|backend> exec <bin> <args>' for a one-off tool (e.g. eslint on specific files, vitest, prettier, tsx), or the package scripts 'pnpm type-check:<pkg>', 'pnpm lint:<pkg>', 'pnpm test:<pkg>' from the repo root."
jq -n --arg r "$reason" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
