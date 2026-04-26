#!/usr/bin/env zsh
# Tests for auto_gh_account() — per-shell GH_TOKEN selector based on PWD.
#
# Config (set in ~/dotfiles/shell/.aliases.local, not committed):
#   CLAUDE_WORK_PATH       — a single path whose subtree uses the work token
#   CLAUDE_PERSONAL_PATHS  — space-separated paths whose subtrees use personal
#   GITHUB_TOKEN_WORK      — the work PAT (from .extra)
#   GITHUB_TOKEN_PERSONAL  — the personal PAT
#
# Core invariant: work path wins over personal paths, because work is a
# SPECIFIC OVERRIDE of the broader personal default. The user's typical
# config has CLAUDE_PERSONAL_PATHS="$HOME" and CLAUDE_WORK_PATH="$HOME/Work",
# so personal is a parent of work — prefix-matching personal first would
# incorrectly win for work paths.
#
# Guards against: the initial bug where personal paths were checked first
# and always matched work paths too. Fixed in .aliases by reordering checks.

readonly ALIASES_FILE="$DOTFILES_ROOT/shell/.aliases"

# Extract just auto_gh_account and its _gh_set_token helper.
# (Can't easily source the whole .aliases — it runs chpwd hooks and other init.)
_load_auto_gh() {
  eval "$(extract_function _gh_set_token "$ALIASES_FILE")"
  eval "$(extract_function auto_gh_account "$ALIASES_FILE")"
}

# Helper: run auto_gh_account in an isolated env and return resulting GH_TOKEN
_run_with_pwd() {
  local pwd_path="$1"
  cd "$pwd_path" 2>/dev/null || {
    mkdir -p "$pwd_path"
    cd "$pwd_path"
  }
  auto_gh_account
  echo "${GH_TOKEN:-<unset>}"
}

test_work_path_sets_work_token() {
  setup_tmpdir
  export CLAUDE_WORK_PATH="$TMPROOT/work"
  export CLAUDE_PERSONAL_PATHS="$TMPROOT/personal"
  export GITHUB_TOKEN_WORK="work-tok-123"
  export GITHUB_TOKEN_PERSONAL="personal-tok-456"
  unset GH_TOKEN
  _load_auto_gh
  local result; result=$(_run_with_pwd "$TMPROOT/work/project")
  assert_eq "work-tok-123" "$result" "work path sets work token"
}

test_personal_path_sets_personal_token() {
  setup_tmpdir
  export CLAUDE_WORK_PATH="$TMPROOT/work"
  export CLAUDE_PERSONAL_PATHS="$TMPROOT/personal"
  export GITHUB_TOKEN_WORK="work-tok-123"
  export GITHUB_TOKEN_PERSONAL="personal-tok-456"
  unset GH_TOKEN
  _load_auto_gh
  local result; result=$(_run_with_pwd "$TMPROOT/personal/my-project")
  assert_eq "personal-tok-456" "$result" "personal path sets personal token"
}

test_work_inside_personal_work_wins() {
  # The real-world config: personal=$HOME, work=$HOME/Work. Work is nested
  # inside personal. The ordering in auto_gh_account checks work first so
  # the more-specific path wins.
  #
  # Guards against: the original bug where personal was checked first,
  # causing paths under ~/Work to incorrectly use the personal token.
  setup_tmpdir
  export CLAUDE_WORK_PATH="$TMPROOT/home/Work"
  export CLAUDE_PERSONAL_PATHS="$TMPROOT/home"
  export GITHUB_TOKEN_WORK="work-tok-123"
  export GITHUB_TOKEN_PERSONAL="personal-tok-456"
  unset GH_TOKEN
  _load_auto_gh
  local result; result=$(_run_with_pwd "$TMPROOT/home/Work/some-repo")
  assert_eq "work-tok-123" "$result" "work path wins over nesting personal path"
}

test_unknown_path_unsets_token() {
  setup_tmpdir
  export CLAUDE_WORK_PATH="$TMPROOT/work"
  export CLAUDE_PERSONAL_PATHS="$TMPROOT/personal"
  export GITHUB_TOKEN_WORK="work-tok-123"
  export GITHUB_TOKEN_PERSONAL="personal-tok-456"
  export GH_TOKEN="stale-previous-value"
  _load_auto_gh
  mkdir -p "$TMPROOT/somewhere-else"
  cd "$TMPROOT/somewhere-else"
  auto_gh_account
  # Should unset GH_TOKEN rather than leave a stale value from a previous dir
  assert_eq "" "${GH_TOKEN:-}" "unknown path unsets GH_TOKEN"
}

test_empty_config_is_noop() {
  setup_tmpdir
  unset CLAUDE_WORK_PATH CLAUDE_PERSONAL_PATHS GH_TOKEN
  export GH_TOKEN_PRE="marker-not-touched"
  _load_auto_gh
  cd "$TMPROOT"
  auto_gh_account
  # Function should return early without modifying GH_TOKEN
  assert_eq "" "${GH_TOKEN:-}" "empty config doesn't set GH_TOKEN"
}

test_multiple_personal_paths() {
  # CLAUDE_PERSONAL_PATHS is space-separated. Any match should set the
  # personal token. Uses zsh's split ${=VAR}.
  setup_tmpdir
  export CLAUDE_WORK_PATH="$TMPROOT/work"
  export CLAUDE_PERSONAL_PATHS="$TMPROOT/personal1 $TMPROOT/personal2 $TMPROOT/dotfiles"
  export GITHUB_TOKEN_WORK="work-tok-123"
  export GITHUB_TOKEN_PERSONAL="personal-tok-456"
  unset GH_TOKEN
  _load_auto_gh

  local r1; r1=$(_run_with_pwd "$TMPROOT/personal2/foo")
  assert_eq "personal-tok-456" "$r1" "second personal path matches"

  unset GH_TOKEN
  local r2; r2=$(_run_with_pwd "$TMPROOT/dotfiles")
  assert_eq "personal-tok-456" "$r2" "third personal path matches (exact, not subtree)"
}
