#!/usr/bin/env zsh
# Tests for the lazy nvm stub pattern in shell/.aliases.
#
# The pattern: source the .aliases file defines stub functions for
# nvm/node/npm/npx/yarn/pnpm. On first invocation, the stub:
#   1. unsets itself (and its siblings)
#   2. sources nvm.sh
#   3. replays the call with the now-real command
#
# This defers nvm's ~200-500ms startup cost until the user actually runs
# one of those commands.
#
# .aliases probes a list of candidate nvm.sh paths. In tests we set
# DOTFILES_NVM_SH_CANDIDATES to point at our fixture only, so real brew/nvm
# installations on the test machine don't shadow the fixture (would have
# bitten us otherwise — /opt/homebrew/opt/nvm/nvm.sh exists on many macs).
#
# Guards against: `feedback_use_yarn_scripts` — "nvm stubs self-heal via
# yarn/node." Regressions where the lazy pattern breaks (stub doesn't
# self-unset, or loops) would re-introduce the 200–500ms shell startup cost.

readonly ALIASES_FILE="$DOTFILES_ROOT/shell/.aliases"

# Install a fixture nvm.sh at $HOME/.nvm/nvm.sh that defines a marker function
# for each nvm-provided command. The fixture writes its name to $TMPROOT/fixture.log
# so tests can verify the real fixture ran (vs a system nvm).
_install_fixture_nvm() {
  mkdir -p "$HOME/.nvm"
  cat > "$HOME/.nvm/nvm.sh" <<FIXTURE
# Test fixture nvm.sh — mimics what real nvm.sh does: defines the commands
# the stubs stand in for.
_log() { echo "fixture: \$1" >> "$TMPROOT/fixture.log"; }
nvm()   { _log nvm; echo "fixture-nvm \$*"; }
node()  { _log node; echo "fixture-node \$*"; }
npm()   { _log npm; echo "fixture-npm \$*"; }
npx()   { _log npx; echo "fixture-npx \$*"; }
yarn()  { _log yarn; echo "fixture-yarn \$*"; }
pnpm()  { _log pnpm; echo "fixture-pnpm \$*"; }
FIXTURE
}

# Source the nvm-stub block from .aliases. Do this in the current shell so
# we can inspect the resulting function definitions. We can't use
# extract_function because the nvm block isn't a named function — it's
# top-level code between comment markers. Instead we use awk to extract
# the "── Lazy nvm ──" section.
_source_nvm_block() {
  local block
  block=$(awk '/^# ── Lazy nvm/{in_block=1} in_block; /^# ── Per-directory gh/{in_block=0}' "$ALIASES_FILE")
  eval "$block"
}

test_stubs_defined_when_candidate_exists() {
  setup_tmpdir
  export HOME="$TMPROOT/home"
  _install_fixture_nvm
  export DOTFILES_NVM_SH_CANDIDATES="$HOME/.nvm/nvm.sh"
  _source_nvm_block

  # Each of the 6 commands should now be a shell function (the stub)
  for cmd in nvm node npm npx yarn pnpm; do
    if [[ $(type -w "$cmd" 2>/dev/null) == *": function"* ]]; then
      pass "$cmd is defined as a function (stub)"
    else
      fail "$cmd is not a function" "type -w output: $(type -w "$cmd" 2>/dev/null || echo 'not found')"
    fi
  done
}

test_first_invocation_loads_real_nvm() {
  setup_tmpdir
  export HOME="$TMPROOT/home"
  _install_fixture_nvm
  export DOTFILES_NVM_SH_CANDIDATES="$HOME/.nvm/nvm.sh"
  _source_nvm_block

  # Invoke the yarn stub. It should:
  # 1. Unset all 6 stubs
  # 2. Source the fixture nvm.sh (which redefines yarn)
  # 3. Replay the call, hitting the fixture's yarn function
  local out; out=$(yarn --version)
  assert_contains "$out" "fixture-yarn --version" "fixture yarn ran after lazy-load"
  assert_file_exists "$TMPROOT/fixture.log" "fixture's _log was called"
  assert_contains "$(<$TMPROOT/fixture.log)" "yarn" "fixture logged the yarn invocation"
}

test_stubs_unset_after_first_call() {
  # After the lazy-load fires, the stubs should be replaced by the REAL
  # (fixture) commands. Verify that invoking again doesn't re-trigger the
  # stub → source → replay path (which would infinite-loop in the worst
  # case, or just waste time in the best).
  setup_tmpdir
  export HOME="$TMPROOT/home"
  _install_fixture_nvm
  export DOTFILES_NVM_SH_CANDIDATES="$HOME/.nvm/nvm.sh"
  _source_nvm_block

  node --version >/dev/null   # triggers lazy-load
  # After first call, the stub should be gone — "node" is now the fixture's function
  # We can verify by checking that the fixture.log only grew once per invocation,
  # meaning the stub didn't wrap the call again.
  local lines_before; lines_before=$(wc -l < "$TMPROOT/fixture.log")
  node --version >/dev/null
  local lines_after; lines_after=$(wc -l < "$TMPROOT/fixture.log")
  local delta=$((lines_after - lines_before))
  assert_eq "1" "$delta" "second invocation logs exactly one entry (stub gone)"
}

test_no_stubs_when_no_candidate_exists() {
  # When the candidate list has no valid file, the block should leave
  # nvm/node/npm undefined. Override the candidate list to point at a
  # definitely-nonexistent path so the result is deterministic regardless
  # of what's installed on the host machine.
  setup_tmpdir
  export DOTFILES_NVM_SH_CANDIDATES="$TMPROOT/does-not-exist/nvm.sh"
  _source_nvm_block

  for cmd in nvm node npm npx yarn pnpm; do
    if [[ $(type -w "$cmd" 2>/dev/null) == *": function"* ]]; then
      fail "$cmd should not be a function when no nvm.sh found"
    else
      pass "$cmd not stubbed when no nvm.sh candidate"
    fi
  done
}
