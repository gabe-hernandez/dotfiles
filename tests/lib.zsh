#!/usr/bin/env zsh
# Test library: assertions + fixtures. Source this from each *_test.zsh file.
# Designed to be dependency-free (pure zsh + POSIX utilities).

# ── Assertion primitives ──────────────────────────────────────────────────

# Global counters + current-test context, set by run.sh
: ${TESTS_PASSED:=0}
: ${TESTS_FAILED:=0}
: ${CURRENT_TEST:=}
: ${VERBOSE:=0}

# Mark a test as failed and log. Doesn't exit — we want the rest of the
# function to run so related state shows up in output (easier to debug).
fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  print -u2 "not ok - $CURRENT_TEST"
  print -u2 "  # ${1:-assertion failed}"
  [[ -n "${2:-}" ]] && print -u2 "  # details: $2"
}

pass() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  if (( VERBOSE )); then
    print "ok - $CURRENT_TEST: ${1:-ok}"
  fi
}

# assert_eq expected actual [message]
# Compares string equality. Shows both values on failure.
assert_eq() {
  local expected="$1" actual="$2" msg="${3:-values match}"
  if [[ "$expected" == "$actual" ]]; then
    pass "$msg"
  else
    fail "$msg" "expected='$expected' actual='$actual'"
  fi
}

# assert_contains haystack needle [message]
assert_contains() {
  local haystack="$1" needle="$2" msg="${3:-contains '$2'}"
  if [[ "$haystack" == *"$needle"* ]]; then
    pass "$msg"
  else
    fail "$msg" "'$needle' not in '$haystack'"
  fi
}

# assert_dir_exists path [message]
assert_dir_exists() {
  local path="$1" msg="${2:-dir $1 exists}"
  [[ -d "$path" ]] && pass "$msg" || fail "$msg" "not a directory: $path"
}

# assert_dir_missing path [message]
assert_dir_missing() {
  local path="$1" msg="${2:-dir $1 is gone}"
  [[ ! -d "$path" ]] && pass "$msg" || fail "$msg" "dir still present: $path"
}

# assert_file_exists path [message]
assert_file_exists() {
  local path="$1" msg="${2:-file $1 exists}"
  [[ -f "$path" ]] && pass "$msg" || fail "$msg" "not a file: $path"
}

# assert_exit_code expected_code command args...
# Runs the command, compares exit code. Captures stdout+stderr silently.
assert_exit_code() {
  local expected="$1"; shift
  local out; out=$("$@" 2>&1); local actual=$?
  if (( expected == actual )); then
    pass "exit $expected for: $*"
  else
    fail "expected exit $expected, got $actual for: $*" "output: $out"
  fi
}

# ── Fixture helpers ───────────────────────────────────────────────────────

# setup_tmpdir — create an isolated tempdir and export TMPROOT.
#
# CLEANUP: intentionally NOT registered here. In zsh, `trap ... EXIT` inside
# a function is function-scoped and fires at function return — which would
# delete the tempdir the instant setup_tmpdir returns, before the test can
# use it (a trap that bites in bash-style code that assumes shell-scoped EXIT).
#
# Instead, cleanup is handled by the runner in run.sh via an `always` block
# around the test invocation, so it fires at subshell exit (the correct scope).
# The runner sees TMPROOT via the subshell env and rm -rf's it after the test.
setup_tmpdir() {
  TMPROOT="$(mktemp -d -t dotfiles-test.XXXXXX)"
}

# extract_function <name> <file>
# Prints just the `name() { ... }` block. Used so tests don't have to source
# the whole .aliases file (which would run gh-switch, nvm-lazy, etc.).
# Awk-based, relies on the `name() {` opening line being flush left and the
# closing `}` also flush left — a convention the .aliases file follows.
extract_function() {
  local name="$1" file="$2"
  awk -v name="$name" '
    $0 ~ "^" name "\\(\\) \\{$" { in_fn = 1 }
    in_fn { print }
    in_fn && /^}$/ { exit }
  ' "$file"
}

# stub_git [logdir]
# Defines a shell function `git` that intercepts the specific subcommands
# the claude wrapper calls, recording them into $logdir/git.log (default
# $TMPROOT/git.log). Falls through to real git for anything we haven't
# stubbed.
#
# zsh note: nested function definitions do NOT close over their outer
# scope's locals — the inner git() can't see stub_git's `local logdir`.
# We write the path into a global (STUB_GIT_LOG) so the inner function
# can resolve it at call time. Learned this the hard way; original
# implementation failed with "read-only file system: /git.log" because
# $logdir was empty inside git().
#
# Using a shell function works for `git` because the claude wrapper calls
# it directly as `git worktree ...` — no env/command prefix. Contrast with
# `claude` which IS called through `command`, requiring PATH-based stubs.
stub_git() {
  STUB_GIT_LOG="${1:-$TMPROOT}/git.log"
  git() {
    echo "git $*" >> "$STUB_GIT_LOG"
    case "$1 $2" in
      "worktree add")
        # Args: worktree add <path> -b <branch>
        mkdir -p "$3"
        touch "$3/.git"
        return 0 ;;
      "worktree move")
        # Args: worktree move <from> <to>
        mkdir -p "$(dirname "$4")"
        mv "$3" "$4"
        return 0 ;;
      "worktree list")
        # Return the test's PWD — tests ensure PWD is the fixture repo root
        # before invoking the wrapper, so this matches what real git would
        # report in the NR==1 (main worktree) position.
        echo "$PWD"
        return 0 ;;
      "worktree remove")
        rm -rf "$3"
        return 0 ;;
    esac
    builtin command git "$@"
  }
}

# stub_cmd_via_path <name> <body>
# Writes an executable stub script that logs its invocation + env + cwd,
# then prepends the stub's dir to PATH. Use this for commands that the
# code under test invokes via `env VAR=x command <name>` — shell-function
# stubs are BYPASSED in that case because env and /usr/bin/command are
# real binaries that spawn fresh processes (no access to shell function
# table). Learned the hard way while testing the claude wrapper.
#
# Each stub logs to "$TMPROOT/<name>.log" so the test can inspect
# invocations post-hoc.
stub_cmd_via_path() {
  local name="$1"
  local stubdir="$TMPROOT/stub-bin"
  mkdir -p "$stubdir"
  cat > "$stubdir/$name" <<STUB
#!/usr/bin/env bash
# Test stub — records invocation to "$TMPROOT/$name.log"
{
  echo "=== $name invocation ==="
  echo "args: \$*"
  echo "cwd: \$PWD"
  echo "CLAUDE_PROJECT_SLUG: \${CLAUDE_PROJECT_SLUG:-<unset>}"
  echo "---"
} >> "$TMPROOT/$name.log"
exit 0
STUB
  chmod +x "$stubdir/$name"
  # Prepend — ensures real env/command find the stub before any real binary
  export PATH="$stubdir:$PATH"
}

# encode_cwd <path>
# Replicates Claude Code's session-history path encoding: both `/` and `.`
# become `-`. The wrapper uses this for session-history migration during
# adoption. Tests use this to predict where fixture session dirs will live.
#
# Guards against: encoding bug where wrapper used slash-only substitution
# but the real encoding includes dots too. Any test dealing with
# ~/.claude/projects/<encoded>/ paths must use this helper.
encode_cwd() {
  local p="$1"
  local e="${p//\//-}"
  echo "${e//./-}"
}
