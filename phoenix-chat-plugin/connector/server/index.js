#!/usr/bin/env node
// phoenix-code: a READ-ONLY MCP server that lets Claude read a local Phoenix clone, limited to the
// approved folders. No dependencies (Node's standard library only), so it can be reviewed in full.
//
//   node index.js --root <phoenix-clone> [--folders <approved-folders.md>]
//
// What it enforces (Claude's instructions are not relied on for these):
// - Only files inside the approved folders are listed, searched or read. A path is checked by name
//   BEFORE the disk is touched, and no link or junction is followed anywhere on it, so "..", absolute
//   paths, links and junctions can't escape, and asking can't reveal what exists outside.
// - An approved folder must be exactly where its name says (not a link to somewhere else).
// - Config, key and secret-sounding files are never served, even inside an approved folder.
// - Hidden folders (.git, .vs, ...), build output (bin, obj), short 8.3 names and other Windows
//   name tricks (trailing dot or space, ":" streams) are refused.
// - Secret-like values are masked in everything it returns (connection-string parts, quoted values of
//   password/secret/key/token names, credentials, JWTs, cloud keys, private-key blocks), and searches
//   run on the masked text, so a search can't find a secret's value. Masking is a backstop, not the
//   control: the control is which folders are approved.
// - There are no write tools. Nothing is sent anywhere: it only answers the local Claude app.
// It logs one line per call to stderr (tool, outcome, count), never file contents or search text.
'use strict';

const fs = require('fs');
const path = require('path');

const VERSION = '0.3.0';
const PROTOCOLS = ['2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05'];
const IS_WIN = process.platform === 'win32';

// ---------- settings ----------
function argValue(name) {
  const i = process.argv.indexOf(name);
  return i > 0 && i + 1 < process.argv.length ? process.argv[i + 1] : '';
}
const ROOT_ARG = argValue('--root');
const FOLDERS_FILE = argValue('--folders') || path.join(__dirname, 'approved-folders.md');

const LIMITS = {
  fileBytes: 3 * 1024 * 1024,   // larger files are not read or searched (1_DBObjects.sql is 2.2 MB)
  readLines: 400,               // lines per read_file call
  lineChars: 400,               // a longer line is cut in output
  hideLineChars: 10000,         // a line longer than this is hidden entirely (minified data, DoS)
  symbolLineChars: 2000,        // find_symbol skips longer lines
  searchHits: 50,
  searchHitsMax: 200,
  searchMillis: 10000,          // a search stops after this long and says so
  listFiles: 500,
  queryChars: 200,
  messageBytes: 4 * 1024 * 1024,
};
const TEXT_EXT = new Set(['.cs', '.sql', '.md', '.txt', '.json']);
const SKIP_DIRS = new Set(['bin', 'obj', 'node_modules', 'packages']);
const DENY_NAME = [
  /^appsettings.*\.json$/i, /\.config$/i, /\.pubxml(\.user)?$/i, /^\.env(\..*)?$/i, /\.pfx$/i, /\.p12$/i,
  /\.snk$/i, /\.pem$/i, /\.key$/i, /\.publishsettings$/i, /\.designer\.cs$/i, /^launchsettings\.json$/i,
  // Every *.Designer.cs: Settings.Designer.cs holds connection strings, and DevExpress report layouts carry their own.
];
// For non-code files only (a C# file named PasswordHelper.cs is code, and is masked instead).
const SENSITIVE_NAME = /(secret|credential|passw|connectionstring|connstr|serviceaccount|\.settings\.|^local\.settings|token|apikey|api[_-]key)/i;

function isDeniedName(name) {
  if (DENY_NAME.some((re) => re.test(name))) return true;
  return path.extname(name).toLowerCase() !== '.cs' && SENSITIVE_NAME.test(name);
}
// A path segment that is never served: hidden, build output, 8.3 short names, Windows name tricks.
function badSegment(s) {
  return s === '' || s === '.' || s === '..' || s.startsWith('.') || /~\d/.test(s) || /[:*?"<>|\u0000-\u001f]/.test(s)
    || /[. ]$/.test(s) || SKIP_DIRS.has(s.toLowerCase());
}
const same = (a, b) => (IS_WIN ? a.toLowerCase() === b.toLowerCase() : a === b);

// ---------- approved folders and root ----------
// "- Folder/Sub" approves a folder; "- not: Folder/Sub/File.cs" keeps a file or folder inside one out.
function readList(file, notShared) {
  let text;
  try { text = fs.readFileSync(file, 'utf8'); } catch { return []; }
  return text.split(/\r?\n/).map((l) => /^- (not:\s*)?(\S.*\S|\S)\s*$/i.exec(l)).filter((m) => m && Boolean(m[1]) === notShared)
    .map((m) => m[2].replace(/\\/g, '/').replace(/\/+$/, ''))
    // At least two levels (never a whole top-level folder), no odd segments, never absolute.
    .filter((f) => f.split('/').length >= 2 && !f.split('/').some(badSegment) && !path.isAbsolute(f) && !/^[a-zA-Z]:/.test(f));
}
function readApprovedFolders(file) { return readList(file, false); }
function readNotShared(file) { return readList(file, true); }

function setup() {
  const folders = readApprovedFolders(FOLDERS_FILE);
  const notShared = readNotShared(FOLDERS_FILE).map((f) => f.split('/'));
  const problems = [];
  let root = '';
  if (!ROOT_ARG) problems.push('No Phoenix folder is set. Set it in the extension settings (the folder of a Phoenix clone).');
  else {
    try { root = fs.realpathSync(ROOT_ARG); } catch { problems.push('The Phoenix folder set in the extension settings does not exist.'); }
  }
  if (!folders.length) problems.push('The approved-folder list is missing or empty.');
  const approved = [];
  if (root) {
    for (const rel of folders) {
      const expected = path.join(root, ...rel.split('/'));
      try {
        // Exactly where its name says: no link or junction anywhere on the way.
        if (same(fs.realpathSync(expected), expected) && fs.statSync(expected).isDirectory()) approved.push({ rel, real: expected });
      } catch { /* missing: reported by phoenix_info */ }
    }
    if (folders.length && !approved.length) problems.push('None of the approved folders exist in the Phoenix folder set in the extension settings. Is it a Phoenix clone?');
  }
  return { root, folders, approved, notShared, problems };
}

const CFG = setup();

// True when a path (as segments) is, or is inside, a "not:" entry of the list. Case is ignored on every
// system: keeping out one file too many is harmless, letting one through on a case slip is not.
function isKeptOut(parts) {
  return CFG.notShared.some((n) => parts.length >= n.length && n.every((s, i) => s.toLowerCase() === String(parts[i]).toLowerCase()));
}

// ---------- path policy ----------
class Refused extends Error {}

function notShared(clean) {
  return new Refused(`Not found or not shared with this chat: ${clean}. Only these folders are shared: ${CFG.approved.map((a) => a.rel).join(', ')}.`);
}

// Returns { real, rel } for an allowed existing path, or throws Refused. Checks the name first,
// then walks down from the approved folder with lstat, refusing any link on the way.
function resolveAllowed(input, { wantDir = false } = {}) {
  if (CFG.problems.length) throw new Refused(CFG.problems.join(' '));
  if (typeof input !== 'string' || !input.trim() || input.length > 1000) throw new Refused('Give a path inside one of the approved folders.');
  const clean = input.trim().replace(/\\/g, '/').replace(/^\.\//, '').replace(/\/+$/, '');
  if (path.isAbsolute(clean) || /^[a-zA-Z]:/.test(clean) || clean.startsWith('//')) throw new Refused('Use a path relative to the Phoenix folder, e.g. PhoenixRepository/BLL/OrdersBLL.cs.');
  const parts = clean.split('/');
  if (parts.some(badSegment)) throw notShared(clean);
  const base = CFG.approved.find((a) => {
    const ap = a.rel.split('/');
    return parts.length >= ap.length && ap.every((s, i) => same(s, parts[i]));
  });
  if (!base || isKeptOut(parts)) throw notShared(clean);
  if (!wantDir && isDeniedName(parts[parts.length - 1])) throw new Refused('Config, key and secret files are never shared with this chat.');
  let cur = base.real;
  for (const seg of parts.slice(base.rel.split('/').length)) {
    cur = path.join(cur, seg);
    let st;
    try { st = fs.lstatSync(cur); } catch { throw notShared(clean); }
    if (st.isSymbolicLink()) throw notShared(clean);
  }
  let real;
  try { real = fs.realpathSync(cur); } catch { throw notShared(clean); }
  if (!same(real, cur)) throw notShared(clean); // belt and braces: nothing on the path was redirected
  const st = fs.statSync(real);
  if (wantDir && !st.isDirectory()) throw new Refused(`Not a folder: ${clean}`);
  if (!wantDir && !st.isFile()) throw new Refused(`Not a file: ${clean}`);
  if (!wantDir && !TEXT_EXT.has(path.extname(real).toLowerCase())) throw new Refused(`Only code and text files are shared (${[...TEXT_EXT].join(' ')}).`);
  const rel = [base.rel, ...parts.slice(base.rel.split('/').length)].join('/');
  return { real, rel };
}

// Walks one approved folder (or a folder inside one). Never follows links; skips bad and denied entries.
function* walk(dirReal, dirRel) {
  let entries;
  try { entries = fs.readdirSync(dirReal, { withFileTypes: true }); } catch { return; }
  entries.sort((a, b) => a.name.localeCompare(b.name));
  for (const e of entries) {
    if (e.isSymbolicLink() || badSegment(e.name)) continue;
    const real = path.join(dirReal, e.name);
    const rel = `${dirRel}/${e.name}`;
    if (isKeptOut(rel.split('/'))) continue;
    if (e.isDirectory()) yield* walk(real, rel);
    else if (e.isFile() && !isDeniedName(e.name) && TEXT_EXT.has(path.extname(e.name).toLowerCase())) yield { real, rel };
  }
}

function scope(folder) {
  if (!folder) {
    if (CFG.problems.length) throw new Refused(CFG.problems.join(' '));
    return CFG.approved.map((a) => ({ real: a.real, rel: a.rel }));
  }
  return [resolveAllowed(folder, { wantDir: true })];
}

// ---------- reading and masking ----------
function readText(real) {
  const st = fs.statSync(real);
  if (st.size > LIMITS.fileBytes) return null;
  const buf = fs.readFileSync(real);
  let text;
  if (buf[0] === 0xff && buf[1] === 0xfe) text = buf.subarray(2).toString('utf16le');
  else if (buf[0] === 0xfe && buf[1] === 0xff) return null;
  else {
    if (buf.subarray(0, 8192).includes(0)) return null; // binary
    text = buf.toString('utf8').replace(/^﻿/, '');
  }
  const lines = text.split(/\r?\n/);
  if (lines.length > 1 && lines[lines.length - 1] === '') lines.pop(); // final newline is not a line
  return lines;
}

const LIT = String.raw`(?:"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*')`;
// key=value parts of connection strings (SQL Server, Azure storage and service bus).
const CONN_KEYS = String.raw`data source|server|address|addr|network address|initial catalog|database|user ?id|uid|password|pwd|accountname|accountkey|sharedaccesskeyname|sharedaccesskey|endpoint|defaultendpointsprotocol`;
const CONN_PAIR = new RegExp(String.raw`(?<![A-Za-z0-9_])(${CONN_KEYS})(\s*)=(?!=)(\s*)([^;"'\n]*)`, 'gi');
// Quoted values given to names that hold secrets: _smtpPassword = "x", JwtSecret: "x", ConnString = @"..."
const STRONG_NAME = new RegExp(String.raw`(?<![A-Za-z0-9_])([A-Za-z0-9_]*?(?:password|passwd|pwd|secret|credentials?|connectionstring|connstring|connstr))(["']?\]?\s*(?:==|=|:)\s*[@$]{0,2})(${LIT})`, 'gi');
// Quoted values given to names ending in key or token, when the value looks like a key (12+ chars, no spaces).
const WEAK_NAME = new RegExp(String.raw`(?<![A-Za-z0-9_])([A-Za-z0-9_]*?(?:key|token))(["']?\]?\s*(?:==|=|:)\s*[@$]{0,2})(${LIT})`, 'gi');
const CREDENTIAL_CALL = /\b(NetworkCredential|SqlCredential|Credentials?|AuthenticationHeaderValue|BasicAuth\w*)\s*\(([^)]*)\)/gi;
const LITERAL = new RegExp(LIT, 'g');
const UNQUOTED_COLON = /(?<![A-Za-z0-9_])((?:[A-Za-z0-9_]*?)(?:password|passwd|pwd|secret|api ?key|token))(\s*:\s*)([^\s"',;)]{3,})/gi;
const JWT = /\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]*/g;
const CLOUD_KEY = /\b(?:AKIA|ASIA)[0-9A-Z]{16}\b|\bAIza[0-9A-Za-z_-]{35}\b|\bgh[pousr]_[A-Za-z0-9]{30,}\b|\bxox[abpr]-[A-Za-z0-9-]{10,}/g;
const KEYLIKE = /(["'])([A-Za-z0-9+/=_.-]{24,})\1/g;

const STAR = (q) => `${q}***${q}`;
function maskLiteral(lit) { return STAR(lit[0]); }

// Masks one line (no cross-line state). Returns { text, masked }.
function maskLine(line) {
  if (line.length > LIMITS.hideLineChars) return { text: `[line hidden: over ${LIMITS.hideLineChars} characters]`, masked: true };
  if (/PRIVATE KEY/i.test(line)) return { text: '[line hidden: private key]', masked: true };
  let out = line;
  // Connection strings: mask a value when the pair is written without spaces (as in a connection string),
  // or when the line has 2+ pairs. A lone "password = x;" with spaces is ordinary code.
  const pairs = (out.match(CONN_PAIR) || []).length;
  out = out.replace(CONN_PAIR, (m, k, s1, s2, v) => ((pairs >= 2 || (!s1 && !s2)) && v.trim() ? `${k}${s1}=${s2}***` : m));
  out = out.replace(STRONG_NAME, (m, k, eq, lit) => (lit.length > 2 ? `${k}${eq}${maskLiteral(lit)}` : m));
  out = out.replace(WEAK_NAME, (m, k, eq, lit) => (lit.length >= 14 && !/\s/.test(lit) && /\d/.test(lit) && /[A-Za-z]/.test(lit) ? `${k}${eq}${maskLiteral(lit)}` : m));
  out = out.replace(CREDENTIAL_CALL, (m, fn, args) => `${fn}(${args.replace(LITERAL, maskLiteral)})`);
  // "password: x" unquoted: always masked in a comment; in code only when it doesn't look like a name
  // (new User(password: newPassword) is code).
  out = out.replace(UNQUOTED_COLON, (m, k, sep, v, at, whole) => {
    const inComment = /\/\/|--|\/\*|^\s*\*|#/.test(whole.slice(0, at));
    return !inComment && /^[A-Za-z_][A-Za-z0-9_.]*\)?$/.test(v) && !/\d/.test(v) ? m : `${k}${sep}***`;
  });
  out = out.replace(JWT, '***').replace(CLOUD_KEY, '***');
  out = out.replace(KEYLIKE, (m, q, v) => (/\d/.test(v) && /[A-Za-z]/.test(v) ? STAR(q) : m));
  return { text: out, masked: out !== line };
}

// Masks a whole file, hiding everything between BEGIN and END of a private key.
function maskLines(lines) {
  let inKey = false;
  return lines.map((l) => {
    if (/BEGIN [A-Z ]*PRIVATE KEY/i.test(l)) { inKey = !/END [A-Z ]*PRIVATE KEY/i.test(l); return { text: '[line hidden: private key]', masked: true }; }
    if (inKey) { if (/END [A-Z ]*PRIVATE KEY/i.test(l)) inKey = false; return { text: '[line hidden: private key]', masked: true }; }
    return maskLine(l);
  });
}
const mask = maskLine; // kept for tests and callers that mask one line

function cut(s) { return s.length > LIMITS.lineChars ? `${s.slice(0, LIMITS.lineChars)} …[cut]` : s; }

// ---------- tools ----------
function commitOf(root) {
  try {
    const gitPath = path.join(root, '.git');
    let gitDir = gitPath;
    if (fs.statSync(gitPath).isFile()) {
      const m = /^gitdir:\s*(.+)$/m.exec(fs.readFileSync(gitPath, 'utf8'));
      if (!m) return 'unknown';
      gitDir = path.resolve(root, m[1].trim());
    }
    const head = fs.readFileSync(path.join(gitDir, 'HEAD'), 'utf8').trim();
    if (!head.startsWith('ref:')) return `${head.slice(0, 9)} (detached)`;
    const ref = head.slice(4).trim();
    if (!/^refs\/[A-Za-z0-9._/-]+$/.test(ref) || ref.includes('..')) return 'unknown';
    let sha = '';
    try { sha = fs.readFileSync(path.join(gitDir, ref), 'utf8').trim(); } catch {
      try {
        const packed = fs.readFileSync(path.join(gitDir, 'packed-refs'), 'utf8');
        const m = packed.split('\n').find((l) => l.endsWith(` ${ref}`));
        if (m) sha = m.split(' ')[0];
      } catch { /* no packed refs */ }
    }
    return `${ref.replace(/^refs\/heads\//, '')}${/^[0-9a-f]{7,64}$/.test(sha) ? ` @ ${sha.slice(0, 9)}` : ''}`;
  } catch { return 'unknown (not a git clone)'; }
}

const TOOLS = {
  phoenix_info: {
    description: 'Start here. Says which Phoenix folders are shared with this chat (the approved folders only), the branch and commit of the local clone, and how many files each folder has. Use it before saying code is or is not shared.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
    run() {
      const lines = [];
      if (CFG.problems.length) lines.push(`NOT READY: ${CFG.problems.join(' ')}`, '');
      lines.push(`Phoenix clone: ${CFG.root ? commitOf(CFG.root) : 'not set'}`);
      lines.push('Shared (read only): only these approved folders. Config, key and secret files are never shared; secret-like values are shown as ***.');
      for (const rel of CFG.folders) {
        const a = CFG.approved.find((x) => x.rel === rel);
        if (!a) { lines.push(`- ${rel}: not found in this clone`); continue; }
        let n = 0; for (const _ of walk(a.real, a.rel)) n += 1; // eslint-disable-line no-unused-vars
        lines.push(`- ${rel}: ${n} files`);
      }
      lines.push(`Not shared: anything outside these folders, config files, layout (*.Designer.cs) files${CFG.notShared.length ? `, and ${CFG.notShared.length} files or folders inside them kept out because they hold secrets or personal data` : ''}.`);
      return { text: lines.join('\n'), count: CFG.approved.length };
    },
  },

  list_files: {
    description: 'Lists the code files in an approved folder (or a folder inside one), optionally only those whose path contains some text. Paths are relative to the Phoenix clone.',
    inputSchema: {
      type: 'object',
      properties: {
        folder: { type: 'string', description: 'e.g. PhoenixRepository/BLL. Omit for all approved folders.' },
        name_contains: { type: 'string', description: 'Optional, case-insensitive, e.g. Invoice' },
      },
      additionalProperties: false,
    },
    run({ folder, name_contains: nc } = {}) {
      const want = typeof nc === 'string' ? nc.toLowerCase() : '';
      const out = [];
      let more = false;
      for (const s of scope(folder)) {
        for (const f of walk(s.real, s.rel)) {
          if (want && !f.rel.toLowerCase().includes(want)) continue;
          if (out.length >= LIMITS.listFiles) { more = true; break; }
          out.push(f.rel);
        }
      }
      const tail = more ? `\n… more than ${LIMITS.listFiles}; narrow it with folder or name_contains.` : '';
      return { text: out.length ? out.join('\n') + tail : 'No matching files in the approved folders.', count: out.length };
    },
  },

  search_code: {
    description: 'Searches the approved folders for literal text (not a regular expression), case-insensitive by default. Returns path:line: text for each hit. Use the words a user would see as well as code names.',
    inputSchema: {
      type: 'object',
      properties: {
        query: { type: 'string', description: `Literal text, up to ${LIMITS.queryChars} characters` },
        folder: { type: 'string', description: 'Optional: limit to one approved folder or a folder inside one' },
        case_sensitive: { type: 'boolean' },
        max_results: { type: 'integer', minimum: 1, maximum: LIMITS.searchHitsMax },
      },
      required: ['query'],
      additionalProperties: false,
    },
    run({ query, folder, case_sensitive: cs, max_results: max } = {}) {
      if (typeof query !== 'string' || !query.trim()) throw new Refused('Give some text to search for.');
      if (query.length > LIMITS.queryChars) throw new Refused(`Keep the search under ${LIMITS.queryChars} characters.`);
      const limit = Math.min(Math.max(Number.isInteger(max) ? max : LIMITS.searchHits, 1), LIMITS.searchHitsMax);
      const needle = cs ? query : query.toLowerCase();
      const deadline = Date.now() + LIMITS.searchMillis;
      const hits = [];
      let files = 0; let more = false; let masked = false; let timedOut = false;
      outer:
      for (const s of scope(folder)) {
        for (const f of walk(s.real, s.rel)) {
          if (Date.now() > deadline) { timedOut = true; break outer; }
          const lines = readText(f.real);
          if (!lines) continue;
          files += 1;
          const m = maskLines(lines);
          for (let i = 0; i < m.length; i += 1) {
            const hay = cs ? m[i].text : m[i].text.toLowerCase();
            if (!hay.includes(needle)) continue;
            if (hits.length >= limit) { more = true; break outer; }
            masked = masked || m[i].masked;
            hits.push(`${f.rel}:${i + 1}: ${cut(m[i].text.trim())}`);
          }
        }
      }
      const where = folder ? `in ${folder}` : 'in the approved folders';
      let text = hits.length ? hits.join('\n') : `No hits for "${query}" ${where} (${files} files searched).`;
      if (more) text += `\n… stopped at ${limit} hits; narrow the search or raise max_results.`;
      if (timedOut) text += `\n… stopped after ${LIMITS.searchMillis / 1000} s (${files} files searched); narrow it with folder.`;
      if (masked) text += '\n(Some secret-like values are shown as ***.)';
      return { text, count: hits.length };
    },
  },

  find_symbol: {
    description: 'Finds where a C# class, interface, enum, method or property, or a SQL procedure, function, trigger, view or table, is DEFINED in the approved folders (not every use: use search_code for that).',
    inputSchema: {
      type: 'object',
      properties: { name: { type: 'string', description: 'An exact name, e.g. OrdersBLL or CalculateOrderDetailsColumns' } },
      required: ['name'],
      additionalProperties: false,
    },
    run({ name } = {}) {
      if (typeof name !== 'string' || !/^[A-Za-z_][A-Za-z0-9_]{0,127}$/.test(name)) throw new Refused('Give one name: letters, digits and _ only.');
      const MOD = '(?:public|private|protected|internal|static|async|override|virtual|abstract|sealed|partial|new|extern|unsafe|readonly)';
      const defs = [
        new RegExp(`\\b(?:class|interface|enum|record|struct)\\s+${name}\\b`),
        new RegExp(`^\\s*(?:\\[[^\\]]*\\]\\s*)*${MOD}(?:\\s+${MOD})*\\s+[\\w<>\\[\\],.?]+(?:\\s*<[^>]*>)?\\s+${name}\\s*(?:<[^>]*>)?\\s*\\(`),
        new RegExp(`^\\s*(?:public|private|protected|internal)(?:\\s+(?:static|override|virtual|new))*\\s+[\\w<>\\[\\],.?]+\\s+${name}\\s*(?:\\{|=>)`),
        new RegExp(`\\bCREATE\\s+(?:OR\\s+ALTER\\s+)?(?:PROC|PROCEDURE|FUNCTION|TRIGGER|VIEW|TABLE)\\s+(?:\\[?\\w+\\]?\\.)?\\[?${name}\\]?(?![\\w])`, 'i'),
      ];
      const deadline = Date.now() + LIMITS.searchMillis;
      const hits = [];
      let timedOut = false;
      outer:
      for (const s of scope()) {
        for (const f of walk(s.real, s.rel)) {
          if (Date.now() > deadline) { timedOut = true; break outer; }
          const lines = readText(f.real);
          if (!lines) continue;
          for (let i = 0; i < lines.length && hits.length < LIMITS.searchHits; i += 1) {
            if (lines[i].length > LIMITS.symbolLineChars || !lines[i].includes(name)) continue;
            if (defs.some((re) => re.test(lines[i]))) hits.push(`${f.rel}:${i + 1}: ${cut(maskLines([lines[i]])[0].text.trim())}`);
          }
        }
      }
      let text = hits.length ? hits.join('\n') : `No definition of ${name} in the approved folders. It may be defined in code that is not shared (screens, SQL scripts, API controllers); try search_code for its uses.`;
      if (timedOut) text += `\n… stopped after ${LIMITS.searchMillis / 1000} s; the list may be incomplete.`;
      return { text, count: hits.length };
    },
  },

  read_file: {
    description: `Reads lines of one code file in the approved folders, with line numbers (at most ${LIMITS.readLines} lines per call; ask for the next range to go on). Config, key and secret files are refused; secret-like values are shown as ***.`,
    inputSchema: {
      type: 'object',
      properties: {
        path: { type: 'string', description: 'Relative to the Phoenix clone, e.g. PhoenixRepository/BLL/OrdersBLL.cs' },
        start_line: { type: 'integer', minimum: 1 },
        end_line: { type: 'integer', minimum: 1 },
      },
      required: ['path'],
      additionalProperties: false,
    },
    run({ path: p, start_line: a, end_line: b } = {}) {
      const { real, rel } = resolveAllowed(p);
      const lines = readText(real);
      if (!lines) throw new Refused(`${rel} is too large (over ${LIMITS.fileBytes / 1024 / 1024} MB) or not a text file.`);
      const start = Math.max(Number.isInteger(a) ? a : 1, 1);
      if (start > lines.length) throw new Refused(`${rel} has only ${lines.length} lines.`);
      const end = Math.min(Number.isInteger(b) ? b : start + LIMITS.readLines - 1, start + LIMITS.readLines - 1, lines.length);
      if (end < start) throw new Refused('end_line must not be before start_line.');
      const m = maskLines(lines); // whole file, so a private-key block that starts above the range stays hidden
      let masked = false;
      const body = [];
      for (let i = start; i <= end; i += 1) {
        masked = masked || m[i - 1].masked;
        body.push(`${String(i).padStart(5)}  ${cut(m[i - 1].text)}`);
      }
      let text = `${rel} (lines ${start}-${end} of ${lines.length})\n${body.join('\n')}`;
      if (end < lines.length) text += `\n… ${lines.length - end} more lines: read from line ${end + 1}.`;
      if (masked) text += '\n(Some secret-like values are shown as ***.)';
      return { text, count: end - start + 1 };
    },
  },
};

// ---------- MCP over stdio (newline-delimited JSON-RPC 2.0) ----------
function log(tool, outcome, count) {
  process.stderr.write(`[phoenix-code] ${new Date().toISOString()} ${tool} ${outcome}${count === undefined ? '' : ` ${count}`}\n`);
}

function handle(msg) {
  if (!msg || typeof msg !== 'object') return { jsonrpc: '2.0', id: null, error: { code: -32600, message: 'Invalid request' } };
  const { id, method, params } = msg;
  const isRequest = id !== undefined && id !== null;
  const reply = (result) => (isRequest ? { jsonrpc: '2.0', id, result } : null);
  const fail = (code, message) => (isRequest ? { jsonrpc: '2.0', id, error: { code, message } } : null);

  switch (method) {
    case 'initialize': {
      const asked = params && params.protocolVersion;
      return reply({
        protocolVersion: PROTOCOLS.includes(asked) ? asked : PROTOCOLS[1],
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: 'phoenix-code', version: VERSION },
        instructions: 'Read-only access to the approved folders of a local Phoenix ERP clone. Call phoenix_info first. Anything outside the approved folders, and every config file, is refused by design.',
      });
    }
    case 'ping': return reply({});
    case 'tools/list':
      return reply({
        tools: Object.entries(TOOLS).map(([name, t]) => ({
          name,
          description: t.description,
          inputSchema: t.inputSchema,
          annotations: { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false },
        })),
      });
    case 'tools/call': {
      const name = params && params.name;
      const tool = typeof name === 'string' && Object.prototype.hasOwnProperty.call(TOOLS, name) ? TOOLS[name] : null;
      if (!tool) return fail(-32602, `Unknown tool: ${String(name).slice(0, 60)}`);
      const args = params && params.arguments && typeof params.arguments === 'object' ? params.arguments : {};
      try {
        const { text, count } = tool.run(args);
        log(name, 'ok', count);
        return reply({ content: [{ type: 'text', text }], isError: false });
      } catch (e) {
        const refused = e instanceof Refused;
        log(name, refused ? 'refused' : 'error');
        return reply({ content: [{ type: 'text', text: refused ? e.message : 'The Phoenix connector hit an internal error; nothing was read.' }], isError: true });
      }
    }
    default:
      if (typeof method === 'string' && method.startsWith('notifications/')) return null;
      return fail(-32601, `Method not found: ${String(method).slice(0, 60)}`);
  }
}

function send(obj) { if (obj) process.stdout.write(`${JSON.stringify(obj)}\n`); }

if (require.main === module) {
  let buf = '';
  process.stdin.setEncoding('utf8');
  process.stdin.on('data', (chunk) => {
    buf += chunk;
    let nl;
    while ((nl = buf.indexOf('\n')) >= 0) {
      const line = buf.slice(0, nl).trim();
      buf = buf.slice(nl + 1);
      if (!line) continue;
      let msg;
      try { msg = JSON.parse(line); } catch { send({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error' } }); continue; }
      if (Array.isArray(msg)) { const out = msg.map(handle).filter(Boolean); if (out.length) send(out); } else send(handle(msg));
    }
    if (buf.length > LIMITS.messageBytes) { buf = ''; send({ jsonrpc: '2.0', id: null, error: { code: -32600, message: 'Message too large' } }); }
  });
  process.stdin.on('end', () => process.exit(0));
  log('start', CFG.problems.length ? 'not-ready' : `ready ${CFG.approved.length}/${CFG.folders.length} folders`);
}

module.exports = { handle, mask, maskLine, maskLines, resolveAllowed, readApprovedFolders, readNotShared, isDeniedName, badSegment, Refused, CFG, LIMITS };
