#!/usr/bin/env bash
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$HOME/dotfiles-backup/$(date +%Y%m%d_%H%M%S)"
BACKED_UP=false
COPIED_EXAMPLES=()

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

info()    { echo -e "${GREEN}[dotfiles]${NC} $1"; }
warn()    { echo -e "${YELLOW}[dotfiles] WARNING:${NC} $1"; }
success() { echo -e "${GREEN}[dotfiles] ✓${NC} $1"; }
err()     { echo -e "${RED}[dotfiles] ERROR:${NC} $1" >&2; }

# Creates a symlink from $1 (repo file) to $2 (live path).
# Backs up $2 if it exists and is not already the correct symlink.
backup_and_link() {
  local src="$1"
  local dest="$2"

  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
    success "Already linked: $dest"
    return
  fi

  if [ -e "$dest" ] || [ -L "$dest" ]; then
    mkdir -p "$BACKUP_DIR"
    mv "$dest" "$BACKUP_DIR/$(basename "$dest")"
    BACKED_UP=true
    info "Backed up: $dest → $BACKUP_DIR/$(basename "$dest")"
  fi

  mkdir -p "$(dirname "$dest")"
  ln -sf "$src" "$dest"
  success "Linked: $dest → $src"
}

# Creates a gitignored real file from its .example template on first run.
seed_from_example() {
  local real="$DOTFILES_DIR/$1"
  local example="$real.example"

  if [ -e "$real" ]; then
    return
  fi
  if [ ! -f "$example" ]; then
    warn "Missing template: $example (skipping seed)"
    return
  fi
  cp "$example" "$real"
  COPIED_EXAMPLES+=("$1")
}

# ─── Step 1: Check macOS ──────────────────────────────────────────────────────
if [ "$(uname)" != "Darwin" ]; then
  err "This script is for macOS only."
  exit 1
fi

echo ""
info "Starting dotfiles install from $DOTFILES_DIR"
echo ""

# ─── Step 2: Bootstrap Homebrew (arch-aware) ─────────────────────────────────
if ! command -v brew &>/dev/null; then
  info "Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  # Apple Silicon → /opt/homebrew, Intel → /usr/local
  if [ "$(uname -m)" = "arm64" ]; then
    BREW_BIN="/opt/homebrew/bin/brew"
  else
    BREW_BIN="/usr/local/bin/brew"
  fi
  eval "$("$BREW_BIN" shellenv)"
else
  success "Homebrew already installed ($(brew --prefix))"
fi

# ─── Step 3: Install packages via Brewfile ────────────────────────────────────
info "Installing packages via Brewfile..."
brew bundle --file="$DOTFILES_DIR/Brewfile"
success "Brewfile packages installed"

echo ""
info "Creating symlinks..."

# ─── Step 4: Shell config ─────────────────────────────────────────────────────
backup_and_link "$DOTFILES_DIR/shell/.zshrc"    "$HOME/.zshrc"
backup_and_link "$DOTFILES_DIR/shell/.zprofile" "$HOME/.zprofile"

# ─── Step 5: Git config ───────────────────────────────────────────────────────
backup_and_link "$DOTFILES_DIR/git/.gitconfig" "$HOME/.gitconfig"

# ─── Step 6: Hyper terminal ───────────────────────────────────────────────────
backup_and_link "$DOTFILES_DIR/hyper/.hyper.js" "$HOME/.hyper.js"

# ─── Step 7: Claude Code settings ────────────────────────────────────────────
mkdir -p "$HOME/.claude"
backup_and_link "$DOTFILES_DIR/claude/settings.json"     "$HOME/.claude/settings.json"
backup_and_link "$DOTFILES_DIR/claude/keybindings.json"  "$HOME/.claude/keybindings.json"
backup_and_link "$DOTFILES_DIR/claude/agents"            "$HOME/.claude/agents"

# ─── Step 8: VS Code settings ─────────────────────────────────────────────────
VSCODE_USER="$HOME/Library/Application Support/Code/User"
if [ -d "$VSCODE_USER" ]; then
  backup_and_link "$DOTFILES_DIR/vscode/settings.json"    "$VSCODE_USER/settings.json"
  backup_and_link "$DOTFILES_DIR/vscode/keybindings.json" "$VSCODE_USER/keybindings.json"
else
  warn "VS Code User directory not found — skipping. Install VS Code and re-run."
fi

# ─── Step 9: SSH config ───────────────────────────────────────────────────────
echo ""
info "Checking SSH config..."
mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"

SSH_CONFIG="$HOME/.ssh/config"
SHARED_INCLUDE="Include $DOTFILES_DIR/ssh/config.shared"

if [ ! -f "$SSH_CONFIG" ]; then
  printf '%s\n\n# Add machine-specific Host entries below this line\n' "$SHARED_INCLUDE" > "$SSH_CONFIG"
  chmod 600 "$SSH_CONFIG"
  success "Created ~/.ssh/config with shared config included"
elif grep -qF "dotfiles/ssh/config.shared" "$SSH_CONFIG"; then
  success "~/.ssh/config already includes shared config"
else
  # Prepend the Include before any existing Host entries. No temp file needed —
  # capture the existing content then overwrite the file in one go.
  existing=$(cat "$SSH_CONFIG")
  printf '%s\n\n%s\n' "$SHARED_INCLUDE" "$existing" > "$SSH_CONFIG"
  chmod 600 "$SSH_CONFIG"
  success "Prepended shared SSH config Include to ~/.ssh/config"
fi

# ─── Step 10: Ensure bin scripts are executable ──────────────────────────────
if [ -d "$DOTFILES_DIR/bin" ]; then
  chmod +x "$DOTFILES_DIR/bin/"* 2>/dev/null || true
  success "bin/ scripts are executable"
fi

# ─── Step 11: Seed machine-specific files from .example templates ───────────
echo ""
info "Seeding machine-specific files..."

MACHINE_FILES_CONF="$DOTFILES_DIR/shell/machine-files.conf"
if [ -f "$MACHINE_FILES_CONF" ]; then
  while IFS= read -r f; do
    # Skip blank lines and comments
    [[ -z "$f" || "$f" == \#* ]] && continue
    seed_from_example "$f"
  done < "$MACHINE_FILES_CONF"
else
  warn "machine-files.conf not found — skipping seed step"
fi

if [ ${#COPIED_EXAMPLES[@]} -gt 0 ]; then
  info "Created ${#COPIED_EXAMPLES[@]} new machine-specific file(s) from .example templates."
else
  success "All machine-specific files already exist."
fi

# ─── Summary ──────────────────────────────────────────────────────────────────
echo ""
info "Done!"
if [ "$BACKED_UP" = true ]; then
  info "Backups stored in: $BACKUP_DIR"
fi

if [ ${#COPIED_EXAMPLES[@]} -gt 0 ]; then
  echo ""
  warn "Fill in these files before using multi-account features:"
  for f in "${COPIED_EXAMPLES[@]}"; do
    echo -e "  ${YELLOW}→${NC} $DOTFILES_DIR/$f"
  done
fi

echo ""
info "Open a new shell or run:  source ~/.zshrc"
info "Verify setup with:        claude-doctor"
echo ""
