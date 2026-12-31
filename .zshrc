# .zshrc - minimal standalone zsh config

# PATH
[ -d /opt/homebrew/bin ] && export PATH=/opt/homebrew/bin:$PATH
[ -d $HOME/.bun/bin ] && export PATH=$HOME/.bun/bin:$PATH
[ -d /opt/homebrew/opt/rustup/bin ] && export PATH=/opt/homebrew/opt/rustup/bin:$PATH
[ -d $HOME/.cargo/bin ] && export PATH=$HOME/.cargo/bin:$PATH
[ -d $HOME/.orbstack/bin ] && export PATH=$HOME/.orbstack/bin:$PATH
[ -d $HOME/.local/share/go/bin ] && export PATH=$HOME/.local/share/go/bin:$PATH

# Environment
export EDITOR=vim
export CODEX_SANDBOX_NETWORK_DISABLED=0
export HOMEBREW_BUNDLE_FILE=~/.dotfiles/Brewfile
[ -f ~/.Brewfile ] && export HOMEBREW_BUNDLE_FILE=~/.Brewfile
export CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1
export GOPATH="$HOME/.local/share/go"
export WRANGLER_CONFIG_DIR=.wrangler
# gcloud: one interpreter (with numpy for IAP tunnels) for every CLOUDSDK_CONFIG dir
export CLOUDSDK_PYTHON=$HOME/.config/gcloud/virtenv/bin/python3.14

# History
HISTFILE=~/.zsh_history
HISTSIZE=10000
SAVEHIST=10000
setopt hist_ignore_dups
setopt hist_ignore_space
setopt share_history

# Completion
fpath=("$HOME/.zsh/completions" $fpath)
autoload -U compinit
compinit

# Options
setopt auto_cd
setopt auto_pushd
setopt correct
setopt list_packed
setopt nolistbeep
disable log

# Keybindings (emacs mode)
bindkey -e
autoload history-search-end
zle -N history-beginning-search-backward-end history-search-end
zle -N history-beginning-search-forward-end history-search-end
bindkey "^p" history-beginning-search-backward-end
bindkey "^n" history-beginning-search-forward-end

# Source shared configs
[ -f ~/.alias ] && source ~/.alias
[ -f ~/.alias.local ] && source ~/.alias.local
[ -f ~/.zshrc.local ] && source ~/.zshrc.local

# ssh-agent (macOS keychain)
if [ -n "$SSH_AUTH_SOCK" ] && [ -f ~/.ssh/id_ed25519 ]; then
    KEY_FINGERPRINT=$(ssh-keygen -lf ~/.ssh/id_ed25519.pub | awk '{print $2}')
    if ! ssh-add -l 2>/dev/null | grep -q "$KEY_FINGERPRINT"; then
        ssh-add --apple-use-keychain ~/.ssh/id_ed25519
    fi
fi

# Tab title: show current directory name, prefixed with [host] when SSH'd in
if [ -n "$SSH_TTY" ]; then
    precmd() { print -Pn "\e]0;[${HOST%%.*}] %1~\a" }
else
    precmd() { print -Pn "\e]0;%1~\a" }
fi

# Tool initialization
command -v direnv >/dev/null && eval "$(direnv hook zsh)"
command -v mise >/dev/null && eval "$(mise activate zsh)"
# After mise activate: wrappers here (bin/ticktick) must shadow mise tool bins.
[ -d $HOME/.local/bin ] && export PATH=$HOME/.local/bin:$PATH
command -v zoxide >/dev/null && eval "$(zoxide init zsh)"
command -v starship >/dev/null && eval "$(starship init zsh)"

# Agents write bash-style `for x in $VAR` / `set -- $VAR`; Claude Code's Bash tool
# captures shell options from this file, so split words there as bash does.
[[ -n $CLAUDECODE ]] && setopt sh_word_split
