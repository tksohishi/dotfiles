#!/bin/bash
set -e

DOTFILES_DIR="$(cd "$(dirname "$0")" && pwd)"
SKIP_BREW=false
SKIP_MACOS=false

for arg in "$@"; do
    case "$arg" in
        --skip-brew) SKIP_BREW=true ;;
        --skip-macos) SKIP_MACOS=true ;;
        -h|--help)
            echo "Usage: $(basename "$0") [--skip-brew] [--skip-macos]"
            echo "  --skip-brew   skip Homebrew install and Brewfile bundle"
            echo "  --skip-macos  skip macOS defaults (macos.sh)"
            exit 0
            ;;
    esac
done

if [ "$SKIP_BREW" = false ]; then
    # Ask for sudo password upfront and keep session alive
    echo "You will be prompted for your macOS password for Homebrew setup."
    password_casks=$(grep '# Password prompt:' "$DOTFILES_DIR/Brewfile" | sed 's/.*cask "\([^"]*\)".*/\1/')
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
    for tap in $(sed -n 's/^tap "\([^"]*\)".*/\1/p' "$DOTFILES_DIR/Brewfile"); do
        brew tap "$tap" && brew trust --tap "$tap"
    done

    # A package dropped from the Brewfile stays installed and can clash with its replacement (agy vs antigravity-cli)
    # Without --force, cleanup lists what it would remove and asks before removing anything
    HOMEBREW_BUNDLE_FILE="$DOTFILES_DIR/Brewfile" brew bundle cleanup || true

    # Install all packages, apps, and App Store apps (no upgrades)
    echo "Installing packages from Brewfile..."
    HOMEBREW_BUNDLE_FILE="$DOTFILES_DIR/Brewfile" brew bundle --no-upgrade || echo "Some packages failed to install (see above). Continuing..."
fi

# Symlink dotfiles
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

echo ""
echo "Symlinking dotfiles to $HOME:"
echo ""
printf "  %s\n" "${files[@]}"
echo ""
read -p "Proceed? [y/N] " answer
[[ "$answer" =~ ^[Yy]$ ]] || exit 0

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

# ── Personal binaries (bin/* -> ~/.local/bin/) ────────────────
if [ -d "$DOTFILES_DIR/bin" ]; then
    mkdir -p "$HOME/.local/bin"
    for src in "$DOTFILES_DIR"/bin/*; do
        [ -e "$src" ] || continue
        name="$(basename "$src")"
        target="$HOME/.local/bin/$name"
        if [ -L "$target" ]; then
            rm "$target"
        elif [ -f "$target" ]; then
            echo "Backing up $target to $target.bak"
            mv "$target" "$target.bak"
        fi
        ln -s "$src" "$target"
        echo "Linked bin/$name -> ~/.local/bin/$name"
    done
fi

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
# Before the agent section: bun and node come only from mise.
# The node postinstall in mise config enables pnpm via corepack.
if command -v mise &>/dev/null; then
    echo ""
    echo "Installing mise tools..."
    mise install
    eval "$(mise activate bash --shims)"
fi

# ── AI agent tool configs ─────────────────────────────────────
echo ""
echo "Installing AI agent tool configs..."

# Sync Claude Code allowlist into Codex prefix rules
if [ -f "$DOTFILES_DIR/scripts/sync-allowlist.ts" ]; then
    if command -v bun &>/dev/null; then
        bun "$DOTFILES_DIR/scripts/sync-allowlist.ts"
    else
        echo "Skipping allowlist sync (bun not found)"
    fi
fi

# Shared agent instructions -> ~/.claude/CLAUDE.md, ~/.codex/AGENTS.md
mkdir -p "$HOME/.claude" "$HOME/.codex"
for pair in ".claude/CLAUDE.md" ".codex/AGENTS.md"; do
    target="$HOME/$pair"
    source="$DOTFILES_DIR/dotagents/AGENTS.md"
    if [ -L "$target" ]; then
        rm "$target"
    elif [ -f "$target" ]; then
        echo "Backing up $target to $target.bak"
        mv "$target" "$target.bak"
    fi
    ln -s "$source" "$target"
    echo "Linked dotagents/AGENTS.md -> ~/$pair"
done

# Claude Code settings
target="$HOME/.claude/settings.json"
source="$DOTFILES_DIR/dotclaude/settings.json"
if [ -L "$target" ]; then
    rm "$target"
elif [ -f "$target" ]; then
    echo "Backing up $target to $target.bak"
    mv "$target" "$target.bak"
fi
ln -s "$source" "$target"
echo "Linked dotclaude/settings.json -> ~/.claude/settings.json"

# Claude Code keybindings
target="$HOME/.claude/keybindings.json"
source="$DOTFILES_DIR/dotclaude/keybindings.json"
if [ -L "$target" ]; then
    rm "$target"
elif [ -f "$target" ]; then
    echo "Backing up $target to $target.bak"
    mv "$target" "$target.bak"
fi
ln -s "$source" "$target"
echo "Linked dotclaude/keybindings.json -> ~/.claude/keybindings.json"

# Claude Code status line script
target="$HOME/.claude/statusline.sh"
source="$DOTFILES_DIR/dotclaude/statusline.sh"
if [ -L "$target" ]; then
    rm "$target"
elif [ -f "$target" ]; then
    echo "Backing up $target to $target.bak"
    mv "$target" "$target.bak"
fi
ln -s "$source" "$target"
echo "Linked dotclaude/statusline.sh -> ~/.claude/statusline.sh"

# Cross-agent custom skills: canonical in dotagents/skills/, symlinked into
# both ~/.claude/skills/ (Claude scans here) and ~/.agents/skills/ (Codex
# scans here natively). Per-skill symlinks so bunx skills-installed entries
# coexist in the same directories.
for agent_skills in "$HOME/.claude/skills" "$HOME/.agents/skills"; do
    mkdir -p "$agent_skills"
    # Handle prior whole-directory symlink left over from earlier installs
    if [ -L "$agent_skills" ]; then
        rm "$agent_skills"
        mkdir "$agent_skills"
    fi
done
for skill_dir in "$DOTFILES_DIR"/dotagents/skills/*/; do
    skill_name="$(basename "$skill_dir")"
    for agent_skills in "$HOME/.claude/skills" "$HOME/.agents/skills"; do
        target="$agent_skills/$skill_name"
        if [ -L "$target" ]; then
            rm "$target"
        elif [ -d "$target" ]; then
            echo "Backing up $target to $target.bak"
            mv "$target" "$target.bak"
        fi
        ln -s "$skill_dir" "$target"
    done
    echo "Linked skill: $skill_name (Claude + agents)"
done

# Shared agent hooks (Claude Code and Codex share dotagents/hooks/)
hooks_source="$DOTFILES_DIR/dotagents/hooks"
for pair in ".claude/hooks" ".codex/hooks"; do
    target="$HOME/$pair"
    if [ -L "$target" ]; then
        rm "$target"
    elif [ -d "$target" ]; then
        echo "Backing up $target to $target.bak"
        mv "$target" "$target.bak"
    fi
    ln -s "$hooks_source" "$target"
    echo "Linked dotagents/hooks/ -> ~/$pair"
done

# Codex subagent definitions (per-agent model overrides)
agents_target="$HOME/.codex/agents"
if [ -L "$agents_target" ]; then
    rm "$agents_target"
elif [ -d "$agents_target" ]; then
    echo "Backing up $agents_target to $agents_target.bak"
    mv "$agents_target" "$agents_target.bak"
fi
ln -s "$DOTFILES_DIR/dotcodex/agents" "$agents_target"
echo "Linked dotcodex/agents/ -> ~/.codex/agents"

# Suggest installing enabled Claude Code plugins
plugins=$(jq -r '.enabledPlugins // {} | to_entries[] | select(.value == true) | .key' "$DOTFILES_DIR/dotclaude/settings.json" 2>/dev/null)
if [ -n "$plugins" ]; then
    echo ""
    echo "Claude Code plugins to install (run inside Claude Code):"
    echo "$plugins" | while read -r plugin; do
        echo "  /plugin install $plugin"
    done
fi

# Codex config (merge, not symlink; Codex overwrites symlinks)
# https://github.com/openai/codex/issues/11061
codex_src="$DOTFILES_DIR/dotcodex/config.toml"
codex_dst="$HOME/.codex/config.toml"
codex_tmp="$(mktemp)"
cp "$codex_src" "$codex_tmp"
if [ -f "$codex_dst" ]; then
    APP_KEYS="$(awk '/^\[/ { exit } /^(model|model_reasoning_effort|service_tier)[[:space:]]*=/' "$codex_dst")"
    if [ -n "$APP_KEYS" ]; then
        APP_KEYS="$APP_KEYS" awk '
            !done && /^\[/ { print ENVIRON["APP_KEYS"]; print ""; done = 1 }
            { print }
            END { if (!done) print ENVIRON["APP_KEYS"] }
        ' "$codex_src" > "$codex_tmp"
    fi
    projects="$(awk '
        BEGIN { p = 0 }
        /^\[projects\./ { p = 1; print; next }
        /^\[/ { p = 0 }
        { if (p) print }
    ' "$codex_dst")"
    if [ -n "$projects" ]; then
        printf '\n%s\n' "$projects" >> "$codex_tmp"
    fi
fi
if [ -f "$codex_dst" ] && diff -q "$codex_tmp" "$codex_dst" >/dev/null 2>&1; then
    echo "Skipped dotcodex/config.toml (unchanged)"
else
    if [ -f "$codex_dst" ] && [ ! -L "$codex_dst" ]; then
        cp "$codex_dst" "${codex_dst}.bak"
        echo "Backing up $codex_dst to ${codex_dst}.bak"
    fi
    cp "$codex_tmp" "$codex_dst"
    echo "Merged dotcodex/config.toml -> ~/.codex/config.toml"
fi
rm -f "$codex_tmp"

# Codex hooks (merge so app-managed hooks survive)
"$DOTFILES_DIR/scripts/sync-codex-hooks.sh"

# Codex allowlist rules (copy, not symlink)
codex_rules_src="$DOTFILES_DIR/dotcodex/rules/default.rules"
codex_rules_dst="$HOME/.codex/rules/default.rules"
if [ -f "$codex_rules_src" ]; then
    mkdir -p "$HOME/.codex/rules"
    if [ -f "$codex_rules_dst" ] && diff -q "$codex_rules_src" "$codex_rules_dst" >/dev/null 2>&1; then
        echo "Skipped dotcodex/rules/default.rules (unchanged)"
    else
        if [ -f "$codex_rules_dst" ] && [ ! -L "$codex_rules_dst" ]; then
            cp "$codex_rules_dst" "${codex_rules_dst}.bak"
            echo "Backing up $codex_rules_dst to ${codex_rules_dst}.bak"
        fi
        cp "$codex_rules_src" "$codex_rules_dst"
        echo "Copied dotcodex/rules/default.rules -> ~/.codex/rules/default.rules"
    fi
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

# ── Agent skills (skills.sh) ──────────────────────────────────
# Source of truth: dotagents/skills.txt
# One entry per line. Format:
#   <owner>/<repo>           install all skills from repo
#   <owner>/<repo>:<skill>   install one skill from repo
skills_list="$DOTFILES_DIR/dotagents/skills.txt"
if [ -f "$skills_list" ] && command -v bunx &>/dev/null; then
    echo ""
    echo "Installing skills.sh skills from skills.txt..."
    while IFS= read -r line; do
        [ -z "${line// /}" ] && continue
        case "$line" in
            \#*) continue ;;
        esac
        agent_flag=()
        if [[ "$line" == *" @"* ]]; then
            agent_flag=(-a "${line##* @}")
            line="${line%% @*}"
        fi
        if [[ "$line" == *:* ]]; then
            pkg="${line%%:*}"
            skill="${line##*:}"
            bunx skills add -g "$pkg" --skill "$skill" "${agent_flag[@]}" || echo "  Failed: $line"
        else
            bunx skills add -g "$line" "${agent_flag[@]}" || echo "  Failed: $line"
        fi
    done < "$skills_list"
fi

echo ""
echo "Done."

# Remind about apps that need manual installation
manual=$(grep '^# Manual install:' "$DOTFILES_DIR/Brewfile" | sed 's/^# Manual install: //')
if [ -n "$manual" ]; then
    echo ""
    echo "The following apps need manual installation:"
    echo "$manual" | while read -r app; do
        echo "  - $app"
    done
fi

if [ -f "$DOTFILES_DIR/scripts/setup-gog.sh" ]; then
    echo ""
    echo "Optional: Run ./scripts/setup-gog.sh to configure gog CLI (Gmail/Calendar access)"
fi

if [ ! -f "$HOME/.claude/personal.md" ]; then
    echo ""
    echo "Optional: Create ~/.claude/personal.md for semi-private context (identifiers,"
    echo "          conventions, etc.). Auto-imported by Claude via @~/.claude/personal.md"
    echo "          in dotagents/AGENTS.md."
fi
