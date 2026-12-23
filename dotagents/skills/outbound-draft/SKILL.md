---
name: outbound-draft
description: How to work out what a message the user sends to another person should say - who the recipient is, what the thread already holds, the one ask, what to leave out - before any wording. Use before drafting or replying to an email, text, DM, Telegram, Discord or Slack message to someone outside the session, before proposing a question to an outside party, or when the user runs /outbound-draft or says 返事の下書き, 返信を書いて, 〜に送って, 〜に聞いて. Wording rules are in prose; creating the Gmail draft is gmail-draft.
---

# Outbound draft

A draft carries only what the recipient needs to answer or act. The user's internal context is not the recipient's: the usual fault is writing in our own terms.

If the project has its own skill or notes for outside contacts (recipient files, words that never go out), load them first; they win on conflict.

1. **Recipient and thread.** Read the recent messages of the thread itself, not a summary of it (mail through `gog`, Telegram through `telegram-context`, Slack through `slack-context`): what they asked, what they promised, what they already know, and what the user's own last messages already said. Never repeat a thanks or a question already sent. With no thread to read, work from what the user gave and say so.
2. **The ask.** Write in one line, in the session's language, what is needed from them. One question per message unless the user asks for more; a status note leads to that question. Before asking a company about its product, check its public docs for the answer.
3. **The text.** Load the `prose` skill and write in the recipient's language, within the limits under Content.
4. **The strike.** Remove every word the recipient does not need for the ask: internal names, our reasons for wanting it, figures that don't bear on it.
5. **Hand-off.** Show the draft in the reply, led by one line saying where it goes. For Gmail, load `gmail-draft` and create the draft there. Never send.

## Content

- Facts only. Say what was observed or documented and let the recipient conclude. No diagnosis, assumed cause or opinion as the user's view unless the user asks to include their take: "so I assume the joint did not seal" → "water is still getting through around that connection".
- Write like a person, not a spec: "around 5:10 pm, Eastern Daylight Time (UTC-4)" → "around 5:10 pm Eastern Time (New York)".
- Keep it short. Don't explain what the recipient can read in an attachment, a forwarded message or a linked page; point to it ("see attached") and state the ask. No closing paragraph that repeats the request. More than three short paragraphs is a signal to cut.
- Match date and time precision to what the recipient needs: "Tuesday" when they already have the invite or proposed the time; the full date and time only when it is new information they must act on.
