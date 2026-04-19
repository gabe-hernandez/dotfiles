# Login-shell init. Runs once per login shell (new terminal window/tab)
# rather than per interactive shell — so put expensive setup that's safe
# to resolve once here, not in .zshrc.

# Homebrew: sets PATH, MANPATH, INFOPATH. ~100–200ms depending on disk.
if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -x /usr/local/bin/brew ]]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi
