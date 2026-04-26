#!/usr/bin/env zsh
# Dotfiles test runner.
# Usage:
#   tests/run.sh             run all *_test.zsh files
#   tests/run.sh wt          run only files whose name contains "wt"
#   tests/run.sh -v          verbose (print each passing assertion)
#
# Exit code: 0 if all tests pass, 1 otherwise.
#
# Design notes:
# - Each test is a function named test_* defined in a *_test.zsh file.
# - We spawn a subshell per test so EXIT traps (tempdir cleanup) run
#   correctly and state doesn't leak between tests.
# - DOTFILES_ROOT is exported so test files can resolve ~/dotfiles/shell/.aliases
#   from the subshell.
# - The runner intentionally avoids color/fancy output — TAP-ish lines are
#   greppable and diff-friendly.

set -u

# Resolve this script's dir BEFORE entering main() — inside a function, $0
# is the function name, not the script file, so ${0:A:h} gives the wrong path.
SCRIPT_DIR="${0:A:h}"

main() {
  local tests_dir="$SCRIPT_DIR"
  export DOTFILES_ROOT="${tests_dir:h}"
  export VERBOSE=0
  local filter=""

  local arg
  for arg in "$@"; do
    case "$arg" in
      -v|--verbose) VERBOSE=1 ;;
      -h|--help)
        sed -n '2,/^$/p' "$0" | sed 's|^# \{0,1\}||'
        return 0 ;;
      *) filter="$arg" ;;
    esac
  done

  local -a test_files
  if [[ -n "$filter" ]]; then
    test_files=($tests_dir/*${filter}*_test.zsh(N))
  else
    test_files=($tests_dir/*_test.zsh(N))
  fi

  if (( ${#test_files[@]} == 0 )); then
    print -u2 "run.sh: no test files matched${filter:+ filter '$filter'}"
    return 1
  fi

  local total_passed=0 total_failed=0
  local -a failed_tests

  # Note: `local test_file` + `for test_file` triggers zsh's "print assignment
  # after rebind" quirk and leaks `test_file=...` to stdout. `for` alone is
  # enough — the loop variable is scoped to main() already.
  for test_file in $test_files; do
    print "# ── ${test_file:t}"

    # Discover test_* functions in the file (in a quiet subshell)
    local -a test_fns
    test_fns=($(zsh -c "
      source '$tests_dir/lib.zsh' 2>/dev/null
      source '$test_file' 2>/dev/null
      print -l \${(ok)functions[(I)test_*]}
    "))

    if (( ${#test_fns[@]} == 0 )); then
      print "  (no tests defined)"
      continue
    fi

    for fn in $test_fns; do
      # Run in isolated subshell. Capture all output; pull the summary line
      # at the end to tally pass/fail counts, echo everything else verbatim.
      # The `always` block runs at subshell exit (after the test function
      # returns, even on error) to clean up TMPROOT. We can't use a plain
      # trap because setup_tmpdir doesn't own cleanup scope cleanly in zsh.
      #
      # zsh quirk: `local VAR` followed by a separate `VAR=value` assignment
      # causes zsh to ECHO `VAR=value` to stdout (behaves like `typeset -p`
      # after modification). Fold declaration + assignment onto one line to
      # silence this. Cost us time until we realized why the test output was
      # full of `output='__SUMMARY__ ...'` lines.
      local output="$(zsh -c "
        source '$tests_dir/lib.zsh'
        source '$test_file'
        CURRENT_TEST='$fn'
        export VERBOSE=$VERBOSE
        {
          $fn
          print \"__SUMMARY__ \$TESTS_PASSED \$TESTS_FAILED\"
        } always {
          [[ -n \"\${TMPROOT:-}\" && -d \"\$TMPROOT\" ]] && rm -rf \"\$TMPROOT\"
        }
      " 2>&1)"

      local summary="$(echo "$output" | awk '/^__SUMMARY__/{print; exit}')"
      local p="${${summary##__SUMMARY__ }%% *}"
      local f="${summary##* }"

      echo "$output" | grep -v '^__SUMMARY__' || true

      total_passed=$((total_passed + ${p:-0}))
      total_failed=$((total_failed + ${f:-0}))
      if (( ${f:-0} > 0 )); then
        failed_tests+=("${test_file:t}::$fn")
      fi
    done
  done

  print
  print "# ── summary"
  print "# passed: $total_passed"
  print "# failed: $total_failed"
  if (( total_failed > 0 )); then
    print "# failing tests:"
    local t
    for t in $failed_tests; do print "#   $t"; done
    return 1
  fi
  return 0
}

main "$@"
