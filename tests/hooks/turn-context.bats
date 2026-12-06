#!/usr/bin/env bats

HOOK="$BATS_TEST_DIRNAME/../../dotagents/hooks/turn-context.sh"

@test "gives the local time with a Japanese weekday and asks for a Japanese reply" {
  run "$HOOK" <<< '{}'
  [ "$status" -eq 0 ]
  ctx=$(jq -r '.hookSpecificOutput.additionalContext' <<< "$output")
  [[ "$ctx" =~ ^現在時刻:\ [0-9]{4}-[0-9]{2}-[0-9]{2}（[月火水木金土日]）[0-9]{2}:[0-9]{2}:[0-9]{2}\ [A-Z]+ ]]
  [[ "$ctx" == *"返答は日本語で書く。" ]]
  [ "$(jq -r '.hookSpecificOutput.hookEventName' <<< "$output")" = UserPromptSubmit ]
}
