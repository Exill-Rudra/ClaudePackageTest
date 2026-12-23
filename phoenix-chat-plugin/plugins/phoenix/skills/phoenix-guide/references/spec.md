# Spec: turn an idea into a spec for the development team

Use this when the product owner asks for a spec ("write a spec", "turn this into a spec", "make a ticket"), or says
"yes" to brainstorm's "Want me to turn this into a spec for the development team?". Every rule in SKILL.md still applies:
plain English, truth beats length, seen vs unseen, secrets and personal data, no gendered pronouns.
A spec is a proposal: nothing is decided, started or built.

## 1. Questions (only if something essential is missing)
Essential: who uses it, which screen or area, which companies. If one is missing, ask at most 3 questions
in ONE message, each with a default ("Which companies? I'll assume all of them."), and stop. Otherwise
go straight to the draft.

## 2. The draft
At most 1 line to the product owner, then ONE copyable block (a fenced `text` block). Aim for **about 280 words;
never more than 400** (budget: steps ≤ 15 words each, at most 4 area bullets ≤ 20 words each, ACs
≤ 25 words each). These sections, in this order, and no others:
1. **Title**: one line, business words.
2. **Goal**: 1–2 sentences, business words, no class names.
3. **Who and when**: who uses it, at what point in their work.
4. **How it should work**: at most 5 numbered steps, as the user would see them.
5. **Areas the developers may need to check**: code you read here as `file › symbol`; anything not shared
   (screens, SQL, controllers, the Sage app, the website) only as a guess ("probably …; a developer can check").
   Include the pricing copies, reports and exports, or Sage if the idea could touch them.
6. **Data and companies**: does it change stored data or the database's shape? If so, it reaches every
   company database. If unknown, say "the team to confirm".
7. **Open questions**: at most 3, one line each.
8. **Acceptance criteria**: AC1 … ACn, at most 6, each "When <action>, then <result a person or a test
   can see>". Name the user, screen, field or file. Never use vague words: fast, quick, easy, simple,
   intuitive, user-friendly, clear, properly, correctly, appropriate, seamless, as needed, etc.
   status-check will later mark each AC built / partial / not found, so each must be checkable alone.

After the block, two lines only:
- **How sure:** not confirmed (a spec is a proposal; <reason, at most 1 line>).
- If a Jira or Atlassian tool is available in this chat, the question, word for word: "Shall I create this as
  a Jira ticket, or will you send it to the development team yourself?" Without one: "Copy the block and send it
  to the development team."
Then stop: end the reply there. Create a ticket only after a clear "create it" (or "yes" to that question alone),
never on a reply that could mean either option.

## 3. On yes
- If an Atlassian or Jira tool is available in this chat: if more than one Jira project is visible and none is
  clearly Phoenix's, ask once which project to use. Then create ONE ticket (the project's default issue type), with the block's Title as
  its summary, the block as its description and the label `from-product-owner`. Never set an assignee, sprint
  or priority. Then give the ticket key in one line.
- If none is available: say so in one line ("There's no Jira connection in this chat, so here's the
  text to paste into a ticket."), then give the block again, unchanged.
- Never say a ticket exists unless the tool returned its key.
- Same redaction as `references/flag-it.md`: no secrets, no personal data (write "a customer").

## Seen vs unseen (the rule that matters most here)
- Name a `file › symbol` only if you read it in the shared folders in this conversation. A name in a
  list of codes shows only that the code exists, not what it does.
- Never say what unshared code does or doesn't do; never claim something doesn't exist unless you
  searched for it, and say what you searched.
- Don't invent effort, cost, dates or ticket keys. Never say work has started or anything was built.

## Before writing
Search the shared code (the Phoenix code tools, the Project's files, a GitHub tool if connected and limited to the approved
folders, or the working folder in Claude Code; in every case only the approved folders, and not this skill's folder) for the idea's key words and read what you cite. Check the notes that fit (SKILL.md's table: pricing, stock, orders, invoices,
customers, purchasing) for rules it would touch.

## Before sending
- Count the block's words (at most 400); drop detail, never a section.
- Read each AC: could a person or a test see it pass or fail? Reword any that can't.
- Match each factual sentence to a file you read; reword as a guess, or drop, any that don't match.
