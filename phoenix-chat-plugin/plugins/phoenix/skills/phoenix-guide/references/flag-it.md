# Flag it: correction for the development team

Use this when the user says "flag it". If the user hasn't said what looks wrong, ask that in one line
first and stop.
If Samuel says yes to "write this up for the development team", use the same block format (at most 120 words, same
redaction), with "What looks wrong" as "Nothing; written up for the development team".

The reply has exactly two parts. Nothing else: no headings, no recap, no extra offers.
1. **At most 2 lines to Samuel**, e.g. "Here's the correction for the development team. Copy the block and send it
   to the development team; only they can change the notes." If an Atlassian or Jira tool is available in this chat, the
   second line may offer to create a ticket labelled `kit-correction` with this text, with the same
   redaction; create it only after a yes.
2. **One copyable block** (a fenced `text` block) of **at most 120 words**, with these five lines:

```text
Question: <what was asked, in the user's words, with any secret or personal data left out>
Answer given: <one or two sentences>
What looks wrong: <the user's words, with any secret or personal data left out>
Relied on: <each file › symbol read, or a note such as references/orders.md; then any step that was not visible from here>
How sure: <the label the answer gave>
```

Never say a note has been changed: only a developer can change the notes.
