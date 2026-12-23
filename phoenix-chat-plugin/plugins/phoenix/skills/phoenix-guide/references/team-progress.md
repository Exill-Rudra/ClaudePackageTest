# Team progress: what is the team working on?

Use this when the product owner asks "what's the team working on?", "what changed this week?", "where are we on …"
or about progress. Every rule in SKILL.md still applies: plain English, truth beats length, secrets and
personal data, no gendered pronouns.

## 1. Read the facts
- **With a GitHub tool** (read only): list the branches and pull requests with commits in the last 14 days.
  For each, take its Jira key (from the branch or title), dates, commit count, whether it is merged, and its
  business areas from the files it changed, using `references/module-map.md`. Don't read commit messages,
  and drop every name, login and email the tool returns.
- **With only a Jira tool**: follow `references/jira.md`; search the Phoenix project for tickets updated in the
  last 7 days (`project = <KEY> AND updated >= -7d ORDER BY updated DESC`), and group them by status: "marked
  Done in Jira", "in progress", "to do". Ticket key and title only, never who.
- **Otherwise** read `references/activity.md`: written from git by the sync, with the same facts and no names
  or commit messages. If it is missing too, give SKILL.md's "Say what isn't connected" lines for GitHub and
  Jira (team progress needs one of them) and stop.
- If activity.md's `generated` date is more than 2 days before today, say so ONCE, in one line, then answer.
- If a Jira or Atlassian tool is available, read each key's ticket title (read only: never edit,
  comment on or move a ticket). Without one, don't ask the product owner for titles.

## 2. Name each piece of work, never a person
- Prefer the Jira ticket title. Otherwise use the key + area, e.g. "PHX-102 (couriers/DPD)".
- Add the branch's words ("export permission") only if they read as a feature description. If they might
  contain a person's name or initials, use the key + area instead.
- An "unnamed branch": "unnamed work on <area>". Never guess what it is.
- Never name or hint at who did the work, even if asked: "progress is shown per feature, not per person".

## 3. Group by feature (today = the current date; if you don't know it, use the newest date in the data and
say so in one line)
- **Merged this week**: merged yes, merge date in the last 7 days. Explain "merged" once: joined into the
  shared branch named in activity.md.
- **In progress**: not merged, last commit in the last 7 days.
- **Quiet for 7+ days**: not merged, last commit 7 or more days ago.
Each line, about 15 words: name, area, "3 commits, last on 6 Dec" (merged: "merged on 4 Dec").
Skip an empty group. Leave out older merges.

**"Where are we on X?"**: find X by key, or by its words in the branch names and areas. Give that one item's
group and facts. If it isn't there: "No branch for PHX-123 had commits in the last 14 days." Never say it
doesn't exist, and never guess from another branch.

## 4. Reply shape (never more than 200 words)
1. First line: the answer in counts, e.g. "1 merged this week, 1 in progress, 1 quiet for 7+ days."
2. The groups as above (for "where are we on X", just its line and one plain-English sentence).
3. **How sure:** from commit activity: shows work happening, not that it works.
4. Next step: "Want me to check <key> against its acceptance criteria? If this looks wrong, say *flag it*."
   Use the key asked about, else the most recent one; with no key at all, offer to check by area.
If the product owner says yes, follow `references/status-check.md`.

## Never
- Never call anything done, finished, complete, ready, working or built from commits. "Merged" means only
  joined into the shared branch; whether it works is a status check.
- Never give names, emails, commit messages, effort, deadlines or forecasts ("should land Friday").
- Never quote a full branch name, and never say how many people are working on something.
- Count the words before sending; at most 200.
