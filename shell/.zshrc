# Completions — cache zcompdump; rebuild at most once per 24h to skip the slow
# security scan. Saves ~100ms on every interactive shell.
autoload -Uz compinit
if [[ -n ~/.zcompdump(#qN.mh+24) ]]; then
  compinit -d ~/.zcompdump
else
  compinit -C -d ~/.zcompdump
fi
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'

autoload -Uz vcs_info
precmd() { vcs_info }

zstyle ':vcs_info:git:*' formats '%b '

setopt PROMPT_SUBST

# Locale-independent git state helper (shared with statusline)
source ~/dotfiles/shell/git-state.zsh

git_color() { _git_state_prompt_fg "$(_git_state)" "$1" }

PROMPT='%B%F{green} %~$(git_color ${vcs_info_msg_0_})%0(?..%F{magenta} [%?])%f%b λ '

# Load the shell dotfiles in dependency order:
#   .path          — machine-specific PATH extensions (gitignored)
#   .exports       — shared exported env vars (EDITOR, etc.)
#   .extra         — secrets (gitignored); must load BEFORE .aliases so
#                    auto_gh_account sees GITHUB_TOKEN_* at hook-install time
#   .aliases       — functions + aliases; defines auto_gh_account + lazy-nvm stubs
#   .aliases.local — machine/job-specific (gitignored); sets CLAUDE_WORK_PATH etc.
for file in ~/dotfiles/shell/.{path,exports} ~/dotfiles/.extra ~/dotfiles/shell/.{aliases,aliases.local}; do
	[ -f "$file" ] && source "$file";
done;
unset file;

export PATH="$HOME/dotfiles/bin:$HOME/.local/bin:$PATH"

# Prime GH_TOKEN for the initial shell now that all env + config is loaded.
# The chpwd hook defined in .aliases handles every subsequent cd.
typeset -f auto_gh_account &>/dev/null && auto_gh_account
export PATH="/opt/homebrew/opt/postgresql@17/bin:$PATH"
