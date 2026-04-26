#!/usr/bin/env zsh
# Tests for wt() — the worktree cd helper defined in shell/.aliases.
#
# wt supports three resolution paths:
#   1. Exact path at .claude/worktrees/$1 (handles flat and "slug/task" inputs)
#   2. Exact leaf match one level deep (.claude/worktrees/*/$1) — lets you
#      cd into a nested worktree without typing the project prefix
#   3. Fuzzy substring match at depth 1 OR 2
#
# Ambiguity at any step is an error, not a silent first-match.

readonly ALIASES_FILE="$DOTFILES_ROOT/shell/.aliases"

# Helper: build a fixture with a known worktree tree, source wt(), run assertions.
# Worktrees are marked by a `.git` file/dir (matches what `git worktree add` produces).
# Project containers are plain dirs (no .git) containing nested worktree children.
_setup_wt_fixture() {
  setup_tmpdir
  cd "$TMPROOT"
  mkdir -p .claude/worktrees
  # Flat worktrees (leaf-level, with .git marker)
  mkdir -p .claude/worktrees/flat-task
  touch .claude/worktrees/flat-task/.git
  # Project containers (no .git; hold children)
  mkdir -p .claude/worktrees/query-cent/report-port
  touch .claude/worktrees/query-cent/report-port/.git
  mkdir -p .claude/worktrees/query-cent/cold-storage
  touch .claude/worktrees/query-cent/cold-storage/.git
  mkdir -p .claude/worktrees/reviews/prod-oauth
  touch .claude/worktrees/reviews/prod-oauth/.git
  # Source wt into this shell
  eval "$(extract_function wt "$ALIASES_FILE")"
}

test_wt_exact_flat_match() {
  _setup_wt_fixture
  wt flat-task
  # wt() does a `cd`. Assert cwd changed to the expected leaf.
  assert_eq "$TMPROOT/.claude/worktrees/flat-task" "$PWD" "cd'd into flat worktree"
}

test_wt_exact_leaf_one_level_deep() {
  _setup_wt_fixture
  # "report-port" is unique at depth 2 — should resolve without needing the
  # project prefix, matching the "resuming a nested task with just -w" UX.
  wt report-port
  assert_eq "$TMPROOT/.claude/worktrees/query-cent/report-port" "$PWD" \
    "resolved nested leaf without project prefix"
}

test_wt_exact_path_with_slash() {
  _setup_wt_fixture
  wt query-cent/report-port
  assert_eq "$TMPROOT/.claude/worktrees/query-cent/report-port" "$PWD" \
    "accepts slash-containing exact path"
}

test_wt_fuzzy_substring_unique() {
  _setup_wt_fixture
  # "oauth" substring appears only in reviews/prod-oauth → unique fuzzy match
  wt oauth
  assert_eq "$TMPROOT/.claude/worktrees/reviews/prod-oauth" "$PWD" \
    "fuzzy substring resolved uniquely"
}

test_wt_ambiguous_fuzzy_errors() {
  _setup_wt_fixture
  # Add a collision so "port" matches two leaves
  mkdir -p .claude/worktrees/reviews/report-port
  touch .claude/worktrees/reviews/report-port/.git

  # wt should return nonzero and not cd
  local before_pwd="$PWD"
  local out
  out=$(wt report-port 2>&1)
  local rc=$?
  assert_eq "1" "$rc" "ambiguous match returns nonzero"
  assert_eq "$before_pwd" "$PWD" "ambiguous match does not cd"
  assert_contains "$out" "ambiguous" "error mentions ambiguity"
}

test_wt_no_match_errors() {
  _setup_wt_fixture
  local before_pwd="$PWD"
  local out
  out=$(wt zzz-nonexistent 2>&1)
  local rc=$?
  assert_eq "1" "$rc" "no match returns nonzero"
  assert_eq "$before_pwd" "$PWD" "no match does not cd"
  assert_contains "$out" "no worktree matching" "error message present"
}

test_wt_no_arg_lists_leaves() {
  _setup_wt_fixture
  local out
  out=$(wt 2>&1)
  # Should list leaf-level worktrees, skipping project containers as themselves
  # (i.e. list "query-cent/report-port" not "query-cent" alone)
  assert_contains "$out" "flat-task" "listing includes flat worktrees"
  assert_contains "$out" "query-cent/report-port" "listing includes nested leaves"
  assert_contains "$out" "reviews/prod-oauth" "listing includes reviews children"
  # Project container name alone should NOT appear as a standalone listing
  # (it's not a worktree — it contains them)
  if echo "$out" | grep -qxE 'query-cent'; then
    fail "listing should not include 'query-cent' as a standalone entry"
  else
    pass "project container not listed as its own worktree"
  fi
}
