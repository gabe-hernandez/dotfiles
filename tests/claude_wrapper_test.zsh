#!/usr/bin/env zsh
# Tests for the claude() wrapper in shell/.aliases.
#
# The wrapper supports two complementary modes:
#
#   claude -w <task>           → flat worktree at .claude/worktrees/<task>
#   claude -p <slug> -w <task> → nested worktree at .claude/worktrees/<slug>/<task>
#                                with CLAUDE_PROJECT_SLUG=<slug> exported
#
# It also handles: fuzzy slug resolution, collision refusal, adoption of a
# flat worktree into a project (including session-history migration), and
# auto-resolution of a nested task when -w is given without -p.
#
# Testing strategy:
# - Fixture repo at $TMPROOT/repo with a real `git init` so `git worktree list`
#   reports the expected path. We still stub `git worktree add/move` via a
#   shell function to avoid touching real git state beyond init.
# - `claude` binary is stubbed via PATH (writing to $TMPROOT/claude.log).
#   MUST use PATH-stub not shell-function-stub because the wrapper invokes
#   claude through `env VAR=x command claude` — and env+command bypass shell
#   functions entirely. This trap cost real debugging time.
# - Memory dir fixtures at $HOME/.claude/projects/<encoded>/memory/projects/<slug>/
#   where <encoded> uses the BOTH-slash-and-dot encoding.

readonly ALIASES_FILE="$DOTFILES_ROOT/shell/.aliases"

# Prepare a fake repo, fake memory dirs for a given set of project slugs,
# and stubs for git and claude. Returns with PWD = fixture repo.
_setup_claude_fixture() {
  setup_tmpdir
  # Override HOME so the wrapper's memory-dir lookup hits our fixtures.
  export HOME="$TMPROOT/home"
  mkdir -p "$HOME"

  # Build fixture repo with a real git init — we need `git rev-parse` etc. to
  # work inside the wrapper if it ever calls them. (Current wrapper uses
  # only `git worktree list` which we stub.)
  mkdir -p "$TMPROOT/repo"
  cd "$TMPROOT/repo"
  git init -q -b main 2>/dev/null
  git commit --allow-empty -m "init" -q 2>/dev/null
  mkdir -p .claude/worktrees

  # Seed memory-dir fixtures for the project slugs the tests will exercise.
  local enc; enc=$(encode_cwd "$TMPROOT/repo")
  local memroot="$HOME/.claude/projects/$enc/memory/projects"
  mkdir -p "$memroot/query-centralization" "$memroot/reviews" "$memroot/archive"

  # Stubs
  stub_git "$TMPROOT"
  stub_cmd_via_path claude

  # Source just the claude function.
  eval "$(extract_function claude "$ALIASES_FILE")"
}

# Helper: assert a file contains a line matching a regex
_log_contains() {
  local file="$1" pattern="$2" msg="${3:-log matches $pattern}"
  if [[ -f "$file" ]] && grep -qE "$pattern" "$file"; then
    pass "$msg"
  else
    local contents="(log missing)"
    [[ -f "$file" ]] && contents=$(<"$file")
    fail "$msg" "pattern '$pattern' not in: $contents"
  fi
}

test_bare_claude_passes_through() {
  _setup_claude_fixture
  claude
  _log_contains "$TMPROOT/claude.log" 'args: $' "claude invoked with no worktree args"
  # CLAUDE_PROJECT_SLUG should be unset
  _log_contains "$TMPROOT/claude.log" 'CLAUDE_PROJECT_SLUG: <unset>' \
    "no project slug exported for bare call"
}

test_flat_worktree_new() {
  _setup_claude_fixture
  claude -w new-task
  assert_dir_exists ".claude/worktrees/new-task" "flat worktree created"
  _log_contains "$TMPROOT/git.log" '^git worktree add .claude/worktrees/new-task' \
    "git worktree add called with flat path"
}

test_project_worktree_explicit() {
  _setup_claude_fixture
  claude -p query-centralization -w report-layer-port
  assert_dir_exists ".claude/worktrees/query-centralization/report-layer-port" \
    "nested worktree created under project"
  _log_contains "$TMPROOT/git.log" \
    '^git worktree add .claude/worktrees/query-centralization/report-layer-port -b query-centralization/report-layer-port' \
    "branch name includes project slug"
  _log_contains "$TMPROOT/claude.log" 'CLAUDE_PROJECT_SLUG: query-centralization' \
    "env var exported to claude subprocess"
}

test_project_slug_fuzzy_match() {
  _setup_claude_fixture
  # "query-cent" should resolve to "query-centralization" (only fuzzy match)
  claude -p query-cent -w fuzzy-task
  assert_dir_exists ".claude/worktrees/query-centralization/fuzzy-task" \
    "fuzzy slug resolved to full name before worktree creation"
  _log_contains "$TMPROOT/claude.log" 'CLAUDE_PROJECT_SLUG: query-centralization' \
    "resolved (not raw) slug exported"
}

test_project_without_task_errors() {
  _setup_claude_fixture
  local out; out=$(claude -p query-centralization 2>&1)
  local rc=$?
  assert_eq "1" "$rc" "-p without -w returns nonzero"
  assert_contains "$out" "requires -w" "error names the missing flag"
  # Claude binary should NOT have been invoked
  if [[ -f "$TMPROOT/claude.log" ]]; then
    fail "claude should not have been invoked on error path"
  else
    pass "claude binary not invoked"
  fi
}

test_ambiguous_project_slug_errors() {
  _setup_claude_fixture
  # Seed a second slug matching the same fuzzy input
  local enc; enc=$(encode_cwd "$TMPROOT/repo")
  mkdir -p "$HOME/.claude/projects/$enc/memory/projects/query-other"

  local out; out=$(claude -p query -w foo 2>&1)
  local rc=$?
  assert_eq "1" "$rc" "ambiguous slug returns nonzero"
  assert_contains "$out" "ambiguous" "error mentions ambiguity"
}

test_auto_resolve_nested_via_w_only() {
  # User ran `claude -w autoresolve` but the worktree lives nested under
  # reviews/. Wrapper should detect the one nested match and auto-set
  # the project slug from the parent dir.
  _setup_claude_fixture
  mkdir -p ".claude/worktrees/reviews/autoresolve"
  touch ".claude/worktrees/reviews/autoresolve/.git"

  claude -w autoresolve
  _log_contains "$TMPROOT/claude.log" 'CLAUDE_PROJECT_SLUG: reviews' \
    "auto-resolved project slug from existing nested match"
}

test_collision_w_name_is_project_container() {
  # Guards against: user accidentally doing `claude -w reviews` when reviews
  # is already being used as a project container for other worktrees.
  _setup_claude_fixture
  mkdir -p ".claude/worktrees/reviews/some-task"
  touch ".claude/worktrees/reviews/some-task/.git"
  # reviews/ itself is a container (no .git directly inside it)

  local out; out=$(claude -w reviews 2>&1)
  local rc=$?
  assert_eq "1" "$rc" "-w <container> returns nonzero"
  assert_contains "$out" "project container" "error identifies the conflict"
}

test_collision_p_slug_is_plain_worktree() {
  # Reverse: user does `claude -p existing-flat -w foo` but existing-flat is
  # already a plain worktree (has .git marker). Can't nest inside a worktree.
  _setup_claude_fixture
  mkdir -p ".claude/worktrees/existing-flat"
  touch ".claude/worktrees/existing-flat/.git"

  local out; out=$(claude -p existing-flat -w foo 2>&1)
  local rc=$?
  assert_eq "1" "$rc" "-p <plain-worktree> returns nonzero"
  assert_contains "$out" "plain worktree" "error identifies the conflict"
}

test_adoption_moves_worktree_and_session_history() {
  # The full adoption flow: flat worktree pre-exists, user runs
  # `claude -p reviews -w adopt-me`, wrapper moves both the worktree
  # AND the Claude session history dir to the new nested encoding.
  #
  # Guards against: session-history encoding bug (slash-only vs slash+dot),
  # orphaned session history when worktrees are relocated.
  _setup_claude_fixture
  # Flat worktree
  mkdir -p ".claude/worktrees/adopt-me"
  touch ".claude/worktrees/adopt-me/.git"
  # Fake pre-existing session history at the OLD encoding
  local old_abs="$TMPROOT/repo/.claude/worktrees/adopt-me"
  local old_enc; old_enc=$(encode_cwd "$old_abs")
  mkdir -p "$HOME/.claude/projects/$old_enc"
  echo "prior conversation" > "$HOME/.claude/projects/$old_enc/session.jsonl"

  claude -p reviews -w adopt-me

  # Worktree moved
  assert_dir_exists ".claude/worktrees/reviews/adopt-me" "worktree relocated"
  assert_dir_missing ".claude/worktrees/adopt-me" "original flat dir gone"

  # Session history migrated to new encoding
  local new_abs="$TMPROOT/repo/.claude/worktrees/reviews/adopt-me"
  local new_enc; new_enc=$(encode_cwd "$new_abs")
  assert_dir_exists "$HOME/.claude/projects/$new_enc" "new history dir present"
  assert_file_exists "$HOME/.claude/projects/$new_enc/session.jsonl" \
    "session.jsonl followed the worktree"
  assert_dir_missing "$HOME/.claude/projects/$old_enc" \
    "old history dir gone (not orphaned)"
}

test_encoding_handles_dots_in_path() {
  # Guards against: the original encoding bug. Wrapper used ${root//\//-}
  # (slash-only) but actual Claude encoding is slash AND dot → dash.
  # If the repo path contains a dot (like /tmp.XXXX), slash-only fails
  # to find the memory dir.
  #
  # This test verifies fuzzy slug resolution works even when the repo path
  # contains dots, by constructing a dot-containing fixture path.
  setup_tmpdir
  local repo_with_dot="$TMPROOT/my.repo.with.dots"
  mkdir -p "$repo_with_dot"
  export HOME="$TMPROOT/home"
  local enc; enc=$(encode_cwd "$repo_with_dot")
  mkdir -p "$HOME/.claude/projects/$enc/memory/projects/query-centralization"

  cd "$repo_with_dot"
  git init -q -b main 2>/dev/null
  git commit --allow-empty -m init -q 2>/dev/null
  mkdir -p .claude/worktrees

  stub_git "$TMPROOT"
  stub_cmd_via_path claude
  eval "$(extract_function claude "$ALIASES_FILE")"

  claude -p query-cent -w dot-test
  # Expected: fuzzy match found query-centralization via the dot-encoded
  # memory dir. If encoding is buggy, the slug stays "query-cent" verbatim.
  assert_dir_exists ".claude/worktrees/query-centralization/dot-test" \
    "fuzzy match works with dots in repo path (encoding bug regression test)"
}
