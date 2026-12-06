// Stop and PreToolUse(AskUserQuestion) hook (Claude only), for text the user reads on a turn they wrote in Japanese
// (AGENTS.md Interaction, Language).
// Stop: block a final reply written in English; the turn goes on until its last reply is in Japanese. Only the turn's
// last message is judged; the updates before it may be English. A draft for an outside party (a Telegram, Discord or
// mail reply) is written in a blockquote and is not counted, so a reply that is only the draft may be English; so is
// the same draft repeated without its quote marks in the next turn, for a user who asked for it ready to paste, a
// plain-text draft led by a Japanese line naming where it goes, and, in the turn after a draft, a revision following
// any Japanese line.
// A rewrite after this hook's block (stop_hook_active) is judged too: on 12/06 an English rewrite passed unchecked. The
// blocks this hook made since the turn began are counted from the transcript, and past BLOCKS_MAX the reply goes through.
// AskUserQuestion: the question carries only the point to decide; the problem and the choice go in the reply before
// it. PreToolUse denies a question whose own text is too long, and one whose lead-in (the assistant text written since
// the last tool result or typed message) is in English on a Japanese turn. The lead-in is written to the transcript a
// second or two before the tool call, but not always: with none found the question is denied once, and the retry reads
// the lead-in the first message wrote.
import { transcriptTail } from './lib/transcript-tail.ts'
const input = await new Response(Bun.stdin.stream()).json().catch(() => ({}))
const event = input.hook_event_name
const asking = event === 'PreToolUse' && input.tool_name === 'AskUserQuestion'
const deny = (reason: string) => {
  console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: reason } }))
  process.exit(0)
}
if (asking) {
  const long = (input.tool_input?.questions ?? []).map((q: any) => String(q.question ?? '')).filter((q: string) => q.length > 60)
  if (long.length) deny(`reply-language: 質問文が長い（${long.map((q: string) => q.length).join('、')}字、上限60字）。 経緯や理由は質問の前の本文に移し、質問には決めることだけを書いて質問し直す。`)
}
if (!input.transcript_path || (event !== 'Stop' && !asking)) process.exit(0)

const strip = (t: string) => t.replace(/^>.*$/gm, '').replace(/```[\s\S]*?```/g, '').replace(/`[^`\n]*`/g, '').replace(/https?:\S+|file:\S+/g, '').replace(/0x[0-9a-fA-F]+/g, '')
const count = (t: string) => {
  const s = strip(t)
  return { ja: (s.match(/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/gu) ?? []).length, latin: (s.match(/[A-Za-z]/g) ?? []).length }
}
const JA_SHARE_MIN = 0.1
// fewer letters than this and the share swings on a single word
const LETTERS_MIN = 20

const english = (t: string) => { const { ja, latin } = count(t); return ja + latin >= LETTERS_MIN && ja / (ja + latin) < JA_SHARE_MIN }
// a turn the user wrote in English is answered in English; so is a Japanese turn that asks for English outright
const englishAsk = (typed: string) => (!count(typed).ja && (typed.match(/[A-Za-z]{2,}/g) ?? []).length >= 3)
  || /英語で|英語だけ|英語のみ|英語の?[1一]文|英文|英訳|英語に(して|訳)|in English|English only|into English/i.test(typed)

// each earlier turn's final reply, for the streak: the last assistant text before the next typed message
let typed = '', turnLast = '', leadIn = '', blocks = 0
const finals: string[] = []
for (const line of (await transcriptTail(input.transcript_path)).split('\n')) {
  if (!line) continue
  let e: any
  try { e = JSON.parse(line) } catch { continue }
  const content = e.message?.content
  // this hook's own denial of a question is no tool result of the turn's work: the lead-in before it still leads the retry
  const denial = Array.isArray(content) && content.some((c: any) => c.type === 'tool_result' && JSON.stringify(c.content ?? '').includes('reply-language:'))
  if (e.type === 'user' && !denial) leadIn = ''
  if (e.type === 'user' &&(typeof content === 'string' || (Array.isArray(content) && !content.some((c: any) => c.type === 'tool_result')))) {
    const text = typeof content === 'string' ? content : content.map((c: any) => c.text ?? '').join(' ')
    // a Stop hook's block is written as a user message too, but the turn goes on
    if (/^Stop hook feedback:/.test(text)) { if (text.includes('reply-language:')) blocks++ } else blocks = 0
    // a peer session's message, a background task notice, a slash command's echo and output, and the summary that
    // continues a compacted session all start a turn too, but their language is not the user's
    if (!e.isMeta && !/^\s*(<task-notification>|<cross-session-message|Another Claude session sent a message|<local-command-|<command-name>|<command-message>|This session is being continued from a previous conversation)/.test(text)) typed = text
    if (turnLast) finals.push(turnLast)
    turnLast = ''
  }
  if (e.type === 'assistant' && Array.isArray(content)) for (const c of content) if (c.type === 'text' && c.text) { turnLast = c.text; leadIn += `${c.text}\n` }
}
if (asking) {
  if (englishAsk(typed)) process.exit(0)
  // the text of the message that carries the question is written to the transcript after the hook runs (12/02: an
  // English lead-in written 4 s before the call was not there yet), so a question with no lead-in read is denied once;
  // the retry, sent in a message of its own, reads the lead-in the first message wrote
  if (!leadIn) deny('reply-language: 質問の前の本文がまだ読めない。 本文（日本語）はそのまま、質問だけを次のメッセージで出し直す。')
  if (english(leadIn)) deny('reply-language: 質問の前の本文が英語。 問題、選択肢とその得失、決めることを日本語で書き直してから質問し直す。')
  process.exit(0)
}

// the previous turn's blockquoted draft, handed back without its quote marks on the user's ask, is still the draft
const drafts = new Set((finals.at(-1) ?? '').split('\n').filter((l) => l.startsWith('>')).map((l) => l.replace(/^>\s?/, '').trim()).filter(Boolean))
const reply = typeof input.last_assistant_message === 'string' ? input.last_assistant_message : ''
// a plain-text draft (Telegram mangles a pasted quote) follows a Japanese line naming where it goes; the lines with no
// Japanese after that line are the draft
const lead = /(Telegram|Discord|Slack|メール|mail|DM|ツイート|返信)[\s\S]*(送る|貼る|貼り付け|文面|下書き|ドラフト|返信文)/i
const hasJa = (l: string) => count(l).ja > 0
const prev = (finals.at(-1) ?? '').split('\n')
const leadDraft = prev.some((l, i) => hasJa(l) && lead.test(l) && prev.slice(i + 1).some((m) => m.trim() && !hasJa(m)))
// after a turn that held a draft, the English lines after any Japanese line are the draft's revision
const revising = drafts.size > 0 || leadDraft
let inDraft = false
const last = reply.split('\n').filter((l) => {
  if (drafts.has(l.trim())) return false
  if (hasJa(l)) { inDraft = revising || lead.test(l); return true }
  return !inDraft
}).join('\n')
const BLOCKS_MAX = 2
if (!last || englishAsk(typed) || !english(last) || blocks >= BLOCKS_MAX) process.exit(0)
let streak = 1
for (let i = finals.length - 1; i >= 0 && english(finals[i]!); i--) streak++
const again = blocks ? '日本語で書き直せと止めたのに、書き直しもまた英語。 ' : ''
const reason = `reply-language: ${again}この返答は英語${streak > 1 ? `（${streak}返答連続）` : ''}。 ターンを終える前に、同じ内容を日本語で書き直す（結果、確かめていないこと、聞くこと）。 英語のままでよいのはコード、識別子、ログの引用だけ。`
console.log(JSON.stringify({ decision: 'block', reason, systemMessage: 'reply-language: 英語の返答、日本語で書き直します' }))
