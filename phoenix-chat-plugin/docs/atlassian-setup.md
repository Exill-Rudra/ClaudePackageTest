# Jira in the product owner's Claude chat: set-up

For Innovation's Atlassian admin and Claude Owner. About 10 minutes in all; the product owner only signs in once.
Menu names are from Atlassian's and Claude's documentation (checked 23 Dec 2026); they may differ slightly on
screen.

## What it does
The phoenix plugin includes Atlassian's official connector (`https://mcp.atlassian.com/v2/mcp`). With it,
Claude can, using the product owner's own Jira account and permissions:
- read a ticket and its acceptance criteria ("has PHX-123 been built?");
- list tickets that changed this week ("what's the team working on?");
- create a new ticket, only after the product owner says yes to creating it (a spec, or a correction to the
  developers' notes), labelled `from-product-owner` or `kit-correction`;
- change an existing ticket (edit, comment, move) only when the product owner asks for that change, after
  showing exactly what will change and getting a yes.

The skill never deletes tickets, and the admin settings below make deleting and project changes impossible,
whatever the skill says. To allow reading only, leave Write off.

## 1. Atlassian admin (Atlassian Administration)
1. Open **Atlassian Administration**, pick the organisation, then **Connectors > Atlassian MCP server**.
2. **Domains**: keep **Allow Atlassian supported domains** on. That list includes `claude.ai` and
   `claude.com`. (If it is off, add `claude.ai` with **Add domain**.)
3. **Permissions** tab, then **Edit details**:
   - Jira: **Read** on, **Search** on, **Write** on (Write is needed to create tickets; leave it off to
     allow reading only, and the skill will hand over text to paste instead).
   - Confluence: off (the skill doesn't use it).
   - Delete and manage (project admin) tools stay **off** (their default).
4. **Authentication**: leave the API-token option **off**, so everyone signs in with their own account.
5. Optional: two labels in the Phoenix Jira project, `from-product-owner` and `kit-correction`, so the team
   can filter what came from chat.

## 2. Claude Owner (Claude organisation settings)
When the phoenix plugin is added to the organisation (see the plugin README), the Atlassian connector
comes with it and appears on the plugin's **Connectors** tab. On Team and Enterprise plans, an Owner adds
the connector for the organisation; members then connect with their own account.

## 3. The product owner (one sign-in)
Claude > the phoenix plugin > **Connectors** > Atlassian > **Connect**, sign in to Atlassian and pick the
Innovation site. That's all: it then works on the web, in Claude Desktop and on the phone.

## Check it (5 minutes, with a test project if possible)
1. "What Jira projects can you see?" → a list of keys.
2. "Has <a real ticket key> been built?" → reads the ticket; no names of people in the reply.
3. "Write a spec for <small idea>", then "create it" → one ticket with the label `from-product-owner`,
   no assignee or priority.
4. "Close <that ticket>" → Claude shows the change and closes it only after a yes. "Delete it" → declines.

## Turning it off
Atlassian admin: turn **Write** off (reading still works) or remove the domain. Claude: the product owner
disconnects on the plugin's Connectors tab. Neither affects the rest of the plugin.
