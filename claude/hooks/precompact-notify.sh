#!/usr/bin/env bash
# PreCompact hook: macOS notification naming the session's worktree and trigger.
in=$(cat)
dir=$(printf '%s' "$in" | jq -r '.cwd // empty' | xargs basename 2>/dev/null)
trig=$(printf '%s' "$in" | jq -r '.trigger // "auto"')
sid=$(printf '%s' "$in" | jq -r '.session_id // empty' | cut -c1-8)
msg="${dir:-unknown folder} (${trig}, session ${sid:-?}) is compacting"
# One JSON line per fire, to compare against compact_boundary entries in transcripts.
printf '%s' "$in" | jq -c --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{at: $at} + (. | del(.custom_instructions))' >> "$HOME/.claude/precompact-fires.log" 2>/dev/null
osascript -e "display notification \"${msg//\"/}\" with title \"Claude Code\" sound name \"Basso\""
