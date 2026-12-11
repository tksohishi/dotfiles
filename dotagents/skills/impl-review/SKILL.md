---
name: impl-review
description: Shell out to OpenAI Codex (the newest Astra model at medium, high for high-stakes code, with Sol subagents, via `codex exec`) for an adversarial second-opinion review of the implementation details the current session produced. It hunts correctness bugs and edge cases, audits test coverage, and checks newly used APIs against official docs. Purpose, design and architecture belong to /arch-review, not here. Use when the user asks for an impl or code review by Codex or another LLM ("/impl-review", "コーデックスでチェック"), or by Antigravity ("/impl-review agy", "Neon で"), or before committing code where errors are costly (security-sensitive code, API contracts, anything irreversible). Solidity changes, or a contract named for review before deploy ("/solidity-review", "コントラクトをレビュー", "Solidity の監査"), also get a pashov-style security pass. Drafts, analyses and other non-code work belong to /cross-review.
---

# Impl Review

Shell out to **OpenAI Codex** so an independent model from another vendor audits the details of the current session's recent work. The reviewer reads the repo fresh — no memory of what the current session verified, no anchoring on its framing. That is the point: adversarial second-pair-of-eyes, not a peer reviewer who already trusts the author.

This review takes the design as settled. Whether the work solves the right problem, the architecture, and the alternatives are `/arch-review`'s job, which the user runs on the plan while the direction is still open.

## When to use

Invoke when the user explicitly asks (`/impl-review`, "codex review", "別の LLM で review") OR proactively before:

- Committing changes where a wrong fact / number / API call would cost the user real money, time, or trust
- Publishing public-facing copy with factual, financial, regulatory, or affiliate claims
- Shipping security-sensitive code (auth, crypto, secret handling, IPC, untrusted-input parsing)
- Merging large refactors where reviewer fatigue could miss a subtle regression
- Closing a long task where Claude has been making judgment calls without external verification

Skip for trivial edits (layout tweaks, comment changes, throwaway scripts, single-line typo fixes). Each review costs ~1-5 minutes and several thousand tokens.

## Prompt construction (do this every run)

The whole point of this generalized skill: **the prompt is composed fresh per invocation**, not loaded as a static template. Walk these steps before invoking codex.

### Step 1 — Discover project context

Read whichever of these exist at the project root, in order, before drafting the prompt:

- `AGENTS.md` / `CLAUDE.md` (often symlinked together so both tools share context)
- `README.md` / `README`
- `DESIGN.md`, `ARCHITECTURE.md`, `CONTRIBUTING.md` if present
- `REVIEW.md` at the root and in every folder on the path to a changed file: the project's review checks, which `/code-review` follows too. List each in the reviewer's read-first paths and make its checks a lens (Step 3)
- Your global personal instructions are already loaded into your context — no need to re-read

The reviewer will not see this conversation. It must rediscover the project from files. List the **exact paths** the reviewer should read in the prompt (Step 4) so it does not have to guess.

The user's side of the discussion travels as a file: `transcript-excerpt --user-only --turns <n> --out <root>/tmp/impl-review/<stamp>-user.md` (`<n>` reaches back to where the task began), given in Step 4. The session's replies stay out: they are the author's reading of the work.

**The prompt carries no reading of the author's.** The point is a review of the code, not of the author's account of it. A sentence such as "the storage layout is unchanged, verified" is a claim under review; written into the prompt, the reviewer takes it as ground already covered and skips it (a contract shipped with a changed layout this way, and a live bot priced everything at 0 for hours). So the prompt holds the user's words and decisions, what is under review (commits, files), the paths to read, and areas to probe phrased as questions. It holds no conclusion, verification claim, evidence summary or inference of the author's about the code or outside state, and no list of what earlier passes or tests found. A test may be named as a command the reviewer can run, never as a result.

### Step 2 — Capture what's under review

List the specific surface to audit:

- Uncommitted diff (`git status --short` + `git diff --stat`)
- Just-committed work (specific commit SHAs)
- Specific files the user pointed at
- Drafts in known directories (`content/drafts/`, `proposals/`, etc.)

For UI / visual / generated-image work, **point to the rendered artifact** (PNG, PDF, deployed URL), not just the source. Source alone misses layout / wrap / density issues.

For long outputs (drafts, specs, posts), do not paste the whole content into the prompt — tell the reviewer the path and have it `Read` the file itself. Pasting bloats the prompt and the reviewer's read of the live file is more authoritative anyway.

**Solidity.** When the surface includes `.sol` files, or the user names a contract to review before deploy, read `references/solidity.md` and run its security pass beside this one (deploy mode runs it alone). It has its own prompt; don't fold its lenses into this one.

### Step 3 — Pick risk categories

Two lenses go into every prompt; they are the reason to bring in a second model:

- **Edge cases**: empty / huge / malformed input, concurrency and re-entry, partial failure and retries, first run vs. upgrade, platform and locale differences, interactions with existing features. Each one names the concrete input or state, the resulting behavior, and how often that input occurs in real use: common, plausible, or rare.
- **Test coverage**: which behaviors of the change have no test, which tests would still pass if the code were wrong, which edge cases above lack a test. Name the missing test cases, not just "add tests".

Add a third lens when the diff calls an external API (a library function, CLI flag, SDK method, platform or service endpoint, config key) the code didn't use before, or uses an existing one in a drastically different way (new arguments or options, a different calling context, relying on behavior it didn't rely on before):

- **Official docs check**: list each such method by name in the prompt and have the reviewer check it against the official documentation: whether it exists in the version the project pins, its signature and defaults, its return and error behavior, deprecations, and documented caveats the code ignores. The reviewer cites the doc URL or `ctx7` result for every finding; a claim checked only against memory doesn't count. Picking the methods stays with you, since you know what the change introduced; the reviewer adds any you missed.

Add **1-3** project-specific categories on top. Don't enumerate all of them — a 7-section adversarial prompt produces a 5000-word review that wastes context. Tailor.

Common categories (pick what fits):

- **Correctness** — logic errors, off-by-one, wrong API usage, race conditions, unhandled error paths
- **Security** — injection, secret exposure, unsafe defaults, privilege escalation, untrusted input crossing trust boundaries
- **Factual accuracy** — claims about products / prices / rates / specs / API behavior. Demand source citations (issuer page > aggregator > blog).
- **API contracts** — breaking changes vs prior version, schema drift, missing migration, version skew
- **Performance** — O(n²) hot paths, N+1 queries, memory leaks, unnecessary network calls, missing pagination
- **Documentation** — stale docs, README mismatches code, missing examples, undocumented breaking change
- **Style / convention** — code patterns inconsistent with rest of the codebase (read 2-3 sibling files first)
- **UX** — error messages, edge cases, accessibility, regressions in the golden path
- **Language quality** — for non-English copy: unnatural translation tone, jargon misuse, terminology consistency, target-reader fit
- **Visual quality** — slide / image / UI rendering: heading wraps, font hierarchy, color semantics, asymmetric layouts (require rendered PNG, not source)
- **Compliance** — FTC disclosure, license headers, GDPR / CCPA / HIPAA / SOC2 implications, content licensing
- **Domain-specific** — anything the project's `AGENTS.md` defines as failure mode (transfer-direction grammar in CCM, etc.)

If the project has known historical failure modes (past incidents, recurring bug classes), pull those forward into a "known traps" section.

### Step 4 — Assemble the prompt

Use this skeleton. Substitute the bracketed sections with what you found in Steps 1-3. Keep the whole prompt under ~3KB; long prompts dilute the reviewer's focus. Describe hostile input in plain code-review terms ("untrusted input", "a crafted request"): Codex refuses prompts that ask it to imagine a "malicious payload" or "adversarial payload" as a cyber request. The Run section passes it to the reviewer via a quoted heredoc — no intermediate file.

```
You are auditing work produced by another AI assistant (Claude) for the {PROJECT_NAME} project.

Before reviewing, READ the following for context:
{LIST OF ABSOLUTE OR REPO-RELATIVE PATHS — AGENTS.md, README, DESIGN.md, the
files under review, etc.}

## The user's actual goal
{The user's exact request, verbatim, and the decisions they made.}
Everything the user said on this, in order (their words only): {<stamp>-user.md path}

## Under review
{Commits, the diff range (`HEAD~3..HEAD`, `git diff main`) and files only; for
drafts, the path to Read. Tests as commands the reviewer may run. Nothing on
what the change does or why it is correct.}

## Review from first principles

Your job is not to confirm completion. Your job is to catch errors that
would {COST WHAT — readers' money, security incident, broken API consumers,
regulatory fine, etc.}. Be adversarial. If a claim cannot be verified from
the cited source, flag it. The design direction is settled; raise a design
problem only when it causes a concrete bug.

## Edge cases
{3-6 project-specific edge cases to probe. For each issue found, give the
concrete input/state, the resulting wrong behavior, and how often that input
occurs in real use (common / plausible / rare).}

## Before calling anything correct
Most missed defects sit in code that was read and judged fine. Before you
judge a changed point correct, build the smallest execution (input, order,
history) under which it would be wrong, and name the code that rules it out;
a caveat ("non-atomic, but...") is not a ruling. Apply this to every changed
point, and always to these:
- A side effect that fails partway: what state remains, and how does the
  caller, the next run or a restart read it?
- Saved data: does the new reader accept everything the current and older
  writers produce, with the same meaning?
- Retry, recovery or deferred work: build one concrete sequence from the
  failed state back to the intended processing, with normal updates in
  between. "The retry state is saved" is not "the retry runs".
- A set kept for dedupe, history or caching: where entries are added, where
  they are removed, and what bounds its size.
When you find a defect, put the question that found it to every other place
with the same shape.

## Against the real data
{Where the code runs on a live system's state (a file, a table, a box's saved
state), give the reviewer a copy or its path (never one holding secrets or
personal data: the reviewer's model runs outside this machine) and ask it to
walk the change over those real entries: what the change does to them, not only to the
inputs the tests build. Also ask whether a new path into an existing list or
decision applies every filter the old paths apply.}

## Test coverage
{Which changed behaviors and edge cases have no test; which tests would pass
if the code were wrong. Name the missing test cases.}

## Official docs check
{Only when Step 3 adds this lens. List the new or drastically changed external
methods (name, file:line, the version the project pins). Check each against its
official documentation: `ctx7 library <name>` then `ctx7 docs <id> "<query>"`,
plus `--help` for CLIs; fetch the vendor's docs only if ctx7 has no hit. Flag
wrong signatures, unsupported options, behavior the docs contradict,
deprecations, and caveats the code ignores. Cite the doc URL or ctx7 id for
each. Add methods the list missed.}

{1-3 project-specific RISK SECTIONS from Step 3, each with 3-6 specific
things to check. Tailor wording to project — do not copy generic boilerplate.}

## Known traps for this project
{Optional. List historical failures if AGENTS.md or commit history surfaces them.
Skip if nothing specific.}

## Constraints
- Output ≤ 600 words total. Brevity over completeness.
- Subagents: at most 3, each passed `model: "<sol>"` and
  `reasoning_effort: "medium"` on its spawn_agent call and told to stop at 30
  tool calls. Let them read code, run commands and fetch docs in parallel;
  keep the judgment and the verdict yourself.
- Read the diff and the files listed above. Open another file only to follow
  a call, type or caller the change depends on. At most 30 tool calls.
- Do not retry the same URL more than 2 times. If a source 403s twice, note
  the failure and move on.
- Read narrowly; every byte of command output fills your context. Start
  diffs with `git diff --stat`, then `git diff -- <path>` per file. Read
  files in ranges (`sed -n 'A,Bp'`, ~80 lines at a time) found via
  `rg -n`, never `cat` or `nl -ba` several files at once. Bound searches
  with `rg -l`, `-m N`, `--max-columns 200`, or `| head`.

## Output format

For each finding:

    [BLOCKER | CONCERN | NIT] <one-line title>
    <2-4 lines of reasoning>
    Location: path/to/file:line (or "draft caption", etc.)
    Source: <URL or path — REQUIRED for any factual correction>

End with one verdict line:
    VERDICT: Ship it
or
    VERDICT: Do not ship until BLOCKERs resolved

Be blunt. A false positive costs a minute; a false negative costs
{whatever the project cares about}.
```

## Run

`codex` is on PATH via shell inheritance — call it directly, no `mise exec --` wrapper. Feed the Step 4 prompt over stdin via a quoted heredoc:

```bash
mkdir -p <root>/tmp/impl-review
codex exec --json -C <root> -m <model> -c model_reasoning_effort=<effort> -o <root>/tmp/impl-review/<stamp>.md - > <root>/tmp/impl-review/<stamp>.jsonl <<'PROMPT'
{the assembled prompt from Step 4}
PROMPT
```

`--json` writes the run's events to the `.jsonl` file; its first line, `thread.started`, carries the `thread_id` that rebuttal rounds resume.

`<root>` is `git rev-parse --show-toplevel` (`pwd` outside a git repo) and `<stamp>` is `date +%Y%m%d-%H%M%S` followed by `-<topic>` (a 2-4 word kebab-case slug of the task, e.g. `20261106-104931-ci-gate-paths`), so parallel sessions never share a file; run both first and write them literally into the path. `-o` saves the reviewer's final message (the findings, without tool-call traces) to the project's `tmp/`, because the background task's output file sits in a per-session temp directory that does not survive. `-C <root>` makes the project the reviewer's working root wherever the session started; still give every path in the prompt as an absolute path under `<root>`.

The daily model and effort in `~/.codex/config.toml` are not tuned for reviews, so the review pins both. `<model>` is the newest Astra, Codex's most capable tier, read from Codex's model catalog (a lower `priority` is newer); resolve it first and write it literally, like `<stamp>`:

```bash
jq -r '[.models[] | select(.slug | test("^gpt-[0-9.]+-astra$"))] | sort_by(.priority)[0].slug // empty' ~/.codex/models_cache.json
```

`<sol>` is the newest Sol, resolved the same way with `sol` in place of `astra`, and written literally into the prompt's Constraints. Spawned subagents otherwise inherit the reviewer's Astra model and effort, and Codex ignores the model in role files (`agents/*.toml`), so the prompt has to name it. Their cost is mostly the context each one reloads and rereads on every tool call, so the count and the call cap matter more than the per-token price.

Empty output means the catalog is missing (Codex has not run on this machine) or the tier was renamed: stop and tell the user rather than guess a slug.

`<effort>` is `medium` by default. Use `high` when the change is security-sensitive, an API contract, or irreversible (migrations, deploys, anything moving money), or when the user asks for it.

Stale Codex credentials shrink the catalog to older models without any error, so the newest Astra above would silently be an old one. Before using it, check that every model pinned in Codex's own config is still in the catalog:

```bash
for p in $(rg -oN --no-filename 'gpt-[0-9.]+-[a-z]+' ~/.codex/config.toml ~/.codex/agents -g '*.toml' | sort -u); do jq -e --arg s "$p" 'any(.models[]; .slug == $s)' ~/.codex/models_cache.json >/dev/null || echo "missing $p"; done
```

Any `missing` line: stop and ask the user to log in again with `! codex logout && codex login`, then resolve the model again.

The `-` arg tells `codex exec` to read the prompt from stdin. The heredoc ends at the delimiter, so EOF arrives and the call doesn't hang.

**Don't combine `codex exec review --uncommitted` with a custom prompt.** Those flags are mutually exclusive (`error: the argument '--uncommitted' cannot be used with '[PROMPT]'`). Use plain `codex exec` with a custom prompt — the project-specific adversarial framing is the value-add. The built-in `review` mode is fine for generic code review but skips everything Steps 1-3 composed.

**Heredoc hygiene.** Quote the delimiter (`<<'PROMPT'`) so nothing in the prompt body is shell-expanded, and make sure no line of the body is exactly `PROMPT`. If the prompt is unusually long or you want it inspectable/re-runnable after the fact, writing it to `<root>/tmp/impl-review/prompt.md` and redirecting (`< <root>/tmp/impl-review/prompt.md`) still works.

**Run in the background.** Reviews take 1-5 minutes. Use `run_in_background: true` on the Bash tool call and continue with other work; you'll be notified on completion. Don't poll, don't sleep.

## Antigravity reviewer (optional)

Only when the user asks for it ("/impl-review agy", "Neon で", "Antigravity で"), typically while the Codex quota is short: the same review on Gemini 4 Neon at high effort, a model family apart from both Claude and Codex. Write the Step 4 prompt to `<root>/tmp/impl-review/<stamp>-prompt.md`, with the Subagents line replaced by "Do not spawn subagents." and a last line "MODEL: <your exact model name>", then run it in the background:

```bash
agy -p "$(cat <root>/tmp/impl-review/<stamp>-prompt.md)" --model gemini-4-neon-high --settings "{\"permissions\":{\"allow\":[\"command(rg *)\",\"command(git diff*)\",\"command(git log*)\",\"command(git show*)\",\"read_file($HOME/.gitconfig.local)\"]}}" --output-format json --print-timeout 900s > <root>/tmp/impl-review/<stamp>-agy.json 2> <root>/tmp/impl-review/<stamp>-agy.err
```

- Run it from `<root>`, since `agy` has no `-C`. The terminal sandbox hides files outside the project, and git fails on every call when it cannot read the `~/.gitconfig.local` that `~/.gitconfig` includes, so that one file gets a `read_file` rule (an absolute path, hence `$HOME` in double quotes). Headless mode denies any tool needing approval, so the review stays read-only; don't add `--dangerously-skip-permissions`.
- Read `.response` from the JSON in place of the `-o` file. A `print_timeout` (`DEADLINE_EXCEEDED` in `.err`) returns an empty response with the conversation saved: ask it once to finish from what it has (`agy -r <conversation_id> -p "Time is up. Write your findings now, in the required format."`, same flags). Any other failure: report it, don't widen the permissions.
- Rebuttal rounds, when they run, resume the same conversation: `agy -r <conversation_id> -p "<rebuttal>"` with the same flags, `<conversation_id>` from `.conversation_id`. Antigravity's FAQ allows calling the unmodified CLI headless as a tool or subagent; what it forbids is using the harness as a raw model proxy (an inference backend for another agent's loop), and a rebuttal round is a whole review task, not a turn of this session's loop.
- The Solidity pass stays on Codex, or Fable per `references/solidity.md`.
- Log with `reviewer: "antigravity"` and the `MODEL:` line as `model`, so its findings can be compared with Codex's.

## Rebuttal rounds

**Only when Codex refuses a run for its quota (a usage-limit error from `codex exec`), and for that review alone: run no rebuttal rounds, one Codex round per review.** While Codex runs, fixes go back to the same reviewer as below, never to `/code-review`. Check fixes and class fixes (step 6) with `/code-review medium` on the fix diff instead (Claude Code's built-in review; in Codex, skip it and say so in the report), and take every disputed finding straight to the user per step 8. The procedure below is what resumes when the user lifts this.

The first round stays a cold read; the follow-up is a conversation with the same reviewer in its own thread. Start one when you disagree with any BLOCKER or CONCERN, when a BLOCKER's class fix needs checking (step 6 below; the reviewer answers `CLOSED` or `OPEN` with the path still open), or when the user asks you to put a point to the reviewer. Send only what is new since the last round, each part labeled with who said it: per disputed finding, its title and the paths, commands or doc links that bear on it, for the reviewer to read and run itself (never your argument, evidence summary or conclusion on why it is closed); the user's words verbatim when they weighed in; and paths to anything changed since. Ask the reviewer to answer each disputed finding with `HOLD` or `CONCEDE` and one line why.

```bash
codex exec resume <thread_id> -m <model> -c model_reasoning_effort=<effort> -c sandbox_mode='"read-only"' -o <root>/tmp/impl-review/<stamp>-r2.md - > /dev/null <<'PROMPT'
{the rebuttal}
PROMPT
```

`<thread_id>` comes from `jq -r 'select(.type=="thread.started") | .thread_id' <root>/tmp/impl-review/<stamp>.jsonl`. `resume` takes no `-C` or `-s`, so the sandbox goes through `-c` and every path stays absolute. At most two rebuttal rounds (`-r2`, `-r3`); after that, the remaining disagreement goes to the user. Conceded findings are listed as resolved, one line each; held ones go to the user with both positions, per step 8 below.

## Reporting back to the user

When the reviewer returns:

1. **Read the `-o` file, not the event log.** The `.jsonl` file holds every tool call; the `-o` file holds only the findings. If the `-o` file is missing or empty (the run failed), check the tail of the `.jsonl` file for the error.
2. Print the reviewer's VERDICT line.
3. Group findings: BLOCKERs first, then CONCERNs, then NITs.
4. For each finding, state whether you agree.
5. **Verify reviewer-cited URLs before accepting them.** The reviewer can hallucinate sources. If it says "the issuer page says X", fetch the page and confirm. If the URL 404s or doesn't say what was cited, treat that finding as uncertain.
6. If BLOCKERs are valid, fix before reporting the work as done. Do not commit / publish until resolved. A BLOCKER whose fix would change the direction, design or scope goes to the user first, per step 8. A finding names one path; fix its class: search the change for every other path with the same cause (another entry to the same list, another lookup of the same cache) and fix those too. The fixes then go back to the same reviewer as a rebuttal round asking whether the class is closed, before the commit. Only when Codex refuses for its quota does `/code-review` check the fixes instead.
7. If you disagree with the reviewer, say why — don't auto-capitulate. The reviewer's verdict is not the last word; you remain responsible for the output.
8. Settle each finding:
   - A detail you agree with (a missing test, a wrong number, an edge case users will hit): fix it without asking, one summary line each.
   - A rare edge case with low impact (no data loss, secret exposure, money, or broken golden path): log it as "noted, not fixed", no code change; the fix costs every reader for a bug almost nobody meets. Rare but severe: fix it, or take it to the user if the fix changes design or scope.
   - A contentious finding (you disagree, or it changes direction, design or scope rather than a detail): steps 2-4 go out as reply text first, listing each one with its evidence and your position, since the user cannot choose between findings they have not seen. Then ask with AskUserQuestion, one question per finding (at most 4 per call): the reviewer's point verbatim, your position and the trade-off, the two fixes as options. Don't paraphrase the reviewer into agreement; a reviewer who misread the plan is the case this catches.
9. Log one line to `~/.local/state/review/log.jsonl` (create the directory if missing) once findings are settled, after the user's answers to any step 8 questions, so reviewers can be compared across projects later. Counts come from your step 4 judgments (a "noted, not fixed" finding is accepted); `user_overrode` is step 8 answers where the user sided against your position.

```bash
jq -nc '{date: (now | todate), project: "<repo dir name>", skill: "impl-review", reviewer: "codex", model: "<model>", findings: {blocker: 0, concern: 0, nit: 0}, accepted: 0, rejected: 0, user_overrode: 0, rounds: 1, conceded: 0, seconds: 0}' >> ~/.local/state/review/log.jsonl
```

## Notes

- The reviewer sees the repo fresh from disk. Uncommitted work that isn't even saved to disk won't be visible — write the file first.
- For projects with a domain-heavy review (financial fact-checking, FTC compliance, language quality, etc.), prefer a project-local `impl-review` skill with the project-specific prompt baked in at `.claude/skills/impl-review/SKILL.md`. This global skill is the fallback for projects that don't have one.
