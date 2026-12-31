# dotfiles

macOS machine setup: shell configs, editor settings, git config, tool preferences, and all applications managed via Homebrew and the Mac App Store.

## Setup

```shell
git clone git@github.com:tksohishi/dotfiles.git ~/.dotfiles
~/.dotfiles/install.sh
```

It shows what it will do and asks before changing anything. Then it will:

1. Install Homebrew (if not already installed)
2. Install all CLI tools, GUI apps, and App Store apps from the `Brewfile`
3. Symlink dotfiles to `$HOME`
4. Install AI agent tool configs (Claude Code, Codex)
5. Remind about apps needing manual installation

Use `--skip-brew` to skip Homebrew installation and only symlink files, `--skip-macos` to leave macOS defaults alone, and `--skip-agents` to leave out the agent configs, hooks, skills and `bin/`.

### A machine with its own app list

Write the packages for that machine in `~/.Brewfile`. When that file exists, `install.sh` and `brew bundle` use it instead of the repo's `Brewfile`. Leave out `mas` lines if the machine has no Apple Account, and `mise` if it should not get the tools in `.config/mise/config.toml`.

```shell
git clone https://github.com/tksohishi/dotfiles.git ~/.dotfiles
vim ~/.Brewfile
~/.dotfiles/install.sh --skip-agents
```

## What's managed

**Shell & editor:** `.zshrc`, `.alias`, `.vimrc`, `.tmux.conf`

**Git:** `.gitconfig`, `.gitignore_global` (machine-specific settings via `~/.gitconfig.local`)

**Tool configs:** `starship.toml`, `ghostty/config`, `mise/config.toml`

**Editor settings:** `editors/settings.common.json` merged into `User/settings.json` of every installed VS Code-family editor (VS Code, Cursor, Windsurf, Antigravity) by `scripts/sync-editor-settings.sh`. Keeps `.env*` out of the editors' plaintext local history.

**AI agent configs:**
- `dotagents/AGENTS.md` symlinked to `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`
- `dotclaude/settings.json` symlinked to `~/.claude/settings.json`
- `dotclaude/statusline.sh` symlinked to `~/.claude/statusline.sh`
- `dotclaude/skills/<name>/` symlinked individually to `~/.claude/skills/<name>/`
- `dotcodex/config.toml` merged into `~/.codex/config.toml`
- `dotcodex/skills/.dotfiles/` symlinked to `~/.codex/skills/.dotfiles/`

**Project skills:** `.claude/skills/<name>/SKILL.md` contains project-level Claude skills.

**Scripts:** `scripts/setup-gog.sh` sets up the gog CLI for Gmail/Calendar access via Google Cloud.

## Adding or removing packages

Use the `/install-app` and `/uninstall-app` Claude Code skills, or edit the `Brewfile` directly and run:

```shell
brew bundle
```

To check for installed packages not listed in the Brewfile:

```shell
brew bundle cleanup
```

## Local overrides

Machine-specific settings go in `.local` suffix files (not tracked in git):

- `~/.zshrc.local`
- `~/.alias.local`
- `~/.gitconfig.local`
