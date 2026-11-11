#!/usr/bin/env bash
# PreCompact hook: macOS notification naming the session's worktree and trigger.
in=$(cat)
dir=$(printf '%s' "$in" | jq -r '.cwd // empty' | xargs basename 2>/dev/null)
trig=$(printf '%s' "$in" | jq -r '.trigger // "auto"')
sid=$(printf '%s' "$in" | jq -r '.session_id // empty' | cut -c1-8)
msg="${dir:-unknown folder} (${trig}, session ${sid:-?}) is compacting"
osascript -e "display notification \"${msg//\"/}\" with title \"Claude Code\" sound name \"Basso\""
