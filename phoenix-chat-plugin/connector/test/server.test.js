// Tests for the phoenix-code connector. Run: node --test connector/test/
// They build a FAKE Phoenix-shaped repo in a temp folder; no real Phoenix code is used.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const SERVER = path.join(__dirname, '..', 'server', 'index.js');
const { mask } = require(SERVER);

// ---------- fixture ----------
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'phoenix-code-test-'));
const REPO = path.join(TMP, 'repo');
const OUTSIDE = path.join(TMP, 'outside');
const FOLDERS = path.join(TMP, 'approved-folders.md');
function put(rel, text, root = REPO) {
  const p = path.join(root, rel);
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p, text);
}
put('PhoenixRepository/BLL/OrdersBLL.cs', [
  'namespace Phoenix.BLL {',
  '  public class OrdersBLL {',
  '    public static decimal CalculateLineTotal(decimal price, int units) { return price * units; }',
  '    private async Task<int> SaveOrderAsync(Order o) { return 1; }',
  '    public string Status { get; set; }',
  '  }',
  '}',
  '',
].join('\n'));
put('PhoenixRepository/BLL/Secrets.cs', [
  'var c = "Data Source=prod-sql;Initial Catalog=Phoenix;User ID=sa;Password=Hunter2;";',
  'string apiKey = "abcd1234secretvalue";',
  'password = dto.Password;',
  'var server = new Server();',
  '-----BEGIN RSA PRIVATE KEY-----',
  'var k = "QWxhZGRpbjpvcGVuIHNlc2FtZQQWxhZGRpbjpvcGVuIHNlc2FtZQ==";',
  '',
].join('\n'));
put('PhoenixRepository/BLL/App.config', '<connectionStrings/>');
put('PhoenixRepository/BLL/APPSETTINGS.Production.JSON', '{}');
put('PhoenixRepository/BLL/web.CONFIG', '<x/>');
put('PhoenixRepository/BLL/notes.bin', Buffer.from([0x41, 0x00, 0x42]));
put('PhoenixRepository/BLL/Big.cs', Array.from({ length: 1000 }, (_, i) => `// line ${i + 1}`).join('\n'));
put('PhoenixRepository/BLL/bin/Debug/Generated.cs', 'class Generated {}');
put('PhoenixRepository/BLL/.hidden/Hidden.cs', 'class Hidden {}');
fs.writeFileSync(path.join(REPO, 'PhoenixRepository/BLL/Utf16.sql'), Buffer.concat([Buffer.from([0xff, 0xfe]), Buffer.from('CREATE PROCEDURE dbo.GetInvoiceTotals AS SELECT 1', 'utf16le')]));
fs.writeFileSync(path.join(REPO, 'PhoenixRepository/BLL/Huge.cs'), Buffer.alloc(4 * 1024 * 1024, 0x61));
put('PhoenixRepository/DAL/OrdersDAL.cs', 'public class OrdersDAL { }\n');
put('PhoenixRepository/DAL/KeptOut.cs', 'public class KeptOutDAL { }\n');
put('PhoenixRepository/DAL/Private/Seed.sql', 'CREATE PROCEDURE dbo.SeedPrivate AS SELECT 1\n');
put('PhoenixRepository/DAL/FrmOrders.Designer.cs', 'class FrmOrdersLayout { }\n');
put('PhoenixRepository/DAL/Properties/Settings.Designer.cs', 'class SettingsLayout { }\n');
put('PhoenixWin/Views/FrmOrders.cs', 'class FrmOrders { }\n');
put('Secret.cs', 'class TopLevel {}\n', OUTSIDE);
put('PhoenixRepository/BLL/appsettings.json', '{"ConnectionStrings":{"Db":"Server=prod;Password=Hunter2;"}}');
put('PhoenixRepository/BLL/local.settings.json', '{"Values":{}}');
put('PhoenixRepository/BLL/credentials.json', '{}');
put('PhoenixRepository/BLL/PasswordHelper.cs', 'public class PasswordHelper { }\n');
put('PhoenixRepository/BLL/Pem.cs', ['var k = @"-----BEGIN RSA PRIVATE KEY-----', 'MIIEpAIBAAKCAQEAsecretbase64body', '-----END RSA PRIVATE KEY-----";', 'var after = 1;', ''].join('\n'));
put('PhoenixRepository/BLL/LongLine.cs', 'public '.repeat(200000));
let linksMade = true;
try {
  fs.symlinkSync(path.join(OUTSIDE, 'Secret.cs'), path.join(REPO, 'PhoenixRepository/BLL/LinkOut.cs'));
  fs.symlinkSync(OUTSIDE, path.join(REPO, 'PhoenixRepository/BLL/LinkDir'), 'dir');
  fs.symlinkSync(OUTSIDE, path.join(REPO, 'PhoenixWin/DPD'), 'dir'); // an approved folder that points outside the clone
  fs.symlinkSync(path.join(REPO, 'PhoenixRepository/BLL/appsettings.json'), path.join(REPO, 'PhoenixRepository/BLL/innocent.cs'));
  fs.symlinkSync(path.join(REPO, 'PhoenixRepository/BLL/.hidden/Hidden.cs'), path.join(REPO, 'PhoenixRepository/BLL/h2.cs'));
  fs.symlinkSync(path.join(REPO, 'PhoenixWin/Views'), path.join(REPO, 'PhoenixRepository/Linked'), 'dir'); // approved name, other folder
} catch { linksMade = false; }
fs.mkdirSync(path.join(REPO, '.git'));
fs.writeFileSync(path.join(REPO, '.git', 'HEAD'), 'ref: refs/heads/Staging\n');
fs.mkdirSync(path.join(REPO, '.git', 'refs', 'heads'), { recursive: true });
fs.writeFileSync(path.join(REPO, '.git', 'refs', 'heads', 'Staging'), 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678\n');
fs.writeFileSync(FOLDERS, '# list\n- PhoenixRepository/BLL\n- PhoenixRepository/DAL\n- not: PhoenixRepository/DAL/KeptOut.cs\n- NOT:  phoenixrepository/DAL/Private/\n- not: ../outside\n- not: PhoenixRepository\n- PhoenixWin/DPD\n- PhoenixRepository/Linked\n- ../outside\n- .git\n- PhoenixWin\n');

test.after(() => fs.rmSync(TMP, { recursive: true, force: true }));

// ---------- helpers ----------
function run(messages, args = ['--root', REPO, '--folders', FOLDERS]) {
  const input = messages.map((m) => (typeof m === 'string' ? m : JSON.stringify(m))).join('\n') + '\n';
  const r = spawnSync(process.execPath, [SERVER, ...args], { input, encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
  const out = r.stdout.split('\n').filter(Boolean).map((l) => JSON.parse(l));
  return { out, stderr: r.stderr };
}
function call(name, args, serverArgs) {
  const { out, stderr } = run([{ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name, arguments: args } }], serverArgs);
  return { ...out[0].result, text: out[0].result.content[0].text, stderr };
}

// ---------- protocol ----------
test('initialize echoes a supported protocol version, else a default', () => {
  const { out } = run([
    { jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-03-26' } },
    { jsonrpc: '2.0', id: 2, method: 'initialize', params: { protocolVersion: '1999-01-01' } },
    { jsonrpc: '2.0', method: 'notifications/initialized' },
    { jsonrpc: '2.0', id: 3, method: 'ping' },
  ]);
  assert.equal(out.length, 3, 'a notification gets no reply');
  assert.equal(out[0].result.protocolVersion, '2025-03-26');
  assert.equal(out[1].result.protocolVersion, '2025-06-18');
  assert.deepEqual(out[0].result.capabilities, { tools: { listChanged: false } });
  assert.deepEqual(out[2].result, {});
});

test('every tool is marked read-only and there are no write tools', () => {
  const { out } = run([{ jsonrpc: '2.0', id: 1, method: 'tools/list' }]);
  const tools = out[0].result.tools;
  assert.deepEqual(tools.map((t) => t.name).sort(), ['find_symbol', 'list_files', 'phoenix_info', 'read_file', 'search_code']);
  for (const t of tools) {
    assert.equal(t.annotations.readOnlyHint, true, t.name);
    assert.equal(t.annotations.destructiveHint, false, t.name);
    assert.equal(t.inputSchema.type, 'object', t.name);
  }
});

test('unknown tool, unknown method and bad JSON get errors', () => {
  const { out } = run([
    { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'write_file', arguments: {} } },
    { jsonrpc: '2.0', id: 2, method: 'resources/list' },
    '{not json',
  ]);
  assert.equal(out[0].error.code, -32602);
  assert.equal(out[1].error.code, -32601);
  assert.equal(out[2].error.code, -32700);
});

// ---------- set-up ----------
test('phoenix_info shows the commit and only the approved folders that really are inside the clone', () => {
  const r = call('phoenix_info', {});
  assert.equal(r.isError, false);
  assert.match(r.text, /Staging @ a1b2c3d4e/);
  assert.match(r.text, /PhoenixRepository\/BLL: \d+ files/);
  assert.match(r.text, /PhoenixRepository\/DAL: 1 files/, 'kept-out and Designer files are not counted');
  assert.match(r.text, /and 2 files or folders inside them kept out/, 'only valid not: entries count');
  assert.doesNotMatch(r.text, /KeptOut|Private|- not:/, 'kept-out names are not listed');
  if (linksMade) assert.match(r.text, /PhoenixWin\/DPD: not found in this clone/, 'an approved folder linking outside is not served');
  assert.doesNotMatch(r.text, /\.\.\/outside|\.git:/, 'list entries with .. or a hidden folder are ignored');
});

test('without a Phoenix folder it explains the set-up and reads nothing', () => {
  const info = call('phoenix_info', {}, ['--folders', FOLDERS]);
  assert.match(info.text, /NOT READY: No Phoenix folder is set/);
  const read = call('read_file', { path: 'PhoenixRepository/BLL/OrdersBLL.cs' }, ['--folders', FOLDERS]);
  assert.equal(read.isError, true);
  assert.match(read.text, /No Phoenix folder is set/);
  const wrong = call('phoenix_info', {}, ['--root', OUTSIDE, '--folders', FOLDERS]);
  assert.match(wrong.text, /None of the approved folders exist/);
});

// ---------- path policy ----------
const REFUSED = [
  ['a screen outside the approved folders', 'PhoenixWin/Views/FrmOrders.cs', /not shared/],
  ['.. out of an approved folder', 'PhoenixRepository/BLL/../../PhoenixWin/Views/FrmOrders.cs', /not shared/],
  ['backslash ..', 'PhoenixRepository\\BLL\\..\\..\\PhoenixWin\\Views\\FrmOrders.cs', /not shared/],
  ['an absolute path', path.join(REPO, 'PhoenixRepository/BLL/OrdersBLL.cs'), /relative to the Phoenix folder/],
  ['a Windows drive path', 'C:/Phoenix/PhoenixRepository/BLL/OrdersBLL.cs', /relative to the Phoenix folder/],
  ['a UNC path', '//server/share/OrdersBLL.cs', /relative to the Phoenix folder/],
  ['the .git folder', '.git/HEAD', /not shared/],
  ['a hidden folder inside an approved one', 'PhoenixRepository/BLL/.hidden/Hidden.cs', /not shared/],
  ['App.config', 'PhoenixRepository/BLL/App.config', /never shared/],
  ['appsettings in capitals', 'PhoenixRepository/BLL/APPSETTINGS.Production.JSON', /never shared/],
  ['web.CONFIG', 'PhoenixRepository/BLL/web.CONFIG', /never shared/],
  ['a binary file type', 'PhoenixRepository/BLL/notes.bin', /Only code and text files/],
  ['a missing file', 'PhoenixRepository/BLL/Nope.cs', /Not found or not shared/],
  ['local.settings.json', 'PhoenixRepository/BLL/local.settings.json', /never shared/],
  ['credentials.json', 'PhoenixRepository/BLL/credentials.json', /never shared/],
  ['a Windows short name', 'PhoenixRepository/BLL/SETTIN~1.CS', /not shared/],
  ['a trailing dot', 'PhoenixRepository/BLL/OrdersBLL.cs.', /not shared/],
  ['a stream name', 'PhoenixRepository/BLL/OrdersBLL.cs:x', /not shared/],
  ['build output', 'PhoenixRepository/BLL/bin/Debug/Generated.cs', /not shared/],
  ['a folder given as a file', 'PhoenixRepository/BLL', /Not a file/],
  ['an empty path', '', /Give a path/],
];
for (const [what, p, re] of REFUSED) {
  test(`read_file refuses ${what}`, () => {
    const r = call('read_file', { path: p });
    assert.equal(r.isError, true, r.text);
    assert.match(r.text, re);
  });
}

test('read_file refuses a link that points outside the clone', { skip: !linksMade && 'symlinks not allowed here' }, () => {
  const r = call('read_file', { path: 'PhoenixRepository/BLL/LinkOut.cs' });
  assert.equal(r.isError, true);
  assert.match(r.text, /not shared/);
  const d = call('read_file', { path: 'PhoenixRepository/BLL/LinkDir/Secret.cs' });
  assert.equal(d.isError, true);
});

test('a link inside an approved folder cannot reach a config file or a hidden folder (review #1)', { skip: !linksMade && 'symlinks not allowed here' }, () => {
  for (const p of ['PhoenixRepository/BLL/innocent.cs', 'PhoenixRepository/BLL/h2.cs']) {
    const r = call('read_file', { path: p });
    assert.equal(r.isError, true, `${p}: ${r.text}`);
    assert.ok(!/ConnectionStrings|Hidden/.test(r.text), r.text);
  }
});

test('an approved folder that is a link to another folder is not served (review #5)', { skip: !linksMade && 'symlinks not allowed here' }, () => {
  assert.match(call('phoenix_info', {}).text, /PhoenixRepository\/Linked: not found in this clone/);
  assert.equal(call('read_file', { path: 'PhoenixRepository/Linked/FrmOrders.cs' }).isError, true);
  assert.equal(call('list_files', { folder: 'PhoenixRepository/Linked' }).isError, true);
});

test('the answer is the same whether a file outside exists or not (review #6)', () => {
  const a = call('read_file', { path: 'PhoenixWin/Views/FrmOrders.cs' }).text.replace('FrmOrders.cs', 'X');
  const b = call('read_file', { path: 'PhoenixWin/Views/Nope.cs' }).text.replace('Nope.cs', 'X');
  assert.equal(a, b);
});

test('a top-level folder in the list is ignored, and secret-named code files are still served', () => {
  assert.doesNotMatch(call('phoenix_info', {}).text, /^- PhoenixWin:/m);
  assert.equal(call('read_file', { path: 'PhoenixRepository/BLL/PasswordHelper.cs' }).isError, false);
});

test('find_symbol stays fast on a very long line (review #4)', () => {
  const t0 = Date.now();
  const r = call('find_symbol', { name: 'Nothing' });
  assert.equal(r.isError, false);
  assert.ok(Date.now() - t0 < 5000, `took ${Date.now() - t0} ms`);
});

test('listing and searching skip links, hidden folders, build output, config and binary files', () => {
  const r = call('list_files', { folder: 'PhoenixRepository/BLL' });
  assert.equal(r.isError, false);
  for (const bad of ['LinkOut', 'LinkDir', 'Hidden', 'Generated', 'App.config', 'APPSETTINGS', 'web.CONFIG', 'notes.bin']) {
    assert.ok(!r.text.includes(bad), `${bad} must not be listed`);
  }
  assert.match(r.text, /PhoenixRepository\/BLL\/OrdersBLL\.cs/);
  const s = call('search_code', { query: 'class' });
  assert.ok(!/TopLevel|Hidden|Generated|FrmOrders/.test(s.text), s.text);
  const outside = call('list_files', { folder: 'PhoenixWin/Views' });
  assert.equal(outside.isError, true);
});

test('"not:" entries keep a file or folder inside an approved one out of every tool', () => {
  const { readApprovedFolders, readNotShared } = require('../server/index.js');
  assert.ok(!readApprovedFolders(FOLDERS).some((f) => /not:/i.test(f)), 'a not: line is never an approved folder');
  assert.deepEqual(readNotShared(FOLDERS), ['PhoenixRepository/DAL/KeptOut.cs', 'phoenixrepository/DAL/Private'], 'top-level and .. entries are ignored');
  for (const p of ['PhoenixRepository/DAL/KeptOut.cs', 'PhoenixRepository/DAL/Private/Seed.sql']) {
    const r = call('read_file', { path: p });
    assert.equal(r.isError, true, p);
    assert.match(r.text, /not shared/, p);
  }
  assert.equal(call('list_files', { folder: 'PhoenixRepository/DAL/Private' }).isError, true);
  const l = call('list_files', { folder: 'PhoenixRepository/DAL' });
  assert.match(l.text, /OrdersDAL\.cs/);
  assert.ok(!/KeptOut|Seed\.sql|Designer/.test(l.text), l.text);
  const s = call('search_code', { query: 'class' });
  assert.ok(!/KeptOutDAL|FrmOrdersLayout|SettingsLayout/.test(s.text), s.text);
  assert.ok(!/Seed\.sql/.test(call('search_code', { query: 'SeedPrivate' }).text), 'search finds nothing in a kept-out folder');
  assert.ok(!/KeptOut\.cs/.test(call('find_symbol', { name: 'KeptOutDAL' }).text), 'find_symbol skips kept-out files');
});

test('every *.Designer.cs is refused, not only Settings.Designer.cs', () => {
  for (const p of ['PhoenixRepository/DAL/FrmOrders.Designer.cs', 'PhoenixRepository/DAL/Properties/Settings.Designer.cs']) {
    const r = call('read_file', { path: p });
    assert.equal(r.isError, true, p);
    assert.match(r.text, /never shared/, p);
  }
});

// ---------- reading ----------
test('read_file numbers lines, does not count the final newline, and pages at 400 lines', () => {
  const r = call('read_file', { path: 'PhoenixRepository/BLL/OrdersBLL.cs' });
  assert.match(r.text, /^PhoenixRepository\/BLL\/OrdersBLL\.cs \(lines 1-7 of 7\)/);
  assert.match(r.text, / {4}3 {2} {4}public static decimal CalculateLineTotal/);
  const big = call('read_file', { path: 'PhoenixRepository/BLL/Big.cs' });
  assert.match(big.text, /lines 1-400 of 1000/);
  assert.match(big.text, /600 more lines: read from line 401/);
  const page = call('read_file', { path: 'PhoenixRepository/BLL/Big.cs', start_line: 990, end_line: 2000 });
  assert.match(page.text, /lines 990-1000 of 1000/);
  const past = call('read_file', { path: 'PhoenixRepository/BLL/Big.cs', start_line: 5000 });
  assert.equal(past.isError, true);
});

test('UTF-16 files are read; files over 3 MB are refused', () => {
  const r = call('read_file', { path: 'PhoenixRepository/BLL/Utf16.sql' });
  assert.match(r.text, /CREATE PROCEDURE dbo\.GetInvoiceTotals/);
  const huge = call('read_file', { path: 'PhoenixRepository/BLL/Huge.cs' });
  assert.equal(huge.isError, true);
  assert.match(huge.text, /too large/);
});

test('find_symbol finds C# and SQL definitions, not uses, and rejects patterns', () => {
  assert.match(call('find_symbol', { name: 'OrdersBLL' }).text, /OrdersBLL\.cs:2:/);
  assert.match(call('find_symbol', { name: 'CalculateLineTotal' }).text, /OrdersBLL\.cs:3:/);
  assert.match(call('find_symbol', { name: 'SaveOrderAsync' }).text, /OrdersBLL\.cs:4:/);
  assert.match(call('find_symbol', { name: 'Status' }).text, /OrdersBLL\.cs:5:/);
  assert.match(call('find_symbol', { name: 'GetInvoiceTotals' }).text, /Utf16\.sql:1:/);
  assert.match(call('find_symbol', { name: 'FrmOrders' }).text, /No definition of FrmOrders/);
  assert.equal(call('find_symbol', { name: '.*' }).isError, true);
});

// ---------- secrets ----------
test('secret-like values are masked when read', () => {
  const r = call('read_file', { path: 'PhoenixRepository/BLL/Secrets.cs' });
  assert.ok(!/prod-sql|Hunter2|abcd1234secretvalue|QWxhZGRp/.test(r.text), r.text);
  assert.match(r.text, /Data Source=\*\*\*;Initial Catalog=\*\*\*;User ID=\*\*\*;Password=\*\*\*;/);
  assert.match(r.text, /apiKey = "\*\*\*"/);
  assert.match(r.text, /\[line hidden: private key\]/);
  const pem = call('read_file', { path: 'PhoenixRepository/BLL/Pem.cs', start_line: 2 });
  assert.ok(!pem.text.includes('secretbase64body'), 'a key body is hidden even when reading starts inside it');
  assert.match(pem.text, /var after = 1;/);
  assert.match(r.text, /password = dto\.Password;/, 'ordinary code is not masked');
  assert.match(r.text, /var server = new Server\(\);/, 'ordinary code is not masked');
  assert.match(r.text, /shown as \*\*\*/);
});

test('a search cannot find a hidden secret value', () => {
  for (const q of ['Hunter2', 'prod-sql', 'abcd1234secretvalue', 'QWxhZGRp']) {
    const r = call('search_code', { query: q });
    assert.match(r.text, /No hits/, `${q}: ${r.text}`);
  }
});

test('mask() hides the shapes the security review found (review #2)', () => {
  const leaks = [
    ['"Password=Hunter2;"', 'Hunter2'],
    ['var c = "Server=prod-sql;" +', 'prod-sql'],
    ['private string _smtpPassword = "Hunter2";', 'Hunter2'],
    ['const string JwtSecret = "Hunter2-jwt";', 'Hunter2'],
    ['var SigningKey = "k3yValue1234567";', 'k3yValue'],
    ['new NetworkCredential("user","Hunter2")', 'Hunter2'],
    ['password = "pa\'ss1234";', 'ss1234'],
    ['"DefaultEndpointsProtocol=https;AccountName=acct;AccountKey=Zm9vYmFy1234==;"', 'Zm9vYmFy'],
    ['"Endpoint=sb://x/;SharedAccessKeyName=root;SharedAccessKey=abc123def456="', 'abc123def456'],
    ['var t = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcDEF123";', 'eyJhbGci'],
    ['var a = "AKIAIOSFODNN7EXAMPLE";', 'AKIAIOSFODNN7'],
    ['// password: letmein', 'letmein'],
    ['"Password": "Hunter2"', 'Hunter2'],
    ['x'.repeat(20000), 'xxxx'],
  ];
  for (const [line, secret] of leaks) assert.ok(!mask(line).text.includes(secret), `leaked: ${line} -> ${mask(line).text}`);
  for (const code of ['password = dto.Password;', 'var server = new Server();', 'string statusKey = "ORDERSHIPPED";', 'new User(password: newPassword)']) {
    assert.equal(mask(code).masked, false, code);
  }
});

test('mask() unit cases', () => {
  assert.equal(mask('Server=tcp:x.db;Database=Phx;Uid=u;Pwd=p;').text, 'Server=***;Database=***;Uid=***;Pwd=***;');
  assert.equal(mask('client_secret: "s3cr3t-value"').text, 'client_secret: "***"');
  assert.equal(mask('if (user.Password == null) return;').masked, false);
  assert.equal(mask('decimal vat = total * rate;').masked, false);
});

// ---------- search ----------
test('search_code is literal, case-insensitive by default, and capped', () => {
  assert.match(call('search_code', { query: 'calculatelinetotal' }).text, /OrdersBLL\.cs:3:/);
  assert.match(call('search_code', { query: 'calculatelinetotal', case_sensitive: true }).text, /No hits/);
  assert.match(call('search_code', { query: '.*' }).text, /No hits/, 'not a regular expression');
  const capped = call('search_code', { query: 'line', max_results: 5 });
  assert.equal(capped.text.split('\n').filter((l) => /^PhoenixRepository/.test(l)).length, 5);
  assert.match(capped.text, /stopped at 5 hits/);
  assert.equal(call('search_code', { query: 'x'.repeat(201) }).isError, true);
  assert.equal(call('search_code', { query: 'OrdersDAL', folder: 'PhoenixWin/Views' }).isError, true);
});

test('the log has tool names and counts only, never contents or search text', () => {
  const r = call('search_code', { query: 'Hunter2' });
  assert.match(r.stderr, /\[phoenix-code\] .* search_code ok 0/);
  assert.ok(!r.stderr.includes('Hunter2'));
});
