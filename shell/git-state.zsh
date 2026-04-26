# Locale-independent git working-tree state parser.
# Sourced by shell/.aliases (for the zsh prompt) and
# claude/statusline-command.sh (for the Claude Code statusline).
#
# Three exports:
#   _git_state [dir]            → prints clean|staged|unstaged|untracked|conflict|other|none
#   _git_state_prompt_fg S TXT  → wraps TXT in zsh prompt color escape for state S
#   _git_state_ansi_fg S        → prints raw ANSI SGR escape for state S
#
# "none" means not a git repo. State priority: conflict > staged > unstaged > untracked > clean.

# Parses `git status --porcelain=v2` in pure zsh — no grep subprocesses.
_git_state() {
  local dir="${1:-.}"
  local git_status
  git_status=$(GIT_OPTIONAL_LOCKS=0 git -C "$dir" status --porcelain=v2 2>/dev/null) || {
    echo none
    return
  }

  [[ -z "$git_status" ]] && { echo clean; return }

  # Porcelain v2 line formats we care about:
  #   1 XY ...   → ordinary change (X=staged, Y=unstaged, '.'=unchanged)
  #   2 XY ...   → rename/copy change (same XY semantics)
  #   u XY ...   → unmerged (conflict)
  #   ? path     → untracked
  local line staged=0 unstaged=0 untracked=0
  while IFS= read -r line; do
    case "$line" in
      'u '*)          echo conflict; return ;;
      [12]' '[!.]*)   staged=1 ;;
      [12]' '.[!.]*)  unstaged=1 ;;
      '? '*)          untracked=1 ;;
    esac
  done <<<"$git_status"

  (( staged ))    && { echo staged;    return }
  (( unstaged ))  && { echo unstaged;  return }
  (( untracked )) && { echo untracked; return }
  echo other
}

# For the zsh PROMPT — uses %F{n}...%f for automatic reset.
_git_state_prompt_fg() {
  local state=$1 text=$2 color
  case "$state" in
    clean)              color=9  ;;  # bright red
    staged)             color=14 ;;  # bright cyan
    unstaged|untracked) color=11 ;;  # bright yellow
    conflict)           color=13 ;;  # bright magenta
    *)                  color=15 ;;  # bright white
  esac
  echo "%F{$color}$text%f"
}

# For scripts writing ANSI directly — raw escape, caller appends \033[0m.
_git_state_ansi_fg() {
  case "$1" in
    clean)              printf '\033[91m' ;;
    staged)             printf '\033[96m' ;;
    unstaged|untracked) printf '\033[93m' ;;
    conflict)           printf '\033[95m' ;;
    *)                  printf '\033[97m' ;;
  esac
}
