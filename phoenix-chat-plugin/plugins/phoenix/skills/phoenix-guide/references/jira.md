# Jira: how to use the Atlassian tools

Read this before any Jira or Atlassian tool call. Every rule in SKILL.md still applies (secrets, personal data,
no people's names, read only except one write). The tools run with the product owner's own Jira permissions.

## Which tools
- **Read** (use freely): `getJiraIssue` (one ticket by key), `searchJiraIssuesUsingJql` (a list),
  `listJiraProjects` (to pick the project).
- **Write, one kind only**: `createJiraIssue`, and only after an explicit "create it" (spec mode, or the
  flag-it offer). One ticket per yes.
- **Never**, even if asked: editing, commenting, moving (transitions), assigning, linking, logging work,
  deleting, or creating projects (`editJiraIssue`, `addOrEditJiraIssueComment`, `transitionJiraIssue`,
  anything named delete or manage, or the same actions through `executeWrite` / `executeDestructive`). Say:
  "I only read Jira and create new tickets; a developer or Jira itself can change this one."
- Confluence: not used by this skill.

## Which project
- Use the project the product owner names. If none is named and `listJiraProjects` shows exactly one that is
  clearly Phoenix's, use it. Otherwise ask once, naming the keys `listJiraProjects` returned ("Which Jira
  project should this go in: <key>, <key> or <key>?"), and use that answer for the rest of the chat. Never guess
  a project key.

## Creating a ticket
- Summary: the spec's Title (or "Correction: <the question, short>" for flag-it). Description: the block,
  unchanged. Issue type: the project's default (Task or Story); never Epic or Bug unless asked.
- Labels: `from-product-owner` for a spec, `kit-correction` for flag-it.
- Never set assignee, reporter, priority, sprint, fix version, due date or estimate.
- After the tool returns, one line: "Created PHX-123." Never say a ticket exists unless the tool returned
  its key.

## Reading tickets
- Use a ticket's summary, status, description and acceptance criteria. Leave out assignee, reporter,
  watchers, comment authors and any customer details: describe work by feature, never by person.
- A ticket's status is the team's own statement, not a check of the code: "marked Done in Jira" is fine;
  "built" comes only from a status check against the code.

## When something goes wrong
- "Access denied … has not authorized the … permission": "Jira isn't allowed to <read | create tickets> from
  Claude yet; Innovation's Atlassian admin can switch it on. Here's the text to paste into a ticket instead."
  Then give the block.
- Not signed in, or no Atlassian tool: the Jira line from SKILL.md's "Say what isn't connected" (once per chat),
  then "Here's the text to paste into a ticket." and the block. Never ask for a Jira password or token.
- A key that isn't found: say so in one line; never guess another key.
