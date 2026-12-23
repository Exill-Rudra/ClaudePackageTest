# Flag it: correction for the development team

Use this when the user says "flag it". If the user hasn't said what looks wrong, ask that in one line
first and stop.
If the product owner says yes to "write this up for the development team", use the same block format (same
redaction), with "What looks wrong" as "Nothing; written up for the development team" and no Kind or
Test question line. The same Jira offer applies.

The reply has exactly two parts. Nothing else: no headings, no recap, and no offer other than the Jira one below.
1. **At most 2 lines to the product owner**, e.g. "Here's the correction for the development team. Copy the block and send it
   to the development team; only they can change the notes." If an Atlassian or Jira tool is available in this chat, the
   second line may offer to create a ticket labelled `kit-correction` with this text, with the same
   redaction; create it only after a yes, following `references/jira.md`.
2. **One copyable block** (a fenced `text` block) of **at most 150 words**, with these seven lines. The last
   two match the developers' lesson format, so their kit-update skill can check it and keep it as a lesson:

```text
Question: <what was asked, in the user's words, with any secret or personal data left out>
Answer given: <one or two sentences>
What looks wrong: <the user's words, with any secret or personal data left out>
Relied on: <each file › symbol read, or a note such as references/orders.md; then any step that was not visible from here>
How sure: <the label the answer gave>
Kind: <fact | place | reasoning> (<a few words why>)
Test question: <one question that would catch this mistake next time>
```

Kind: **fact** = a note or the answer states something untrue; **place** = right idea, wrong file, screen
or step; **reasoning** = right facts, wrong conclusion or something left out. If unsure, pick the one
that best fits the user's words and add "(unsure)". The test question uses business words, no code names.

Never say a note has been changed: only a developer can change the notes.
