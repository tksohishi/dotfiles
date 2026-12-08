#!/usr/bin/env bats

HOOK="$BATS_TEST_DIRNAME/../../dotagents/hooks/code-comments.ts"

setup() { F="$BATS_TEST_TMPDIR/a.ts"; }

# edit <file content> <added lines, newline-separated>
edit() {
  printf '%s\n' "$1" > "$F"
  run bun "$HOOK" <<< "$(jq -nc --arg f "$F" --arg a "$2" '{hook_event_name:"PostToolUse",tool_name:"Edit",tool_input:{file_path:$f},tool_response:{filePath:$f,structuredPatch:[{lines:($a | split("\n") | map("+" + .))}]}}')"
}

@test "passes a two-line comment" {
  edit $'// one\n// two\nconst x = 1' $'// one\n// two\nconst x = 1'
  [ -z "$output" ]
}

@test "flags a three-line comment block holding an added line" {
  edit $'// one\n// two\n// three\nconst x = 1' '// three'
  jq -e '.decision == "block" and (.reason | test("3行のコメント"))' <<< "$output"
}

@test "leaves a long block the edit did not touch" {
  edit $'// one\n// two\n// three\nconst x = 1\nconst y = 2' 'const y = 2'
  [ -z "$output" ]
}

@test "flags a date in an added comment, M/D and ISO" {
  edit $'// fixed on 12/06\nconst x = 1' '// fixed on 12/06'
  jq -e '.reason | test("日付入り")' <<< "$output"
  edit $'// seen 2026-12-06\nconst x = 1' '// seen 2026-12-06'
  jq -e '.reason | test("日付入り")' <<< "$output"
}

@test "does not take a date in code or a URL path for a comment date" {
  edit $'const r = a/b\nconst u = "https://x.com/1/2"' $'const r = a/b\nconst u = "https://x.com/1/2"'
  [ -z "$output" ]
}

@test "flags a trailing comment, not a URL" {
  edit 'const x = 1 // the count' 'const x = 1 // the count'
  jq -e '.reason | test("行末")' <<< "$output"
  edit 'const u = "https://example.com"' 'const u = "https://example.com"'
  [ -z "$output" ]
}

@test "skips directives, Markdown and a shebang" {
  edit $'// eslint-disable-next-line\n// @ts-expect-error\n// one\nconst x = 1' $'// eslint-disable-next-line\n// @ts-expect-error\n// one'
  [ -z "$output" ]
  F="$BATS_TEST_TMPDIR/a.md"
  edit $'# a\n# b\n# c' $'# a\n# b\n# c'
  [ -z "$output" ]
}

@test "reads hash comments in shell, and a whole created file" {
  F="$BATS_TEST_TMPDIR/a.sh"
  printf '#!/bin/bash\n# one\n# two\n# three\necho hi # say hi\n' > "$F"
  run bun "$HOOK" <<< "$(jq -nc --arg f "$F" --rawfile c "$F" '{tool_name:"Write",tool_input:{file_path:$f,content:$c},tool_response:{type:"create",filePath:$f,content:$c}}')"
  jq -e '(.reason | test("3行のコメント")) and (.reason | test("行末"))' <<< "$output"
}
