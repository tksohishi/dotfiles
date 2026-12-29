---
name: update-apps
description: Update all Homebrew packages and casks, and check for Mac App Store and macOS updates
model: opus
---

## First: pull the repository

Before anything else, run `git pull --ff-only` in the repository root. The Brewfile, this skill and `prose/UPSTREAM.md` may have changed on another machine, and a stale Brewfile makes step 2 install from an old list. If the pull fails (diverged history, conflicting local changes), report the error and stop. If it changed this file, read it again and follow the new version.

## Run state

State lives at `.cache/update-apps/state.json` under the repository root. The `.cache/` directory is gitignored because this is persistent, machine-specific state, not repository content. Read it before launching the subagents; create the parent directory when needed, then write the state back after the report. Missing or unparseable file means first run — treat both fields as empty, don't error.

```json
{
  "claude_version": "2.1.207",
  "open_items": [
    {
      "id": "font-sf-pro-reinstall",
      "first_seen": "2026-07-13",
      "text": "font-sf-pro cask record purged — run `brew reinstall --cask font-sf-pro` yourself (needs password)",
      "check": "brew list --cask font-sf-pro >/dev/null 2>&1; test $? -ne 0"
    }
  ]
}
```

`claude_version` is the version whose changelog was last reported. `open_items` are the 🔴 action-required items still outstanding — see "Action required" below.

## Report archive

After printing the report, write the exact same markdown to `.cache/update-apps/reports/<YYYY-MM-DD>.md` (same gitignored `.cache/` root; create the directory when needed; `date +%F` for the name, overwrite if a second run happens the same day). The chat transcript is the only other copy and it gets summarized or cleared, so the archive is what lets a later session answer "was X reported?" by grepping past reports.

## Execution: one subagent per operation

Run every update operation inside a subagent so the verbose command output stays out of the main context. The main session only reads/writes state, runs the `open_items` checks, picks the "new & noteworthy" entries, and assembles the report from the summaries the subagents return.

Launch the five subagents below as unnamed one-shot Agent calls with `model: "sonnet"` **in a single message** so they run concurrently. Every step is scripted, so Sonnet runs them and the main session keeps the judgment (picking what to report, the 🔴 items). They touch disjoint tools. Subagents can't see this skill, so copy each block's instructions (including the rationale text) into its prompt verbatim, and tell each to return only a bounded summary: the lists the report needs plus any errors verbatim, never full command output.

### Homebrew subagent

All brew operations stay in this ONE subagent, run sequentially — brew holds a global lock, so never split brew steps across parallel agents. Include the repository root path in its prompt (it needs the Brewfile). Steps, in order:

1. `brew update` — refresh package index. Capture the `==> New Formulae` / `==> New Casks` names.
1b. Trust every tap in the Brewfile: `for tap in $(sed -n 's/^tap "\([^"]*\)".*/\1/p' Brewfile); do brew tap "$tap" && brew trust --tap "$tap"; done`. Homebrew refuses formulae from an untrusted tap, so the first run after a tap is added to the Brewfile would fail step 2. A tap in the tracked Brewfile was trusted when it was added; `install.sh` runs the same loop. Then confirm the trust stuck: `for tap in $(sed -n 's/^tap "\([^"]*\)".*/\1/p' Brewfile); do brew trust --json=v1 | jq -e --arg t "$tap" '.taps | index($t)' >/dev/null || echo "untrusted $tap"; done`. Any `untrusted` line: stop before step 2 and return it as an error. A run once left `~/.homebrew/trust.json` empty after this loop, and every tap formula then failed step 2 while the summary said no errors, so also return every `Failed to install` line from step 2 verbatim.
2. `HOMEBREW_BUNDLE_MAS_SKIP="$(rg -o 'id: [0-9]+' Brewfile | rg -o '[0-9]+' | tr '\n' ' ')" brew bundle install --no-upgrade` — install any missing Brewfile entries without upgrading already-present ones (upgrades are handled by steps 3-4 for formulae/casks, auto-update for GUI casks, and `mas upgrade` manually for App Store apps). The env var skips every `mas` entry: mas detects installed apps via Spotlight and sporadically misses some (2026-08-26: Day One, Amphetamine, CotEditor), which makes bundle run `mas install` on already-installed apps, and that path calls sudo and fails headlessly. App Store installs need a password anyway, so this step can never usefully install them; `install.sh` (interactive) still handles them on a fresh machine. `brew bundle` has no blanket mas-skip flag, hence the ID list.
3. `brew upgrade --formula` — upgrade all formulae
4. `brew upgrade --cask gcloud-cli $(brew info --json=v2 --installed | jq -r '.casks[] | select((.auto_updates | not) and (.version != "latest") and (any(.artifacts[]; type == "object" and has("uninstall")) | not)) | .token')` — upgrades only casks with no self-update mechanism (CLI casks like codex, 1password-cli, notion-cli; versioned fonts; libreoffice). Never add `--greedy` or run a bare `brew upgrade --cask`.
   - `gcloud-cli` is listed by name because Homebrew marks it `auto_updates` (its self-update is `gcloud components update`), yet it is a CLI with no Gatekeeper concern, so leaving it to the filter just left it stale.
   - Self-updating GUI casks (Cursor, VS Code, ChatGPT, ...) are excluded: a brew re-download re-quarantines the bundle, triggering a one-time Gatekeeper "downloaded from the internet" dialog on next launch, whereas in-app self-update is silent. The cost is that a self-updating app you never launch stays stale until you open it.
   - `version :latest` casks (font-sf-pro, font-sf-mono-nerd-font-ligaturized) are excluded: brew "upgrades" them by re-downloading and uninstalling the previous artifact, and for pkg-based ones (font-sf-pro) that uninstall runs sudo, which fails headlessly and purges the cask record while leaving files on disk. Reinstall those manually with `brew reinstall --cask <name>` when needed.
   - Casks with an `uninstall` stanza (pkg installers, launchd services: google-japanese-ime) are excluded: the upgrade uninstalls first, the non-sudo `launchctl remove` succeeds, then the sudo `pkgutil`/`rm` fails headlessly, leaving the app on disk with its services unloaded (2026-10-20: Japanese conversion stopped until the Converter/Renderer agents were re-bootstrapped). Never run these from the agent.
   - Instead list them with `brew info --json=v2 --installed | jq -r '.casks[] | select((.auto_updates | not) and (.version != "latest") and any(.artifacts[]; type == "object" and has("uninstall"))) | .token'`, pass that list to `brew outdated --cask --verbose <names>` (skip it when the list is empty: with no names it reports every cask; exit 1 just means something is outdated), and hand the user the command.
5. Update agent-browser's Chrome, only when Stable is newer than the newest one installed. `agent-browser install` always fetches Stable, so when the installed build is ahead of it, a bare install downloads about 385MB that step 6 then trashes. A `skip` line is routine: don't report it.

   ```bash
   stable=$(http -b --timeout 15 https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions.json | jq -r '.channels.Stable.version')
   newest=$(ls ~/.agent-browser/browsers | sed -n 's/^chrome-//p' | tr -d / | sort -V | tail -1)
   if [ -n "$stable" ] && [ "$(printf '%s\n' "$stable" "$newest" | sort -V | tail -1)" = "$newest" ]; then echo "skip: $newest >= Stable $stable"; else agent-browser install; fi
   ```
6. Prune stale browser caches. Each tool accumulates versions on upgrade rather than replacing them, and none have built-in cleanup. For each cache root, list its versioned subdirectories, then delete all but the newest of each group. Group by the directory name prefix; rank by the version segment (numeric/semver where present, mtime otherwise). Delete with `trash <dirs...>` (macOS built-in, reversible), not `rm -rf` — the auto-mode classifier blocks recursive force-deletes of home paths, and `trash` keeps the prune recoverable from the Trash.
   - `~/.agent-browser/browsers/chrome-<semver>/` — keep highest semver
   - `~/Library/Caches/ms-playwright/` — if it exists at all, trash the whole directory and report which tool recreated it if you can tell. Playwright's bundled browsers lag Chrome's security fixes and run with the sandbox off by default, and nothing on this machine is meant to use them (`agent-browser` and `patchright-fetch` cover browser work).
7. `brew cleanup` — remove old versions and free disk space
8. `brew bundle cleanup </dev/null` — dry run only, never `--force`: lists formulae, casks and taps installed but no longer in the Brewfile. A dropped package left installed can clash with its replacement. Removing them is `install.sh`'s job, where the user answers its prompt.

Also include this rule in its prompt: never strip `com.apple.quarantine` from bundled binaries.

Homebrew bottles are never quarantined, and a notarized app's embedded helper never prompts once the app is approved, so clearing their flag only removes a security control. If a Gatekeeper popup appears for a CLI binary, fix that one binary.

Have it return:

- Upgraded formulae with old → new versions, split into Brewfile entries vs transitive deps. It must cross-check each upgraded name with `rg -nw '<name1>|<name2>|...' Brewfile` and classify by whether it appears — the upgrade output looks identical for both. Past slip: deno was reported as a Brewfile upgrade when it's actually a transitive dep of summarize and yt-dlp.
- Brewfile entries newly installed by step 2
- Cask upgrades with old → new versions
- Outdated casks with an `uninstall` stanza (from the `brew outdated` list in step 4), with current → new versions; these were not upgraded
- For each Brewfile package with a major version bump: a summary of breaking changes, new features, and deprecations from its GitHub release notes (e.g. `https://github.com/<org>/<repo>/releases/tag/v<version>`)
- The homepage URL from `brew info <name>` (the first URL line, above the `From:` Homebrew-formula line) for each upgraded Brewfile package
- The new formulae/casks names from step 1
- The packages and taps step 8 would uninstall (not its `Would remove:` cache and log lines)
- Bytes reclaimed: cache prune per location, and the `brew cleanup` total
- Any errors or warnings verbatim, EXCEPT these known-benign ones, which must be omitted entirely (not merely marked benign):
  - "Not upgrading <cask>, the latest version is already installed" lines from step 4
  - the gogcli shadow warning ("gog (shadowed by /Users/takeshi/.local/bin/gog)") — `~/.local/bin/gog` is the user's intentional dotfiles wrapper that execs the Homebrew binary, verified 2026-08-14; brew prints this on every gogcli upgrade

### mise subagent

Run `mise upgrade`, then `mise prune -y` (removes installed versions no tracked config or stub still references; versions pinned by another project's `mise.toml` are kept, which is correct). Return each upgraded tool with old → new version (or "nothing upgraded"), each pruned tool@version (or "nothing pruned"), plus any errors verbatim. The main session reports pruned versions in `### 🧹 Cleanup`.

bun is the exception to "patch and minor are routine": a production VM runs it, so its version is a deploy decision. Whenever bun moved, or a newer bun was held back by `minimum_release_age`, the subagent reads that release's notes (`https://bun.com/blog/bun-v<version>`, else the GitHub release) and returns breaking changes, behaviour changes in the runtime, `Bun.serve`, `fetch`, SQLite or the bundler, and notable fixes, in under 150 words. The main session reports it as a 🟡 item, whatever the bump size. When the notes call a held-back release a security release, the subagent installs it now with `mise upgrade bun --minimum-release-age 0`: the age gate guards against a hijacked release, and bun's own blog naming the fix outweighs that risk.

### Claude Code subagent

Pass the stored `claude_version` from the run state into its prompt. It runs `claude update`, determines the installed version, then always fetches the changelog from `https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md` — Claude Code auto-updates between sessions, so checking only when `claude update` upgrades misses the case where the version moved silently.

It summarizes **only entries strictly newer than the passed `claude_version`**. This bound is the whole point: without it every run re-summarizes the same backlog of recent versions, which is noise the user has already read.

- Installed version equals the passed one — nothing moved. Return that in one line with no entries.
- No passed version (first run) — summarize the installed version's entry only. Never walk back through history to fill a backlog.

Cover new features, breaking changes, settings/hooks schema changes, and notable bug fixes. Skip trivial entries (typo fixes, internal refactors). Return the installed version plus the summarized entries; the main session then sets `claude_version` in the state to the installed version.

### Mac App Store and macOS subagent

Run `mas outdated`. Return pending updates (app id, name, current → new version), or "none". If any exist, the main session reports them in the `### 🍎 Mac App Store` section with a note to run `mas upgrade` (it requires a password). Informational only — never add them to `open_items`; if the user leaves one pending, the next run's `mas outdated` will surface it again on its own.

Then run `sw_vers -productVersion` and `softwareupdate --list` (no sudo, a few seconds). Return the installed macOS version and each pending item (label, title, version, size, whether it needs a restart), or "none". Never run `softwareupdate --install`: it needs an admin password and may restart the Mac. The main session reports them in `### 🖥️ macOS`, telling the user to install from System Settings → General → Software Update. Informational like Mac App Store: never persisted to `open_items`.

### prose upstream subagent

The `prose` skill is a hand-distilled merge of upstream skills, so their improvements don't arrive by install. Include the repository root path in its prompt. It reads the table in `dotagents/skills/prose/UPSTREAM.md` (repo, distilled paths, synced commit) and, for each row, compares the synced commit with `git ls-remote <repo> HEAD`. For each repo that moved, it clones into `tmp/prose-upstream/<repo-name>` with `--filter=blob:none` (or fetches if already there) and reads `git diff <synced>..origin/HEAD -- <paths>`. Return per repo either "unchanged" or, in under 200 words, the changes that would matter to a distilled copy: new or removed patterns, changed rules, new exceptions that prevent over-editing, plus the new HEAD commit. Skip wording-only edits, version bumps, tests, and scripts.

The main session reports moved repos in `### ✍️ prose upstream` as 🟡 items, ending with a note to say "prose に取り込んで" to integrate. Never add them to `open_items`; an unsynced repo resurfaces on its own next run. Integrating means editing `dotagents/skills/prose/` by hand and setting the row's synced commit and date to the reviewed HEAD; when the user reviews the changes and declines them, still advance the row so they aren't reported again.

## What to report

Brewfile packages only. Transitive deps are omitted unless they had a **major version bump**, in which case surface them as informational. Also report Brewfile entries that were newly installed because they were missing locally. For each upgraded package, briefly note any notable changes (deprecations, breaking changes, new features) from the Homebrew subagent's summary. Warn that upgraded GUI apps may need a relaunch if they were running.

Check the Homebrew subagent's new formulae/casks list for interesting additions. Highlight any relevant to the user's setup (developer tools, terminal utilities, productivity apps) with a one-line description. Don't overwhelm; surface only genuinely interesting additions.

Link each tool name so the user can research it: render the name as a markdown link, e.g. `[pitchfork](https://github.com/jdx/pitchfork)`. Use the homepage URL the Homebrew subagent returned; for new & noteworthy picks it didn't cover, run `brew info <name>` in the main session (the first URL line, above the `From:` Homebrew-formula line). Prefer the project's GitHub repo when the homepage is a GitHub URL or you can readily identify the repo; otherwise link the homepage `brew info` reports. Don't guess a GitHub URL you haven't confirmed — fall back to the homepage.

## Report format

Structure the report as sections with the emojis below. Section headers are organizational only (no severity meaning). Inside sections, prefix individual items with a severity emoji ONLY when they need attention; routine items stay unprefixed.

### Section headers (use exactly these)

- `### 🔴 Action required` — every open action item, carried-over and new (see below). Goes first. Omit when there are none
- `### 📦 Brewfile formulae` — formula upgrades
- `### 🧺 Casks` — cask upgrades from `brew upgrade --cask`, plus each outdated `uninstall`-stanza cask as a 🟡 item with `brew upgrade --cask <name>` to run in a real terminal window (sudo needs a TTY, so `!` fails). Informational like Mac App Store: never persisted to `open_items`
- `### ⚙️ mise tools` — mise-managed tool upgrades
- `### 🤖 Claude Code` — include current version in the header, e.g. `### 🤖 Claude Code (2.1.148)`
- `### 🍎 Mac App Store` — pending mas updates (informational; never persisted to `open_items`)
- `### 🖥️ macOS` — pending `softwareupdate` items: macOS itself (current → new, flag a restart) and Command Line Tools (informational; never persisted to `open_items`)
- `### ✍️ prose upstream` — upstream changes to humanizer/yomiyasu not yet distilled into `prose`
- `### 🧹 Cleanup` — cache pruning and `brew cleanup` results, plus each package step 8 found as a 🟡 item with `./install.sh --skip-macos` (or `brew uninstall <name>`) to remove it
- `### ✨ New & noteworthy` — interesting new formulae/casks

Omit empty sections (e.g. if nothing was upgraded in mise, drop the section).

### Per-item severity

- 🔴 **Action required** — the user must do something (run a manual command requiring sudo/password, resolve a config conflict, etc.). Examples: `mas upgrade` needs the password, a breaking-change setting needs migration, a hook misconfiguration surfaced during update. These do NOT go inline in the topical sections; they all collect in the `### 🔴 Action required` section, and they persist across runs — see below.
- 🟡 **Worth attention** — inline in its topical section, informational but the user may want to know. Examples: major version bumps in Brewfile packages, Claude Code schema/hook changes that could affect existing config, new interesting tools worth trying, deprecations. Reported once, in the run that surfaces them; not carried over.
- (no emoji) — routine, inline in its topical section. Patch/minor bumps with no breaking changes, "up to date" results, cache stats, bug fixes the user doesn't need to act on.

Do NOT use green/✅ for routine items — absence of emoji means routine. Reserve emojis for signal.

### Action required: persistence

An action item is not done when it is reported; it is done when the user actually does it. So 🔴 items survive across runs instead of scrolling away.

Each 🔴 item gets an entry in `open_items`: a stable `id` (kebab-case, reused run to run so the same item doesn't duplicate), the `first_seen` date (`date +%F`), the one-line `text` to report, and — whenever the state is machine-detectable — a `check` shell command that **exits 0 while the item is still unresolved**.

Each run, in order:

1. Run every stored item's `check`. Non-zero exit means the user fixed it: drop it from `open_items` and note it once, in the `🧹 Cleanup` section, as resolved (routine, no emoji). An item with no `check` can't be auto-resolved, so it stays until the user says it is done.
2. Run `test -L ~/.claude/settings.json`. A non-zero exit means something (usually `moshi-hook install` or `doctor`, which rewrite it as a plain file) replaced the symlink to `dotclaude/settings.json`: add a `claude-settings-symlink` item telling the user to merge the new hook entries into `dotclaude/settings.json` and relink with `ln -sfn`, check `test ! -L ~/.claude/settings.json`. When the symlink is intact, say nothing about it.
2b. Advance stale Codex model pins. Codex tiers (astra, sol, terra) have no versionless alias, so every `model = "gpt-..."` in `dotcodex/` and its live copies under `~/.codex/` goes stale silently when a newer model of that tier ships. Run `scripts/codex-model-drift.sh` after the Homebrew subagent finishes (a codex upgrade refreshes the catalog). Each line it prints is `<file>: <old> -> <new>`: replace `<old>` with `<new>` in that file, rerun until it exits 0, then commit the tracked files under `dotcodex/`. Report each change as a 🟡 line in `### 🧹 Cleanup`; this is a fix applied, not an action item. Exit 2 (catalog missing) goes to the user. Exit 3 means a pin is newer than anything in the catalog, which is stale Codex credentials, not a newer model: change nothing and add a 🔴 item telling the user to run `! codex logout && codex login`, check `scripts/codex-model-drift.sh >/dev/null 2>&1; test $? -eq 3`. When it prints nothing, say nothing about it.
2c. Check that agent-browser profiles keep their cookies. `bin/agent-browser` disables Chrome's `KeychainKeyProviderUserDataDirProtection`, which re-encrypts a project profile's cookies under a v11 key and drops the logins it cannot read. Run `scripts/agent-browser-cookie-probe.sh` after the Homebrew subagent finishes (its `agent-browser install` may bring a new Chrome). Exit 0 (`v10`) says nothing. Exit 1 means Chrome no longer honours the flag: add a `agent-browser-cookie-key` item saying profiles will lose their logins on the next key change and that logins now need exporting and re-importing after each Chrome update, check `scripts/agent-browser-cookie-probe.sh >/dev/null; test $? -eq 1`. Exit 2 (no cookie stored) goes to the user as an error.
2d. Check that every cask's app is still installed and trusted. Step 4 leaves self-updating casks to update themselves, so an app that is never launched stays on an old build, and when its vendor's signing certificate is revoked XProtect moves it to the Trash while brew still lists the cask (2026-12: ChatGPT, after OpenAI's certificate was revoked). Run `scripts/cask-app-health.sh` after the Homebrew subagent finishes. Each line is `<token>: missing <app>` or `<token>: rejected <app>` (Gatekeeper refuses it): add a `cask-app-<token>` item telling the user to run `brew reinstall --cask <token>`, check `scripts/cask-app-health.sh | rg -q '^<token>:'`. Exit 0 says nothing.
3. Report the surviving items plus any new ones in `### 🔴 Action required`, each with the concrete command or edit that clears it. Annotate carried-over ones with `(open since <first_seen>)` so a stale item is visibly stale.
4. Write the merged list back to `open_items`.

Write a `check` wherever one exists — an unresolvable item nags forever, which is the failure mode this is meant to prevent. Examples: a settings migration is an `rg -q` for the stale key in the config file; a stale binary is a `--version` piped to `rg -q`.

Before adding a 🔴 item, confirm the problem is real on this machine — the state it describes exists, and the consequence actually follows from it. A recurring item that turns out to be a false positive is worse than no item: it trains the user to ignore the section. Verify first, then track.

If the user says an item is handled, acknowledged, or to stop reporting it (by `id` or plainly, e.g. "the CotEditor one is done"), drop it from `open_items` — even without a passing `check`, and even when its `check` still says open. Their say-so wins; don't argue with it.

### Example

```
### 🔴 Action required
- font-sf-pro cask record purged — run `brew reinstall --cask font-sf-pro` yourself (needs password)
- /simplify renamed to /code-review — update any scripts referencing /simplify (open since 2026-06-28)

### 📦 Brewfile formulae
- awscli 2.34.51 → 2.34.52 (patch)
- 🟡 deno 2.7.14 → 3.0.0 (major) — breaking changes to Deno.serve API
- summarize 0.15.2 → 0.16.1 (minor)

### 🤖 Claude Code (2.1.148)
- Bug fix: Bash tool exit code 127 regression resolved

### 🧹 Cleanup
- Resolved: font-sf-pro is reinstalled, no longer pending
- Pruned chrome-148.0.7778.178 → 341 MB reclaimed
- brew cleanup → 21.6 MB freed
```

The 🔴 bullets carry no emoji of their own — the section header already says action required. The `/simplify` item is a carry-over: it was first reported weeks ago, has no machine check, and stays until the user says it is handled.
