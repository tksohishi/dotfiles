#!/usr/bin/env bats

HOOK="$BATS_TEST_DIRNAME/../../dotagents/hooks/reply-language.ts"

setup() {
  T="$BATS_TEST_TMPDIR/t.jsonl"
  : > "$T"
}

user() { jq -nc --arg s "$1" '{type:"user",message:{role:"user",content:$s}}' >> "$T"; }
stop() { run bun "$HOOK" <<< "$(jq -nc --arg t "$T" --arg m "$1" '{hook_event_name:"Stop",transcript_path:$t,last_assistant_message:$m,stop_hook_active:false}')"; }

@test "blocks an English reply to a Japanese prompt" {
  user "これ直して"
  stop "I fixed the bug in the parser and pushed the commit to main."
  [ "$status" -eq 0 ]
  jq -e '.decision == "block"' <<< "$output"
}

@test "passes a Japanese reply" {
  user "これ直して"
  stop "パーサーのバグを直して main に push しました。"
  [ -z "$output" ]
}

@test "passes an English reply to an English prompt" {
  user "please fix the parser bug"
  stop "I fixed the bug in the parser and pushed the commit to main."
  [ -z "$output" ]
}

@test "passes English when the Japanese prompt asks for English" {
  user "空の色について一言。ただし返答は必ず英語の1文だけで書いて。"
  stop "The sky is a clear and brilliant blue this afternoon."
  [ -z "$output" ]
  user "この文を英訳して: 今日は晴れ"
  stop "It is sunny today, with clear skies all around the city."
  [ -z "$output" ]
}

@test "does not count a blockquoted draft for an outside party" {
  user "返信の下書きを書いて"
  stop $'下書きです。\n\n> Thanks for the update, I will review the proposal and get back to you tomorrow.'
  [ -z "$output" ]
}

said() { jq -nc --arg s "$1" '{type:"assistant",message:{role:"assistant",content:[{type:"text",text:$s}]}}' >> "$T"; }

@test "does not count the previous draft handed back without its quote marks" {
  user "返信の下書きを書いて"
  said $'下書きです。\n\n> Thanks for the update, I will review the proposal and get back to you tomorrow.'
  user "クオートなし"
  stop "Thanks for the update, I will review the proposal and get back to you tomorrow."
  [ -z "$output" ]
  stop $'Thanks for the update, I will review the proposal and get back to you tomorrow.\n\nI also changed the parser and pushed the fix to main today.'
  jq -e '.decision == "block"' <<< "$output"
}

fed() { jq -nc --arg s "Stop hook feedback:\n$1" '{type:"user",isMeta:true,message:{role:"user",content:$s}}' >> "$T"; }
active() { run bun "$HOOK" <<< "$(jq -nc --arg t "$T" --arg m "$1" '{hook_event_name:"Stop",transcript_path:$t,last_assistant_message:$m,stop_hook_active:true}')"; }

@test "blocks an English rewrite once more, then lets it through" {
  user "これ直して"
  said "I fixed the bug in the parser and pushed it to main."
  fed "reply-language: この返答は英語。"
  active "Sorry, I fixed the bug in the parser and pushed it to main."
  jq -e '.decision == "block" and (.reason | test("書き直しもまた英語"))' <<< "$output"
  said "Sorry, I fixed the bug in the parser and pushed it to main."
  fed "reply-language: この返答は英語。"
  active "Sorry again, I fixed the bug in the parser and pushed it to main."
  [ -z "$output" ]
}

@test "judges a reply after another Stop hook's block, and a new prompt resets the count" {
  user "これ直して"
  said "I fixed the bug in the parser and pushed it to main."
  fed "reply-language: この返答は英語。"
  said "I fixed the bug in the parser and pushed it to main."
  fed "reply-language: この返答は英語。"
  user "もう一度"
  said "I fixed the bug in the parser and pushed it to main."
  fed "other-hook: run the tests first."
  active "I ran the tests and they pass, and the fix is pushed to main."
  jq -e '.decision == "block"' <<< "$output"
}

ask() { run bun "$HOOK" <<< "$(jq -nc --arg t "$T" --arg q "$1" '{hook_event_name:"PreToolUse",tool_name:"AskUserQuestion",tool_use_id:"toolu_q",transcript_path:$t,tool_input:{questions:[{question:$q}]}}')"; }

@test "denies a question whose text is too long, and passes a short one" {
  ask "acme-api から依頼です。 AskUserQuestion の直前に書かれた英語の文章が、チェックされずにあなたに見えてしまうとのことです。 進めますか?"
  jq -e '.hookSpecificOutput.permissionDecisionReason | test("質問文が長い")' <<< "$output"
  jq -nc '{type:"assistant",message:{role:"assistant",content:[{type:"text",text:"質問の前に本文を日本語で書きました。"}]}}' >> "$T"
  ask "質問の前にも言語判定を走らせる?"
  [ -z "$output" ]
}

@test "a peer session's English message or a task notice does not make the turn English" {
  user "これ直して"
  jq -nc '{type:"user",isMeta:true,message:{role:"user",content:"Another Claude session sent a message:\n<cross-session-message from=\"x\">Please fix the gateway and report back.</cross-session-message>"}}' >> "$T"
  jq -nc '{type:"user",message:{role:"user",content:"<task-notification>\n<task-id>b1</task-id>\n<status>completed</status>\n</task-notification>"}}' >> "$T"
  stop "The HyperSync gateway is built, committed, and pushed. Should I wire it into the runner next?"
  jq -e '.decision == "block"' <<< "$output"
}

@test "a compact's command echo, output and continuation summary do not make the turn English" {
  user "これ直して"
  user "<command-name>/compact</command-name>
<command-message>compact</command-message>"
  user "<local-command-stdout>Compacted (ctrl+o to see full summary)</local-command-stdout>"
  user "This session is being continued from a previous conversation that ran out of context. The summary below covers the earlier portion."
  stop "The HyperSync gateway is built, committed, and pushed. Should I wire it into the runner next?"
  jq -e '.decision == "block"' <<< "$output"
}

@test "does not count a plain-text draft led by a Japanese line naming where it goes" {
  user "Stef に返信して"
  stop $'Telegram の Stef との DM に送る文面です。\n\nThanks! I\'m still working on the new placement. Also, is there a way to send a few txs to Submit at the same moment on our key?'
  [ -z "$output" ]
}

@test "blocks the same draft with no Japanese lead, and a plain English reply" {
  user "Stef に返信して"
  stop $'Thanks! I\'m still working on the new placement. Also, is there a way to send a few txs to Submit at the same moment on our key?'
  jq -e '.decision == "block"' <<< "$output"
  stop $'結果です。\n\nI fixed the bug in the parser and pushed the commit to main, and the tests pass now.'
  jq -e '.decision == "block"' <<< "$output"
}

@test "does not count a revised draft after a Japanese line in the turn after a draft" {
  user "Stef に返信して"
  said $'Telegram の Stef との DM に送る文面です。\n\nThanks! I\'m still working on the new placement. Also, is there a way to send a few txs to Submit at the same moment on our key?'
  user "One more thing は変"
  stop $'確かに3つ聞いているので合いませんでした。直します:\n\nThanks! I\'m still working on the new placement. Also, could we send a few txs to Submit at the same moment on our key?'
  [ -z "$output" ]
}

@test "blocks English after a Japanese line when the previous turn held no draft" {
  user "これ直して"
  said "パーサーを直しました。"
  user "テストは?"
  stop $'結果です。\n\nI fixed the bug in the parser and pushed the commit to main, and the tests pass now.'
  jq -e '.decision == "block"' <<< "$output"
}
