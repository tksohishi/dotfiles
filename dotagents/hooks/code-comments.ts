// PostToolUse(Write|Edit), Claude only: flags comment blocks over BLOCK_MAX lines, dates in comments and trailing
// comments among the lines an edit added (structuredPatch, or the whole file on a create).
const BLOCK_MAX = 2
const SLASH = /\.(ts|tsx|mts|cts|js|jsx|mjs|cjs|rs|sol|go|swift|kt|java|c|h|cc|cpp|hpp|m|mm|scala|dart|zig)$/
const HASH = /\.(sh|bash|zsh|py|rb|pl)$/

const input = await new Response(Bun.stdin.stream()).json().catch(() => ({}))
const file: string = input.tool_input?.file_path ?? ''
const slash = SLASH.test(file), hash = HASH.test(file)
if (!slash && !hash) process.exit(0)

const res = input.tool_response ?? {}
let added: string[]
if (res.type === 'create') added = String(res.content ?? input.tool_input?.content ?? '').split('\n')
else if (Array.isArray(res.structuredPatch)) added = res.structuredPatch.flatMap((h: any) => h.lines ?? []).filter((l: string) => l.startsWith('+')).map((l: string) => l.slice(1))
else {
  const old = new Set(String(input.tool_input?.old_string ?? '').split('\n'))
  added = String(input.tool_input?.new_string ?? input.tool_input?.content ?? '').split('\n').filter((l) => !old.has(l))
}
if (!added.length) process.exit(0)

const directive = /^\s*(#!|\/\/\s*(eslint|@ts-|prettier-|biome-|go:|nolint|SPDX)|#\s*(shellcheck|noqa|type:|pylint|SPDX|-\*-))/
const isComment = (l: string) => !directive.test(l) && (slash ? /^\s*(\/\/|\/\*|\*\/?(\s|$))/.test(l) : /^\s*#/.test(l))
const trailing = (l: string) => !isComment(l) && /\S/.test(l) && (slash ? /[^\s:'"`]\s+\/\/\s/.test(l) && !/^\s*\/\//.test(l) : /\S\s+#\s/.test(l))
const dated = /(^|[^0-9/.])(1[0-2]|0?[1-9])\/([12][0-9]|3[01]|0?[1-9])([^0-9/]|$)|\b20[0-9]{2}-[01][0-9]-[0-3][0-9]\b/

const addedSet = new Set(added.filter(isComment))
const problems: string[] = []
for (const l of added) {
  if (isComment(l) && dated.test(l)) problems.push(`日付入りのコメント: ${l.trim()}`)
  if (trailing(l)) problems.push(`行末のコメント: ${l.trim()}`)
}
let lines: string[] = []
try { lines = (await Bun.file(file).text()).split('\n') } catch {}
for (let i = 0; i < lines.length;) {
  if (!isComment(lines[i]!)) { i++; continue }
  let j = i
  while (j < lines.length && isComment(lines[j]!)) j++
  if (j - i > BLOCK_MAX && lines.slice(i, j).some((l) => addedSet.has(l))) problems.push(`${j - i}行のコメント（${i + 1}〜${j}行目）: ${lines[i]!.trim().slice(0, 60)}…`)
  i = j
}
if (!problems.length) process.exit(0)

const reason = `code-comments: この編集で足したコメントを直す。\n${problems.map((p) => `- ${p}`).join('\n')}\nコメントはコードで表せない制約だけを、1か所${BLOCK_MAX}行以内で書く。 処理の言い直しは消す。 出来事、測った値、日付は docs かコミット本文に移す。 行末のコメントは前の行に移すか消す。 この編集で触れていないコメントはそのままにする。`
console.log(JSON.stringify({ decision: 'block', reason }))
