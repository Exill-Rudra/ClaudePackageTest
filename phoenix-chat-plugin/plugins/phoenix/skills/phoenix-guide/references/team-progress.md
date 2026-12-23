# Team progress: what is the team working on?

For "what's the team working on?", "what changed this week?", "where are we on …".

## Where the facts come from (best first)
- **GitHub** (read only): branches and pull requests with recent commits; for each, its Jira key (from the
  branch or title), dates, commit count, whether merged, and its business areas from the files it changed
  (`references/module-map.md`). Commit messages and logins aren't needed, and names are never repeated.
- **Jira only**: recently updated tickets, e.g. `project = <KEY> AND updated >= -7d ORDER BY updated DESC`
  (`references/jira.md`), by status ("marked Done in Jira", in progress, to do), key and title.
- **Otherwise** `references/activity.md`, written from git by the sync with the same facts and no names. Say if
  its `generated` date is old. If there's none of these, say GitHub and Jira aren't connected and how to
  connect them.

## Keeping it honest
- Name work by its ticket title, or key + area ("PHX-102 (couriers/DPD)"). Branch words only if they read as a
  feature and can't contain a person's name or initials. Unknown work: "unnamed work on <area>".
- Never who did it, how many people, or a hint of either, even if asked: "progress is shown per feature, not
  per person".
- Commits show work happening, not that it works: "merged" means joined into the shared branch, never done,
  finished or working; that takes a status check. No forecasts or deadlines.
- "Where are we on X?" with nothing found: "no branch for PHX-123 had recent commits", never "it doesn't
  exist".
A useful grouping: merged this week · in progress · quiet for 7+ days, with dates and commit counts. A
natural next step is offering a status check on one of them.
