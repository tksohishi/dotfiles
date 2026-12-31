#!/bin/bash
set -e

DOTFILES_DIR="$(cd "$(dirname "$0")" && pwd)"
SKIP_BREW=false
SKIP_MACOS=false
SKIP_AGENTS=false

for arg in "$@"; do
    case "$arg" in
        --skip-brew) SKIP_BREW=true ;;
        --skip-macos) SKIP_MACOS=true ;;
        --skip-agents) SKIP_AGENTS=true ;;
        -h|--help)
            echo "Usage: $(basename "$0") [--skip-brew] [--skip-macos] [--skip-agents]"
            echo "  --skip-brew   skip Homebrew install and Brewfile bundle"
            echo "  --skip-macos  skip macOS defaults (macos.sh)"
            echo "  --skip-agents skip agent configs, hooks, skills and bin/ (scripts/install-agents.sh)"
            echo "Installs from ~/.Brewfile when it exists, otherwise from the repo's Brewfile."
            exit 0
            ;;
        *)
            echo "Unknown option: $arg (see --help)" >&2
            exit 1
            ;;
    esac
done

# A machine with its own app list keeps it in ~/.Brewfile, which replaces the repo's (.zshrc makes the same choice)
BREWFILE="$DOTFILES_DIR/Brewfile"
[ -f "$HOME/.Brewfile" ] && BREWFILE="$HOME/.Brewfile"

files=(
    .alias
    .vimrc
    .gitconfig
    .zshrc
    .zshenv
    .gitignore_global
    .tmux.conf
    .config/starship.toml
    .config/ghostty/config
    .config/mise/config.toml
    .config/aube/config.toml
    .config/zed/settings.json
    .config/httpie/config.json
    .config/herdr/config.toml
)

count() { grep -c "^$1 " "$BREWFILE" || true; }

echo "This will set up $HOME:"
echo ""
if [ "$SKIP_BREW" = false ]; then
    echo "  Apps:     $BREWFILE ($(count brew) formulae, $(count cask) casks, $(count mas) App Store apps)"
else
    echo "  Apps:     skipped"
fi
[ "$SKIP_MACOS" = false ] && echo "  macOS:    defaults from macos.sh" || echo "  macOS:    skipped"
[ "$SKIP_AGENTS" = false ] && echo "  Agents:   configs, hooks, skills and bin/" || echo "  Agents:   skipped"
echo "  Dotfiles: existing files are backed up to .bak"
printf "    %s\n" "${files[@]}"
echo ""
read -r -p "Proceed? [y/N] " answer || true
[[ "$answer" =~ ^[Yy]$ ]] || exit 0

if [ "$SKIP_BREW" = false ]; then
    # Ask for sudo password upfront and keep session alive
    echo "You will be prompted for your macOS password for Homebrew setup."
    password_casks=$(grep '# Password prompt:' "$BREWFILE" | sed 's/.*cask "\([^"]*\)".*/\1/')
    if [ -n "$password_casks" ]; then
        echo "These casks will also prompt for your password during installation:"
        echo "$password_casks" | while read -r c; do echo "  - $c"; done
    fi
    sudo -v
    while true; do sudo -n true; sleep 60; kill -0 "$$" || exit; done 2>/dev/null &

    # Install Homebrew if not present
    if ! command -v brew &>/dev/null; then
        echo "Installing Homebrew..."
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        eval "$(/opt/homebrew/bin/brew shellenv)"
    fi

    # Homebrew refuses to load formulae from third-party taps until they are trusted
    for tap in $(sed -n 's/^tap "\([^"]*\)".*/\1/p' "$BREWFILE"); do
        brew tap "$tap" && brew trust --tap "$tap"
    done

    # A package dropped from the Brewfile stays installed and can clash with its replacement (agy vs antigravity-cli)
    # Without --force, cleanup lists what it would remove and asks before removing anything
    HOMEBREW_BUNDLE_FILE="$BREWFILE" brew bundle cleanup || true

    # Install all packages, apps, and App Store apps (no upgrades)
    echo "Installing packages from $BREWFILE..."
    HOMEBREW_BUNDLE_FILE="$BREWFILE" brew bundle --no-upgrade || echo "Some packages failed to install (see above). Continuing..."
fi

# Symlink dotfiles
echo ""
for f in "${files[@]}"; do
    target="$HOME/$f"
    source="$DOTFILES_DIR/$f"

    mkdir -p "$(dirname "$target")"

    if [ -L "$target" ]; then
        rm "$target"
    elif [ -f "$target" ]; then
        echo "Backing up $target to $target.bak"
        mv "$target" "$target.bak"
    fi

    ln -s "$source" "$target"
    echo "Linked $f"
done

# ── dnsmasq ───────────────────────────────────────────────────
brew_etc="${HOMEBREW_PREFIX:-/opt/homebrew}/etc"
if [ -d "$brew_etc/dnsmasq.d" ]; then
    target="$brew_etc/dnsmasq.d/test.conf"
    source="$DOTFILES_DIR/dnsmasq/test.conf"
    if [ -L "$target" ]; then
        rm "$target"
    elif [ -f "$target" ]; then
        mv "$target" "$target.bak"
    fi
    ln -s "$source" "$target"
    echo "Linked dnsmasq/test.conf -> $target"

    # Enable conf-dir include if not already
    dnsmasq_conf="$brew_etc/dnsmasq.conf"
    if grep -q '^#conf-dir=/opt/homebrew/etc/dnsmasq.d/,\*\.conf' "$dnsmasq_conf" 2>/dev/null; then
        sed -i '' 's|^#conf-dir=/opt/homebrew/etc/dnsmasq.d/,\*\.conf|conf-dir=/opt/homebrew/etc/dnsmasq.d/,*.conf|' "$dnsmasq_conf"
        echo "Enabled conf-dir in dnsmasq.conf"
    fi

    echo ""
    echo "dnsmasq post-install (requires sudo):"
    echo "  sudo brew services start dnsmasq"
    echo "  sudo mkdir -p /etc/resolver"
    echo "  echo 'nameserver 127.0.0.1' | sudo tee /etc/resolver/test"
fi

# ── caddy ─────────────────────────────────────────────────────
if command -v caddy &>/dev/null; then
    local_caddy="$DOTFILES_DIR/.config/caddy/Caddyfile.local"
    target="$brew_etc/Caddyfile"
    if [ -f "$local_caddy" ]; then
        if [ -L "$target" ]; then
            rm "$target"
        elif [ -f "$target" ]; then
            mv "$target" "$target.bak"
        fi
        ln -s "$local_caddy" "$target"
        echo "Linked Caddyfile.local -> $target"
    else
        echo "Skipped Caddy (no .config/caddy/Caddyfile.local found, see Caddyfile.example)"
    fi

    echo ""
    echo "Caddy post-install:"
    echo "  caddy trust   # trust local CA (requires sudo)"
    echo "  brew services start caddy"
fi

# ── macOS defaults ────────────────────────────────────────────
if [ "$SKIP_MACOS" = false ]; then
    echo ""
    echo "Applying macOS defaults..."
    bash "$DOTFILES_DIR/macos.sh"
fi

# ── Editor settings (VS Code, Cursor, Windsurf, Antigravity) ───
bash "$DOTFILES_DIR/scripts/sync-editor-settings.sh"

# ── Git hooks ─────────────────────────────────────────────────
git -C "$DOTFILES_DIR" config core.hooksPath hooks
echo "Configured git hooks from hooks/"

# ── mise tools ────────────────────────────────────────────────
# Before install-agents.sh: bun and node come only from mise.
# The node postinstall in mise config enables pnpm via corepack.
if command -v mise &>/dev/null; then
    echo ""
    echo "Installing mise tools..."
    mise install
    eval "$(mise activate bash --shims)"
fi

# ── Google Japanese Input (copy, not symlink) ─────────────────
# The IME rewrites config1.db on save, which would replace a symlink.
gime_dir="$HOME/Library/Application Support/Google/JapaneseInput"
if [ ! -f "$gime_dir/config1.db" ]; then
    mkdir -p "$gime_dir"
    cp "$DOTFILES_DIR/googleime/config1.db" "$gime_dir/config1.db"
    echo "Copied googleime/config1.db -> $gime_dir/config1.db"
else
    echo "Skipped googleime/config1.db (already exists)"
fi

if [ "$SKIP_AGENTS" = false ]; then
    bash "$DOTFILES_DIR/scripts/install-agents.sh"
fi

echo ""
echo "Done."

# Remind about apps that need manual installation
manual=$(grep '^# Manual install:' "$BREWFILE" | sed 's/^# Manual install: //')
if [ -n "$manual" ]; then
    echo ""
    echo "The following apps need manual installation:"
    echo "$manual" | while read -r app; do
        echo "  - $app"
    done
fi
