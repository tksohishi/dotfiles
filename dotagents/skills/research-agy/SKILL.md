---
name: research-agy
description: Hand a research question to the Antigravity CLI (`agy -p`, on whatever model Antigravity is set to) as a parallel researcher with its own Google search, then compare its answer and sources with this session's own research. Use when the user says "/research-agy", "agy でも調べて", "Antigravity でも調べて", "Neon でも調べて", "リサーチのお供", or asks for a second, independent search on a factual question.
---

# Research with Antigravity

Antigravity searches with Google and reasons on a different model, so it finds sources this session's search misses and disagrees where a fact is shaky. It is a second researcher, not a reviewer and not an inference backend: give it the whole question and take back one finished answer. Antigravity's terms allow calling the CLI headless as a tool or subagent, but forbid using it as a raw model proxy inside another agent's loop, so never call it turn by turn.

## Compose the prompt

The researcher never sees this conversation. Write the prompt to `<root>/tmp/research-agy/<stamp>-prompt.md` (`<root>` is `git rev-parse --show-toplevel`, `pwd` outside a repo; `<stamp>` is `date +%Y%m%d-%H%M%S`):

1. The question, with the user's own words quoted, and what the answer feeds (a purchase, a config choice, a reply).
2. Constraints the user gave (time window, region, sources to prefer or avoid).
3. Nothing of what this session has found: a finding stated in the prompt is one the researcher confirms instead of checking.
4. This block, verbatim:

```
Rules:
- Search the web, then read each primary source itself with `http <url>` (GitHub, official docs, the publisher's own page), not a summary of it.
- Read at most about 15 pages, then answer with what you have; name what you did not get to.
- For each claim give the URL you read and the exact passage or number.
- Mark claims you could only find in secondary sources as SECONDARY.
- Do not create or edit any file.
- Answer in English, at most 500 words.
- Last line: MODEL: <your exact model name>
```

## Run

```bash
agy -p "$(cat <root>/tmp/research-agy/<stamp>-prompt.md)" --settings '{"permissions":{"allow":["command(http *)"]}}' --output-format json --print-timeout 600s > <root>/tmp/research-agy/<stamp>-agy.json 2> <root>/tmp/research-agy/<stamp>-agy.err
```

Run it with `run_in_background: true` and do this session's own research on the same question meanwhile, without waiting.

- No `--model`: the model is whatever the user picked in Antigravity's `/model`; the `MODEL:` line reports it.
- Headless mode cannot prompt, so any tool needing approval is denied. The session-only `--settings` rule lets it fetch pages with `http`; don't add `--dangerously-skip-permissions`. `--mode plan` stops after planning, so it is not used.
- The dotfiles guards run under Antigravity too (`~/.gemini/config/hooks.json`), so `outbound-private` screens its searches and fetches.

## Report back

1. Read `.response` from the JSON. A `print_timeout` (`DEADLINE_EXCEEDED` in `.err`) comes back with an empty response even though the research is done or nearly so; the conversation is saved, so ask it to finish instead of rerunning:

   ```bash
   agy -r <conversation_id> -p "Time is up. Stop searching and write your answer now from what you have already found, following the original Rules." --settings '{"permissions":{"allow":["command(http *)"]}}' --output-format json --print-timeout 300s > <root>/tmp/research-agy/<stamp>-agy-final.json
   ```

   `<conversation_id>` is `.conversation_id` in the first JSON. Any other failure (another `status`, an empty response, an auto-denied permission in `.err`): report the error, don't retry with broader permissions.
2. Lay the two answers side by side: where they agree, where they differ, and which sources only one side found. Open the source behind every disagreement before saying which side is right; a claim neither side read in a primary source stays unverified.
3. Name the model from the `MODEL:` line.
