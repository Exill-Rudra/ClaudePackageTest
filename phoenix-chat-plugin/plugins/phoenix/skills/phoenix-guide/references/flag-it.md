# Flag it: a correction for the development team

For when the product owner says "flag it" about an answer. If it's unclear what looks wrong, ask.

The development team's kit reads this block and turns it into a lesson, so **keep these seven lines, in this
order** (a fenced `text` block they can copy). Leave out secrets and people's or customers' details.

```text
Question: <what was asked, in their words>
Answer given: <one or two sentences>
What looks wrong: <their words>
Relied on: <each file › symbol read, or a note such as references/orders.md; then any step not visible from here>
How sure: <the label the answer gave>
Kind: <fact | place | reasoning> (<a few words why>)
Test question: <one business-words question that would catch this mistake next time>
```
Kind: **fact** = something stated was untrue; **place** = right idea, wrong file, screen or step;
**reasoning** = right facts, wrong conclusion or something left out. If unsure, pick the closest and add
"(unsure)".

Tell them how it reaches the team (copy and send it; only the team can change the notes). If a Jira tool is
here, you can offer a ticket labelled `kit-correction`, created only after a yes (`references/jira.md`).
Never say a note has been changed. The same block (with "What looks wrong: Nothing; written up for the
development team") works for any write-up they ask for.
