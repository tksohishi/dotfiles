#!/bin/bash
# UserPromptSubmit (Claude only): the one note every turn carries. Besides the
# local time, it says the reply is in Japanese: the other per-turn reminders
# (the output style's, the ja-spacing notes) are English, and in long sessions
# whose context is mostly English summaries and commit messages, replies drifted
# into English and reply-language.ts had to send them back for a rewrite.
days=(月 火 水 木 金 土 日)
read -r ymd u hms tz <<< "$(date '+%Y-%m-%d %u %H:%M:%S %Z')"
now="${ymd}（${days[u-1]}）${hms} ${tz}"
jq -nc --arg ctx "現在時刻: ${now}。 返答は日本語で書く。" \
  '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $ctx}}'
