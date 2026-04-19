#!/usr/bin/env zsh
# Claude Code statusLine — mirrors ~/.zshrc PROMPT style.
# Input: JSON on stdin. Output: one line of ANSI text.

source "$HOME/dotfiles/shell/git-state.zsh"

input=$(cat)

# Single jq invocation, TSV output — one process instead of three.
IFS=$'\t' read -r cwd model used_pct <<<"$(
  jq -r '[
    (.workspace.current_dir // .cwd // ""),
    (.model.display_name // ""),
    (.context_window.used_percentage // "")
  ] | @tsv' <<<"$input"
)"

short_cwd="${cwd/#$HOME/~}"

git_branch=""
git_color_code=""
if git -C "$cwd" rev-parse --is-inside-work-tree &>/dev/null; then
  git_branch=$(GIT_OPTIONAL_LOCKS=0 git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null \
    || GIT_OPTIONAL_LOCKS=0 git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
  git_color_code=$(_git_state_ansi_fg "$(_git_state "$cwd")")
fi

ctx_part=""
if [[ -n "$used_pct" ]]; then
  ctx_int=$(printf "%.0f" "$used_pct")
  ctx_part=" \033[2mctx:${ctx_int}%\033[0m"
fi

reset="\033[0m"
bold="\033[1m"
green="\033[32m"
dim="\033[2m"

line="${bold}${green}${short_cwd}${reset}"
[[ -n "$git_branch" ]] && line+=" ${git_color_code}${git_branch}${reset}"
[[ -n "$model" ]]      && line+=" ${dim}${model}${reset}"
line+="$ctx_part"

printf '%b\n' "$line"
