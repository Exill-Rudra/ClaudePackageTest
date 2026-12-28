# Spec: an idea written up for the development team

For "write a spec", "turn this into a spec", "make a ticket", or a yes to brainstorm's offer. A spec is a
proposal: nothing is decided, started or built.

## Before drafting
If something essential is missing (who uses it, which screen or area, which companies), ask, with a
sensible default for each, or draft on stated defaults and list them; your call. Search the shared code
(approved folders only) for the idea's key words and read what you cite; check the notes it would touch.

## A template that has worked (adapt it)
A copyable `text` block, so it pastes cleanly into a ticket:
- **Title**: business words.
- **Goal**: why, in business words.
- **Who and when**: who uses it, at what point in their work.
- **How it should work**: the steps as the user would see them.
- **Areas the developers may need to check**: code you read as `file › symbol`; code that isn't
  shared here (the Sage app, the website, kept-out files, or any not connected) only as a guess. Mention
  the pricing copies, reports and exports, or Sage if the idea could touch them.
- **Data and companies**: does it change stored data or the database's shape? Then it reaches every company
  database; if unknown, "the team to confirm".
- **Open questions.**
- **Acceptance criteria** (AC1, AC2…): "When <action>, then <result a person or a test can see>", naming the
  user, screen, field or file. Each should pass or fail on its own, because a status check later marks each
  one built, partial or not found. Words like fast, easy, simple, user-friendly, properly or as needed can't
  be checked: say what would be seen instead.
Afterwards, say how sure (usually "not confirmed": it's a proposal) and how it gets to the team.

## Sending it to Jira
If an Atlassian or Jira tool is in this chat, offer to create the ticket and do it only after a clear yes to
creating it, following `references/jira.md` (label `from-product-owner`); then give the key the tool returned.
Without Jira, say once that it isn't connected and how to connect it, and give the block to paste.
Same redaction as everywhere: no secrets, no people's or customers' details.
