# Jira: working with the Atlassian tools

The tools run with the product owner's own Jira permissions. Innovation's Atlassian admin decides which tool
groups are on.

## The tools
- **Read**: `getJiraIssue` (one ticket), `searchJiraIssuesUsingJql` (a list), `listJiraProjects`.
- **Create**: `createJiraIssue`, after a yes to creating that ticket.
- **Change** (`editJiraIssue`, `addOrEditJiraIssueComment`, `transitionJiraIssue`): only when the product
  owner asks for that change, after showing exactly what will change and getting a yes.
- **Delete**: never; anything destructive belongs in Jira itself.
- Confluence: not used by this skill.

## Which project
The one they name. If none is named and `listJiraProjects` shows one that is clearly Phoenix's, use it;
otherwise ask, naming the real keys, and remember the answer for the chat. Guessing a key creates tickets in
the wrong place.

## Creating a ticket
Summary: the spec's Title (or "Correction: <the question, short>" for flag-it). Description: the block,
unchanged. Issue type: the project's default unless they ask. Label `from-product-owner` for a spec,
`kit-correction` for flag-it: the developers filter on these. Leave people, priority, sprint and dates to the
team unless asked. Then give the key the tool returned; never claim a ticket exists without one.

## Reading tickets
Summary, status, description and ACs are what matter. Leave out assignee, reporter, watchers, comment authors
and customer details. A Jira status is the team's own statement: "marked Done in Jira" is accurate; "built"
needs a status check against the code.

## When something goes wrong
- "Access denied … has not authorized the … permission": that tool group is switched off; Innovation's
  Atlassian admin can switch it on. Offer the text to paste instead.
- Not signed in, or no Atlassian tool: say Jira isn't connected and how to connect it (SKILL.md, "What's
  connected"), and offer the text to paste. Never ask for a Jira password or token.
- A key that isn't found: say so; don't try other keys.
