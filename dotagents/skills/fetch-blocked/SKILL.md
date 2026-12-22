---
name: fetch-blocked
description: Access content on bot-blocked sites (Reddit, X/Twitter, Cloudflare-walled pages) anonymously, without login, via URL rewrites, public endpoints, agent-browser, or headed patchright; per-host verified paths in references/sites*.md. Use when WebFetch is denied by the blocked-domains hook, returns 403/429 or a challenge page, times out, or comes back empty (httpie 0-byte body, empty title) on a URL that should have content; before driving agent-browser for any fetch failure; or when the user asks to read a Reddit thread, a tweet/post URL, or any bot-walled page.
---

# Fetch Blocked Sites

Strategy map for sites that block plain HTTP fetchers. Per-host verified paths live in `references/sites.md` (public: general platforms) and `references/sites.local.md` (gitignored: every other host); the ladder and rules are here.

**Privacy: this repo is public.** New hosts go only to the `.local` files (`references/sites.local.md`, `dotagents/hooks/webfetch-blocked-domains.local.txt`); the hosts someone fetches reveal what they are shopping for, applying to, or trading. Promote a host to the public `sites.md` / `webfetch-blocked-domains.txt` only when it is a general platform any user would hit (Reddit, Amazon, Medium class), and only after the user approves.

**Step 0: look the host up first.** `rg -i '<host>' references/sites*.md` (from this skill's directory). If there is a row or section, use that path and skip the ladder. Only unlisted hosts walk the ladder below.

Escalate in order: URL rewrite → public endpoint → httpie (browser UA) → agent-browser (headless, then --headed) → `patchright-fetch` headed (real Chrome). Each rung is tried on every host, even when the previous host in the same session needed patchright: blocks are per-host and per-method, and a skipped rung leaves an `untested` cell that the next session has to pay for. Before moving past any rung that returned an empty title or a body under 1KB, re-run that same rung on a URL known to be live — an empty page is a dead URL until proven otherwise (patchright-fetch prints a WARN for this case). Don't start with a browser when a rewrite works, and don't reach for patchright before agent-browser --headed has failed. Mirrors and search engines are not a rung. A host is "unreachable" only after the last rung failed on a known-good URL; report the rungs tried per host so the caller can verify the ladder was walked. **Recording the outcome in `references/sites.local.md` is the last rung of the ladder, not maintenance**: the moment a rung passes (or patchright fails on a known-good URL), add the host's row with the per-method results and today's date, and add it to `dotagents/hooks/webfetch-blocked-domains.local.txt` when WebFetch was among the failures, as a bare domain line (the hook prints the host's site map row on a block, so the row is the only copy of the guidance; start the row with `| <domain> ` so the hook finds it). "Same procedure next time" in a report means the row was skipped.

**Docs hosts: try the agent-facing files before any browser.** On a docs site (GitBook, Mintlify, Docusaurus, `docs.*`), fetch `/llms-full.txt`, `/llms.txt` and `<page>.md` with httpie first; many sites exempt them from the wall the HTML sits behind. Whichever rung gets through, read `llms-full.txt` (or `llms.txt`, the page index) first and take the URL list from it rather than guessing paths.

**Batch the browser rungs.** Every browser launch steals the user's focus, so collect all URLs you need from a host before the browser rungs, and fetch them in one launch: one agent-browser session navigated with `open` (no `close` between pages), or one `patchright-fetch <url1> <url2> ...` call (any mix of hosts). Never loop over URLs with one launch each. **When the last page you need is in, run `patchright-fetch --close`** (and `agent-browser close` for its session).

**Every `http`/`https` (httpie) call below needs `--ignore-stdin`** (flags after the URL). Without it httpie blocks reading stdin in the Bash tool (no TTY/EOF): the command hangs, gets auto-backgrounded, then fails with exit 144 and a 0-byte body. Add `--follow` for endpoints that 302 to an empty body (e.g. Naver).

General heuristic when WebFetch fails on a host not in `references/sites*.md`:

- Media/content sites (news, forums, docs, shops): `http GET <url> --ignore-stdin` via httpie; if that 403s/500s, retry with a browser User-Agent header. Much of the "blocking" is specific to WebFetch's fetcher, and plain httpie from this residential IP gets through.
- Social or account-required sites (login walls, JS shells): `agent-browser --headed` with login, and only if the content is really needed; don't burn time escalating for low-value pages.

**Before classifying a site as bot-walled, diagnose:**

1. Confirm the block on a known-good URL (homepage or a page you know exists) with the SAME method. A 404/410 on a deep URL is a dead page (delisted product, changed slug — re-find it via the site's own search), never a block signal. Real block signals: 403/406/429, a challenge page ("Just a moment", Press & Hold), an "Access Denied" title, or an empty JS shell on a page that should have content.
2. A block is per-method, not per-site: agent-browser getting 406/denied says nothing about httpie+UA (runningwarehouse: headless 406, httpie+UA fine). Walk the ladder in order and re-test each rung against the known-good URL; don't skip to patchright because a lower rung failed on a URL that was simply dead.
3. Only after the ladder is exhausted on a known-good URL is the site "no verified path" — then record it in `references/sites.local.md` with per-method results.

## Last resort: headed patchright real-Chrome

When WebFetch, httpie, and both agent-browser modes fail (StockX login-verify walls, PerimeterX Press & Hold, Zillow mid-session captcha), a headed patchright launch of real Chrome Canary often still gets through — the Chrome-for-Testing/CDP fingerprint is what's being denied, not the IP. Verified: StockX (2026-08-30), Zillow while PX-blocked (2026-07), asics/adidas/glassdoor/apartments.com/hotpads (2026-08-31), StreetEasy (2026-08-31, after a one-time manual Press & Hold via `--show`). PerimeterX Press & Hold on a fresh profile needs that one manual solve; the clearance then lives in the profile and offscreen runs pass until PX trust expires (days) or the IP/Chrome version changes.

- Ready-made runner on PATH: `patchright-fetch <url>... [--wait <seconds>] [--show]` (dotfiles bin; bun auto-installs pinned patchright on first run, needs Chrome Canary). All hosts and sessions share one background Chrome: the first call starts it, later calls queue on it, so URLs discovered one at a time cost no extra launches. `patchright-fetch --close` shuts it down after the calls already queued (it stays open if another call is waiting); 2 idle minutes close it as a fallback. One persistent profile, `~/.cache/patchright-fetch/shared-profile`, so a wall solved once is trusted in every project; each page's body text is saved to `~/.cache/patchright-fetch/<host>/<path>.txt` (printed as `LEN: ... → <file>`). `--wait` is a per-page cap (default 20s), each page returns as soon as its body settles with no challenge on screen. Prefer it over writing a new script.
- The window opens offscreen by default (`--window-position=-2400,-2400` — passes the walls fine, no screen takeover; the brief app-activation focus switch at launch is unavoidable). `--show` puts it onscreen for a manual captcha/Press & Hold solve.
- Hand-rolling instead: `chromium.launchPersistentContext(profileDir, { channel: 'chrome-canary', headless: false })`.
- **Always use a persistent profile** (patchright-fetch does this automatically) — PerimeterX-class walls trust the profile across runs; a fresh context re-triggers the wall (see patchright-bot-walls memory).
- Headed only — headless patchright fails the same as headless agent-browser, even reusing a profile that headed runs already got trusted (adidas, 2026-08-31; the failed headless attempt didn't poison the profile). A `--show` window is onscreen, so it closes as soon as its call returns; the offscreen window stays up for reuse until `--close` or idle.
- No rapid retries. If a captcha/Press & Hold renders, stop and hand the solve to the user in that window; never automate the interaction.
- **One-time manual solve walls (PerimeterX Press & Hold, DataDome slider).** Recognize them early: a PX "Robot or human?"/"Press & Hold" page, or a DataDome stub (`var dd={...}`, `geo.captcha-delivery.com`, `Server: DataDome`). On a fresh profile the offscreen run cannot pass these and it is not a failed ladder: tell the user which host wants a challenge solved, wait for them to say they are ready, run `patchright-fetch <url> --show --wait 60`, and let them solve it in that window. The clearance lives in the shared profile, so later offscreen runs pass without the user until the site's trust expires or the IP/Chrome version changes. Verified PX: StreetEasy 2026-08-31. Verified DataDome: yelp.com 2026-09-08 (the user solved a slider once; that run's report of "no captcha rendered" was wrong). Do not record such a host as "no verified path" until `--show` with a manual solve has been tried (vitaminshoppe.com and gnc.com are in that state).
- Scope: reading public pages in this user-sanctioned setup (patchright is an established tool here — lib/browser.ts in life, patchright-bot-walls memory). It is NOT a license to bypass logins, rate limits, or CAPTCHAs — the CAPTCHA hard-stop from the agent-browser skill applies unchanged, and agent-browser itself stays on Chrome-for-Testing, never the user's real Chrome.

## Cloudflare-challenged pages ("Just a moment...", 403 with cf headers)

`agent-browser --headed` — the challenge auto-clears in 2-3s headed, never headless. If it doesn't clear, `patchright-fetch` headed (roadtrailrun.com 2026-09-02, ~12s; agent-browser --headed untested there).

## Maintenance

The WebFetch deny list with per-domain hints lives in `dotagents/hooks/webfetch-blocked-domains.txt` (public) and `webfetch-blocked-domains.local.txt` (gitignored). When a strategy changes or a new always-blocked domain is found, update the matching deny list and site map (a table row for a one-liner, a section when the path needs commands or gotchas).
