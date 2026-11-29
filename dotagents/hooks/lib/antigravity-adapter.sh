#!/bin/bash
# Run a Claude Code PreToolUse hook under Antigravity: translate Antigravity's
# input into Claude's shape, run the hook, and translate its verdict back.
# usage (in ~/.gemini/config/hooks.json): antigravity-adapter.sh <hook-script>
#
# Tool names and argument keys are what Antigravity CLI actually sends, which
# differ from its hooks docs (write_file/edit_file, Path/Content/Target).
# The Claude-shaped input carries no `model` key, so hooks that downgrade
# `ask` for Codex leave it as `ask`.

hook="$1"
input=$(cat)

claude=$(printf '%s' "$input" | jq -c '
  .toolCall as $t
  | {
      run_command: {tool_name: "Bash", tool_input: {command: $t.args.CommandLine}},
      write_file: {tool_name: "Write", tool_input: {file_path: $t.args.Path, content: $t.args.Content}},
      edit_file: {tool_name: "Edit", tool_input: {file_path: $t.args.Path, old_string: $t.args.Target, new_string: $t.args.Replacement}},
      search_web: {tool_name: "WebSearch", tool_input: {query: $t.args.query}}
    }[$t.name // ""] as $m
  | if $m == null then empty
    else $m + {
      hook_event_name: "PreToolUse",
      session_id: .conversationId,
      cwd: (.cwd // .workspacePaths[0]),
      transcript_path: .transcriptPath
    } end' 2>/dev/null)

if [ -z "$claude" ]; then
  echo '{"decision":"allow"}'
  exit 0
fi

err=$(mktemp)
out=$(printf '%s' "$claude" | "$hook" 2>"$err")
code=$?
reason_err=$(cat "$err")
rm -f "$err"

if [ "$code" -eq 2 ]; then
  jq -nc --arg r "$reason_err" '{decision: "deny", reason: $r}'
  exit 0
fi

verdict=$(printf '%s' "$out" | jq -c '
  (.hookSpecificOutput // {}) as $h
  | if $h.permissionDecision == "deny" or $h.permissionDecision == "ask"
    then {decision: $h.permissionDecision, reason: ($h.permissionDecisionReason // "")}
    else empty end' 2>/dev/null)
if [ -n "$verdict" ]; then echo "$verdict"; else echo '{"decision":"allow"}'; fi
