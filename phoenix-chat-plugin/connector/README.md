# phoenix-code: read-only Phoenix code connector

Lets Claude (Desktop chat) read Phoenix code for the phoenix-guide skill, **limited by the connector
itself** to the approved folders. Without it, the only limit on a shared clone or repo is the skill's
wording, because hooks don't run in chat.

| What it does | How |
|---|---|
| Serves only the approved folders | The list is `plugins/phoenix/skills/phoenix-guide/references/approved-folders.md`, copied in at build time: one list for the skill and the connector. A `- not: path` line keeps a file or folder inside an approved one out of every tool (case ignored); the build refuses a `not:` line the server would ignore |
| Refuses config, key and secret files | `appsettings*.json`, `*.config`, `*.pubxml`, `.env*`, `*.pfx`, `*.pem`, `*.key`, `*.snk`, every `*.Designer.cs` (settings and report layouts can hold connection strings), `launchSettings.json`, and non-code files with secret-sounding names (`local.settings.json`, `credentials.json`, …), even inside an approved folder |
| Can't be walked out of | A path is checked by name before the disk is touched, then walked with no link or junction allowed anywhere on it. `..`, absolute paths, drive letters, hidden folders (`.git`), `bin`/`obj`, 8.3 short names, trailing dots or spaces and `:` streams are refused. An approved folder must be exactly where its name says. "Not found" and "not shared" get the same answer, so asking reveals nothing outside |
| Masks secrets (a backstop) | Connection-string values (SQL Server, Azure storage, Service Bus), quoted values of password/secret/credential names and key-like values of key/token names, `NetworkCredential(...)` arguments, JWTs, cloud keys, whole private-key blocks, and `password: x` in comments come back as `***`; lines over 10,000 characters are hidden. Searches run on the masked text, so a search can't find a secret's value |
| Reads only | 5 tools: `phoenix_info`, `list_files`, `search_code` (literal text), `find_symbol` (where a C# or SQL name is defined), `read_file` (400 lines a call). No write tools |
| Sends nothing anywhere | It answers only the local Claude app over stdio. It logs one line per call (tool, outcome, count) to Claude's MCP log; never contents or search text |

One file, `server/index.js`, Node standard library only: no packages to install or audit.

## Install on the Cloud PC (test phase)
1. From `phoenix-chat-plugin/`: `connector/build.sh` → `dist/phoenix-code.mcpb` (it runs the tests first).
2. Open `phoenix-code.mcpb` with Claude Desktop (double-click, or Settings > Extensions > install from file).
   Claude Desktop ships its own Node.js on Windows and Mac, so nothing else is installed.
3. When asked, pick the **Phoenix clone folder** (the one holding `PhoenixRepository`).
4. In a chat, ask "what Phoenix code can you see?": Claude should call `phoenix_info` and list the 9 folders.

If Claude Desktop won't install it, the organisation's settings may restrict extensions: ask an Owner.
Fallback with Node installed: add to `claude_desktop_config.json`
```json
{ "mcpServers": { "phoenix-code": { "command": "node", "args": [
  "C:\\path\\to\\connector\\server\\index.js", "--root", "C:\\path\\to\\Phoenix-ERP",
  "--folders", "C:\\path\\to\\phoenix-guide\\references\\approved-folders.md" ] } } }
```

## Change it
- Approved folders: change `approved-folders.md` (and the README list) in a reviewed PR, rebuild.
- Code: edit `server/index.js`, bump `VERSION` and `manifest.json` `version` together (the build checks),
  run `node --test connector/test/` (42 tests on a fake repo; no Phoenix code is used). The build refuses if
  fewer tests pass, if the manifest and server disagree, or if the list has a folder the server would ignore;
  it prints the sha256 of the packed `index.js`.
- Security review (22 Dec 2026): all findings fixed and tested except a check-then-read race, which needs
  write access to the clone (the tools can't write).

## Next: a hosted version for the product owner's phone (design only; needs Innovation)
A local extension works only on the computer that holds the clone. For phone and web, the same tools
would run as a **remote MCP connector hosted in Innovation's tenant** (decision 59):
- the same `index.js` tool code behind an HTTP transport, reading a clone the host keeps up to date
  (read-only deploy key, `git pull` on a timer);
- sign-in through Innovation's identity provider; only named people allowed; one log line per call;
- added once by an Owner as a custom connector; the product owner just signs in;
- gate: the hard-coded secrets are rotated first (decision 51), because masking is a backstop, not the control.
