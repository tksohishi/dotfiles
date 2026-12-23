#!/usr/bin/env bats

HOOK="$BATS_TEST_DIRNAME/../../dotagents/hooks/cron-state.sh"

setup() {
  export HOME="$BATS_TEST_TMPDIR"
  export CLAUDE_PID=$$
  DIR="$HOME/.claude/state/crons/$$-$(ps -o lstart= -p $$ | tr -cd '[:alnum:]')"
}

create() {
  "$HOOK" <<< "{\"session_id\":\"s1\",\"tool_name\":\"CronCreate\",\"tool_input\":{\"cron\":\"$1\",\"prompt\":\"x\"$2},\"tool_response\":{\"id\":\"j1\",\"humanSchedule\":\"Every 30 minutes\",\"recurring\":true,\"nextFireAt\":$3}}"
}

fields() { head -1 "$DIR/j1" | cut -d' ' -f"$1"; }

statusline() {
  "$BATS_TEST_DIRNAME/../../dotclaude/statusline.sh" <<< "{\"session_id\":\"$1\",\"workspace\":{\"current_dir\":\"$HOME\"}}"
}

# record <process key> <session_id> <created>
record() {
  mkdir -p "$HOME/.claude/state/crons/$1"
  printf '%s\n%s\n' "1 true $3 0 13 43" "$2" > "$HOME/.claude/state/crons/$1/j1"
}

@test "13,43 records minutes and the scheduler offset" {
  run create "13,43 * * * *" "" 1792545499302.25
  [ "$status" -eq 0 ]
  [ "$(fields 1)" = 1792545499 ]
  [ "$(fields 2)" = true ]
  [ "$(fields 4)" = 319 ]
  [ "$(fields 5-)" = "13 43" ]
}

@test "*/30 expands from tool_input.cron, not humanSchedule" {
  run create "*/30 * * * *" "" 1792272771000
  [ "$status" -eq 0 ]
  [ "$(fields 4)" = 171 ]
  [ "$(fields 5-)" = "0 30" ]
}

@test "range with step expands" {
  run create "5-25/10 * * * *" "" 1792272771000
  [ "$(fields 5-)" = "5 15 25" ]
}

@test "non-hourly pattern keeps no minutes" {
  run create "7 */2 * * *" "" 1792272771000
  [ "$(fields 4)" = 0 ]
  [ -z "$(fields 5-)" ]
}

@test "one-shot keeps no minutes" {
  run create "17 9 25 12 *" ",\"recurring\":false" 1798208220000
  [ "$(fields 2)" = false ]
  [ -z "$(fields 5-)" ]
}

@test "CronDelete removes the job" {
  create "13,43 * * * *" "" 1792545499302
  [ -f "$DIR/j1" ]
  run "$HOOK" <<< '{"session_id":"s1","tool_name":"CronDelete","tool_input":{"id":"j1"}}'
  [ "$status" -eq 0 ]
  [ ! -f "$DIR/j1" ]
}

@test "a new session_id after /clear keeps the same directory" {
  create "13,43 * * * *" "" 1792545499302
  run "$HOOK" <<< '{"session_id":"s2","tool_name":"CronDelete","tool_input":{"id":"j1"}}'
  [ "$status" -eq 0 ]
  [ ! -f "$DIR/j1" ]
}

@test "no CLAUDE_PID writes nothing" {
  unset CLAUDE_PID
  run "$HOOK" <<< '{"tool_name":"CronCreate","tool_input":{"cron":"* * * * *"},"tool_response":{"id":"j1","nextFireAt":1}}'
  [ "$status" -eq 0 ]
  [ ! -d "$HOME/.claude/state/crons" ]
}

@test "the record names its session" {
  create "13,43 * * * *" "" 1792545499302
  [ "$(sed -n 2p "$DIR/j1")" = s1 ]
}

@test "statusline takes over a resumed session's jobs from a dead process" {
  record 99999999-gone s1 "$(date +%s)"
  run statusline s1
  [ "$status" -eq 0 ]
  [[ "$output" == *🕐* ]]
  [ -f "$DIR/j1" ]
  run statusline s2
  [[ "$output" == *🕐* ]]
}

@test "statusline leaves another session's jobs alone" {
  record 99999999-gone s1 "$(date +%s)"
  run statusline s2
  [ "$status" -eq 0 ]
  [[ "$output" != *🕐* ]]
  [ -f "$HOME/.claude/state/crons/99999999-gone/j1" ]
}

@test "statusline leaves jobs whose process still runs" {
  sleep 30 3>&- &
  live="$!-$(ps -o lstart= -p $! | tr -cd '[:alnum:]')"
  record "$live" s1 "$(date +%s)"
  run statusline s1
  kill $!
  [ "$status" -eq 0 ]
  [[ "$output" != *🕐* ]]
  [ -f "$HOME/.claude/state/crons/$live/j1" ]
}

@test "statusline shows a recurring job for 30 days" {
  record "${DIR##*/}" s1 $(( $(date +%s) - 29 * 86400 ))
  run statusline s1
  [[ "$output" == *🕐* ]]
  record "${DIR##*/}" s1 $(( $(date +%s) - 31 * 86400 ))
  run statusline s1
  [[ "$output" != *🕐* ]]
}

@test "a new job clears dead processes' records after 30 days" {
  crons="$HOME/.claude/state/crons"
  sleep 30 3>&- &
  live="$!-$(ps -o lstart= -p $! | tr -cd '[:alnum:]')"
  record 99999999-old s1 1
  record 99999998-recent s1 1
  record "$live" s1 1
  touch -t "$(date -v-32d +%Y%m%d%H%M)" "$crons/99999999-old" "$crons/$live"
  touch -t "$(date -v-29d +%Y%m%d%H%M)" "$crons/99999998-recent"
  run create "13,43 * * * *" "" 1792545499302.25
  kill $!
  [ "$status" -eq 0 ]
  [ ! -e "$crons/99999999-old" ]
  [ -f "$crons/99999998-recent/j1" ]
  [ -f "$crons/$live/j1" ]
  [ -f "$DIR/j1" ]
}
