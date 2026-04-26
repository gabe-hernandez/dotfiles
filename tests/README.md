# Dotfiles tests

Local tests for the shell functions in `~/dotfiles/shell/.aliases` and friends.

## Why these exist

Every test in this suite was written in response to a real bug we shipped and then had to debug. The shell code in this repo sits on critical paths (shell init, git worktree management, auto-account-switching) and failures are silent or easy to miss. The tests are the honest way to stop re-learning the same lessons.

Specific incidents that motivated individual tests are cited in each test file — look for `# Guards against: …` comments.

## Running

```sh
cd ~/dotfiles
tests/run.sh             # run everything
tests/run.sh wt          # run only tests whose filename matches "wt"
tests/run.sh -v          # verbose (print each assertion)
```

Exit 0 on success, 1 if any test failed.

No external dependencies — pure zsh + POSIX utilities (`mktemp`, `git`, `awk`, `mv`). That's deliberate: the suite needs to be runnable immediately on any machine the dotfiles land on, with no `brew install` step.

## Layout

```
tests/
├── README.md               # this file
├── run.sh                  # test discovery + runner
├── lib.zsh                 # assertion helpers + fixture utilities
├── wt_test.zsh             # wt() — worktree cd helper
├── auto_gh_test.zsh        # auto_gh_account() — per-path GH token switch
├── claude_wrapper_test.zsh # claude() wrapper — worktrees + project nesting
└── nvm_stubs_test.zsh      # lazy nvm/node/npm/yarn stubs
```

Each `*_test.zsh` file defines `test_<description>` functions. The runner iterates them; anything that errors (via `fail` or an unhandled nonzero) marks that test failed.

## Conventions

- **One concern per test function.** Smaller failure localization.
- **Every test starts with `setup_tmpdir`** which creates an isolated tempdir and registers cleanup via an EXIT trap.
- **Stubbing external commands**:
  - For commands called directly in the code under test (e.g. `git worktree add`), define a shell function that records the invocation. See `lib.zsh::stub_git`.
  - For commands called through `env ... command ...` (which is common in the claude wrapper), **shell-function stubs don't work** — `/usr/bin/env` and `/usr/bin/command` are real binaries that don't see shell functions. Use `stub_cmd_via_path` to write an executable stub into a tempdir and prepend to `PATH`. This lesson cost real debugging time; the env+command bypass is the most common testing trap in this codebase.
- **Extract the function under test**, don't source the whole `.aliases`. Sourcing the full file runs unrelated init (gh auto-switch, sibling-repo pairing, nvm lazy-loading) which pollutes the test environment. Use `extract_function` from `lib.zsh`.
- **Assert on observable state**, not just on stdout/stderr. Files created, variables exported, exit codes — all more reliable than eyeballing log lines.

## Adding a new test

1. Pick the right file (or create `<component>_test.zsh` for a new component).
2. Write a `test_<snake_case_description>` function.
3. Start the body with `setup_tmpdir`.
4. Do setup, invoke the function under test, assert.
5. If the test guards against a past incident, add a comment naming it:
   ```sh
   # Guards against: encoding bug discovered 2026-04-21 where wrapper used
   # slash-only substitution but real encoding uses slash AND dot.
   ```

## Known limitations

- **Can't test real `claude`, `git`, or `gh` binaries.** Stubs only simulate expected behavior. If the real binary changes its contract, our tests pass but the wrapper breaks.
- **Can't test `chpwd` hook behavior** — zsh's `chpwd` only fires from interactive shells with the hook loaded; a `zsh -c` subshell doesn't. `auto_gh_account` can be tested as a function; the hook wiring itself is trusted to be correct.
- **Can't test anything requiring a real GitHub token** — PAT repo-scope 404 behavior is documented in `~/.claude/projects/.../memory/reference_gh_auto_switch.md` but only reproducible with real creds.

The tests are **guards against regression**, not proofs of correctness. When a new bug shows up, write the test first.
