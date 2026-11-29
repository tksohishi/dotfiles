#!/usr/bin/env bats

ADAPTER="$BATS_TEST_DIRNAME/../../dotagents/hooks/lib/antigravity-adapter.sh"

agy_input() {
  jq -nc --arg n "$1" --argjson a "$2" \
    '{toolCall: {name: $n, args: $a}, conversationId: "c1", cwd: "/w", workspacePaths: ["/w"], transcriptPath: "/t"}'
}

stub() {
  local path="$BATS_TEST_TMPDIR/$1"
  printf '#!/bin/bash\ncat > "%s.in"\n%s\n' "$path" "$2" > "$path"
  chmod +x "$path"
  echo "$path"
}

claude_verdict() {
  printf 'jq -nc %q' "{hookSpecificOutput: {hookEventName: \"PreToolUse\", permissionDecision: \"$1\", permissionDecisionReason: \"why\"}}"
}

@test "maps run_command to a Bash hook input" {
  hook=$(stub rec 'exit 0')
  run "$ADAPTER" "$hook" <<< "$(agy_input run_command '{"CommandLine":"echo hi"}')"
  [ "$output" = '{"decision":"allow"}' ]
  [ "$(jq -c '{tool_name, tool_input, session_id, cwd, transcript_path}' "$hook.in")" = '{"tool_name":"Bash","tool_input":{"command":"echo hi"},"session_id":"c1","cwd":"/w","transcript_path":"/t"}' ]
}

@test "maps write_file and edit_file to Write and Edit" {
  hook=$(stub rec 'exit 0')
  run "$ADAPTER" "$hook" <<< "$(agy_input write_file '{"Path":"/w/a","Content":"x"}')"
  [ "$(jq -c '{tool_name, tool_input}' "$hook.in")" = '{"tool_name":"Write","tool_input":{"file_path":"/w/a","content":"x"}}' ]
  run "$ADAPTER" "$hook" <<< "$(agy_input edit_file '{"Path":"/w/a","Target":"x","Replacement":"y"}')"
  [ "$(jq -c '{tool_name, tool_input}' "$hook.in")" = '{"tool_name":"Edit","tool_input":{"file_path":"/w/a","old_string":"x","new_string":"y"}}' ]
}

@test "maps search_web to WebSearch" {
  hook=$(stub rec 'exit 0')
  run "$ADAPTER" "$hook" <<< "$(agy_input search_web '{"query":"q"}')"
  [ "$(jq -c '{tool_name, tool_input}' "$hook.in")" = '{"tool_name":"WebSearch","tool_input":{"query":"q"}}' ]
}

@test "passes the Claude input without a model key" {
  hook=$(stub rec 'exit 0')
  run "$ADAPTER" "$hook" <<< "$(agy_input run_command '{"CommandLine":"x"}')"
  [ "$(jq 'has("model")' "$hook.in")" = false ]
}

@test "allows an unmapped tool without running the hook" {
  hook=$(stub rec 'exit 0')
  run "$ADAPTER" "$hook" <<< "$(agy_input read_file '{"Path":"/w/a"}')"
  [ "$output" = '{"decision":"allow"}' ]
  [ ! -e "$hook.in" ]
}

@test "translates a deny verdict" {
  hook=$(stub deny "$(claude_verdict deny)")
  run "$ADAPTER" "$hook" <<< "$(agy_input run_command '{"CommandLine":"x"}')"
  [ "$output" = '{"decision":"deny","reason":"why"}' ]
}

@test "translates an ask verdict" {
  hook=$(stub ask "$(claude_verdict ask)")
  run "$ADAPTER" "$hook" <<< "$(agy_input run_command '{"CommandLine":"x"}')"
  [ "$output" = '{"decision":"ask","reason":"why"}' ]
}

@test "turns exit 2 into a deny with stderr as the reason" {
  hook=$(stub exit2 'echo blocked >&2; exit 2')
  run "$ADAPTER" "$hook" <<< "$(agy_input run_command '{"CommandLine":"x"}')"
  [ "$output" = '{"decision":"deny","reason":"blocked"}' ]
}

@test "allows when the hook prints an allow verdict" {
  hook=$(stub allow "$(claude_verdict allow)")
  run "$ADAPTER" "$hook" <<< "$(agy_input run_command '{"CommandLine":"x"}')"
  [ "$output" = '{"decision":"allow"}' ]
}
