# dotfiles

Personal dotfiles for macOS. Shell (zsh), git, Hyper, VS Code, Claude Code, and
a handful of `claude-*` helper scripts on `PATH`.

Designed to travel cleanly across machines and jobs: work identity,
personal identity, and each project's config live in gitignored files. The
tracked files stay generic and contain no employer-specific info.

## Bootstrap a new machine

```bash
xcode-select --install

# First-ever clone uses HTTPS — SSH keys aren't set up yet on a fresh machine.
# After bootstrap, swap the remote to SSH (see below).
git clone https://github.com/gabe-hernandez/dotfiles.git ~/dotfiles

# install.sh will seed all machine-specific files from their .example templates on first run
bash ~/dotfiles/install.sh

# Then fill in the files it reports — see the "Machine-specific files" table below
source ~/.zshrc
```

Then set up SSH keys (below) and log in to the `gh` CLI for each account.

Once your personal SSH key is on GitHub, switch this repo's remote to SSH so
future `git push` uses the personal host alias:

```bash
git -C ~/dotfiles remote set-url origin git@github.com-personal:gabe-hernandez/dotfiles.git
```

## Machine-specific files (gitignored)

| File | Purpose |
|---|---|
| `.extra` | Personal secrets — GitHub PATs (`GITHUB_TOKEN_WORK`, `GITHUB_TOKEN_PERSONAL`). Sourced by `.zshrc`. |
| `shell/.path` | Machine-specific `PATH` extensions. Brew `shellenv` is in `.zprofile`; nvm is lazy-loaded in `.aliases`. |
| `shell/.aliases.local` | Project / job-specific shortcuts (e.g. `alias fe="cd ~/Work/foo"`) and env vars (`CLAUDE_WORK_PATH`, `CLAUDE_SIBLING_PAIRS`). Sourced after `.aliases`. |
| `git/.gitconfig-work` | Work git identity (`user.name` / `user.email`) + `core.sshCommand` picking the work SSH key. Auto-loaded for any repo under `~/Work/` via `includeIf`. |
| `git/.gitconfig-personal` | Personal git identity + `core.sshCommand` picking the personal SSH key. Auto-loaded for any repo under `~/` via `includeIf`; the `~/Work/` include overrides it. |
| `claude/identity.yaml` | Personal identity used by `claude-*` scripts (Notion user ID, GitHub handle). |

Every one of these has a tracked `.example` template. Nothing in the public
repo contains real credentials or employer-identifying info.

## SSH accounts

Two SSH keys, chosen by folder rather than by host alias:

| Folder | Key | How |
|---|---|---|
| `~/Work/` | `~/.ssh/id_ed25519` | `core.sshCommand` in `.gitconfig-work` |
| rest of `~/` | `~/.ssh/personal` | `core.sshCommand` in `.gitconfig-personal` |

Remotes stay plain `git@github.com:owner/repo.git`, so tools that match a
checkout to its GitHub repo by remote URL (the Claude desktop app, for one)
recognise them. Don't use `url.insteadOf` rewrites for this: two rewrites of
the same prefix tie, and git applies the first one defined, which is the
personal one even inside `~/Work/`.

The `github.com-work` / `github.com-personal` host aliases in
`ssh/config.shared` still work for `ssh -T` checks and older clones.

Set up keys (one-time per machine):

```bash
# If the key files don't already exist:
ssh-keygen -t ed25519 -C "work"     -f ~/.ssh/id_ed25519
ssh-keygen -t ed25519 -C "personal" -f ~/.ssh/personal

# Add each public key to the matching GitHub account:
cat ~/.ssh/id_ed25519.pub | pbcopy   # → github.com/settings/keys as the WORK account
cat ~/.ssh/personal.pub   | pbcopy   # → github.com/settings/keys as the PERSONAL account

# Verify
ssh -T git@github.com-work         # should print "Hi <work-user>!"
ssh -T git@github.com-personal     # should print "Hi <personal-user>!"
```

## `gh` CLI (two accounts)

Log in to each account separately with a PAT (classic, scopes: `repo`,
`workflow`, `read:org`, `gist`). Browser-based device-code flow is flaky for
the second account — use `--with-token` instead:

```bash
echo "<work-PAT>"     | gh auth login --hostname github.com --git-protocol ssh --with-token
echo "<personal-PAT>" | gh auth login --hostname github.com --git-protocol ssh --with-token

gh auth status   # should list both users
```

Once both are logged in, the shell picks the right one automatically:

- `shell/.aliases` installs a `chpwd` zsh hook (`auto_gh_account`) that sets
  `GH_TOKEN` per-shell based on CWD.
- Inside `$CLAUDE_WORK_PATH` (e.g. `~/Work/`) → uses `GITHUB_TOKEN_WORK`.
- Inside any `$CLAUDE_PERSONAL_PATHS` entry (e.g. `~/personal/`, `~/dotfiles`) → uses `GITHUB_TOKEN_PERSONAL`.
- Each terminal is independent — no global flipping with `gh auth switch`.

Helpers:

| Command | What it does |
|---|---|
| `ghw` | Prints the currently active gh user. |
| `ghs` | `gh auth switch` — flips the *stored* active account (global). |

## Tracked symlinks

`install.sh` creates these on first run and after any re-run:

| Live path | Repo source |
|---|---|
| `~/.zshrc` | `shell/.zshrc` |
| `~/.zprofile` | `shell/.zprofile` |
| `~/.gitconfig` | `git/.gitconfig` |
| `~/.hyper.js` | `hyper/.hyper.js` |
| `~/.claude/settings.json` | `claude/settings.json` |
| `~/.claude/keybindings.json` | `claude/keybindings.json` |
| `~/Library/Application Support/Code/User/settings.json` | `vscode/settings.json` |
| `~/Library/Application Support/Code/User/keybindings.json` | `vscode/keybindings.json` |

SSH is **not** symlinked — `~/.ssh/config` is created with an
`Include ~/dotfiles/ssh/config.shared` directive so your machine-specific SSH
entries (like VPN jump hosts) can live alongside the shared ones.

The per-account gitconfigs and the Claude statusline script are referenced by
absolute path, so they don't need symlinks.

## `~/dotfiles/bin/` (on `PATH`)

Portable helper scripts. Invoked the same way in any repo:

| Script | What it does |
|---|---|
| `claude-pr "title" [gh flags]` | Pushes current branch and opens a GitHub PR. Reads PR body from stdin (heredoc). Auto-appends `./.notion-url` contents if present. Passes extra args through to `gh pr create` (e.g. `--draft`, `--base`). |
| `claude-sync-main` | Detects the default branch, fast-forwards it to origin, reinstalls only if any `yarn.lock`/`package-lock.json`/`pnpm-lock.yaml` changed. Aborts on dirty tree. |
| `claude-preflight [base]` | Delegates to `$REPO/.claude/local/preflight.sh`. Project defines what "ready to ship" means. |
| `claude-doctor` | Prints current git identity, gh account, SSH auth status, tool availability, and dotfiles machine-specific files. Run it when you're unsure which account you'll act as. |

These are user-layer tools; they work on any repo regardless of employer.

## Directory layout this setup assumes

```
~/Work/                 # work repos (→ work git identity, work gh account, work SSH key)
~/personal/             # personal repos (→ personal git identity, personal gh account, personal SSH key)
~/dotfiles/             # this repo (treated as personal)
```

Change those paths in `shell/.aliases.local` (`CLAUDE_WORK_PATH`,
`CLAUDE_PERSONAL_PATHS`) and in `git/.gitconfig` (the `includeIf "gitdir:..."`
lines) if your layout is different.

## Re-running install

`install.sh` is idempotent. Existing live files are backed up to
`~/dotfiles-backup/<timestamp>/` before being replaced with the current
symlinks.
