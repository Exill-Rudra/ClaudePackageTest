"""Secret rules for the Evaluation A snapshot: scan and redact.

Patterns only, no values. Every rule replaces the CONTENT of a quoted string
literal (or a value with a fixed token format), never an identifier or code.
Replacement text: ***REDACTED***.

Handles UTF-8/ASCII and UTF-16 (BOM) text. Binary blobs are skipped.

CLI (all output is counts only; file names go to --private-report only):
  python3 -I -B secret_rules.py scan-tree    <dir>  [--private-report FILE]
  python3 -I -B secret_rules.py scan-history <repo> [--private-report FILE]
  python3 -I -B secret_rules.py shapes       <repo>   (calibration: rule id + masked shape, no values, no paths)
Exit code: 0 = no hits, 3 = hits found.
"""
import re
import subprocess
import sys
from collections import Counter

MARK = "***REDACTED***"
NOT_DONE = r"(?!\*\*\*REDACTED\*\*\*)"
SECRET_WORD = r"(?:password|passwd|pwd|secret|apikey|api_key|accesskey|access_key|clientsecret|client_secret|token|connectionstring|connstr)"
CONN_KEY = r"(?:data\s+source|server|initial\s+catalog|database|user\s+id|uid|password|pwd|accountkey|sharedaccesskey)"

# Each rule: (id, regex, index of the group that holds the literal value)
RULES = [
    # R1: a whole string literal that is a connection string (key=...; inside one literal).
    ("R1-connstring-dq", re.compile(r'(")' + NOT_DONE + r'([^"\r\n]*?\b' + CONN_KEY + r'\s*=[^"\r\n]*;[^"\r\n]*)(")', re.I), 2),
    ("R1-connstring-sq", re.compile(r"(')" + NOT_DONE + r"([^'\r\n]*?\b" + CONN_KEY + r"\s*=[^'\r\n]*;[^'\r\n]*)(')", re.I), 2),
    # R2: a quoted literal (no spaces, >= 6 chars) assigned/passed to a secret-named identifier.
    ("R2-named-literal-dq", re.compile(r'(\b(?!publickeytoken\b)[A-Za-z_]*' + SECRET_WORD + r'[A-Za-z0-9_]*\s*(?:=|:|,)\s*[@$]*")' + NOT_DONE + r'([^"\s]{6,})(")', re.I), 2),
    ("R2-named-literal-sq", re.compile(r"(\b(?!publickeytoken\b)[A-Za-z_]*" + SECRET_WORD + r"[A-Za-z0-9_]*\s*(?:=|:|,)\s*N?')" + NOT_DONE + r"([^'\s]{6,})(')", re.I), 2),
    # R3: JSON style "somePassword": "value".
    ("R3-json-literal", re.compile(r'("[^"\r\n]*' + SECRET_WORD + r'[^"\r\n]*"\s*:\s*")' + NOT_DONE + r'([^"\s]{6,})(")', re.I), 2),
    # R5: key=value inside a string literal or URL (preceded by ? & " ' or ;), ONLY when the key is a secret
    # word (SECRET_WORD) or a connection-string key (CONN_KEY). Generic key=value (SQL, query params, format
    # strings) is never touched.
    ("R5-param-in-literal", re.compile(r"([?&\"';]\s*(?!publickeytoken\b)(?:[A-Za-z_]*" + SECRET_WORD + r"[A-Za-z0-9_]*|" + CONN_KEY + r")=)" + NOT_DONE + r"([^&\"'\s;<>]{6,})()", re.I), 2),
    # R4: fixed token formats (the match is the value).
    ("R4-jwt", re.compile(r"()(eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})()"), 2),
    ("R4-aws-key", re.compile(r"()(AKIA[0-9A-Z]{16})()"), 2),
    ("R4-private-key", re.compile(r"()(-----BEGIN [A-Z ]*PRIVATE KEY-----)()"), 2),
    ("R4-vendor-token", re.compile(r"()((?:ghp|gho|ghs|github_pat)_[A-Za-z0-9_]{20,}|xox[abpr]-[A-Za-z0-9-]{10,}|sk_live_[A-Za-z0-9]{16,})()"), 2),
]


def decode(data: bytes):
    """Return (text, encoding) or (None, None) for binary."""
    if data.startswith(b"\xff\xfe"):
        return data[2:].decode("utf-16-le", errors="replace"), "utf-16-le-bom"
    if data.startswith(b"\xfe\xff"):
        return data[2:].decode("utf-16-be", errors="replace"), "utf-16-be-bom"
    if b"\x00" in data[:8000]:
        return None, None
    try:
        return data.decode("utf-8"), "utf-8"
    except UnicodeDecodeError:
        return data.decode("latin-1"), "latin-1"


def encode(text: str, enc: str, original: bytes) -> bytes:
    if enc == "utf-16-le-bom":
        return b"\xff\xfe" + text.encode("utf-16-le")
    if enc == "utf-16-be-bom":
        return b"\xfe\xff" + text.encode("utf-16-be")
    if enc == "utf-8" and original.startswith(b"\xef\xbb\xbf"):
        return text.encode("utf-8")  # BOM is part of the decoded text already
    return text.encode(enc)


# Cheap pre-filter: a rule can only match on a line containing one of these keywords (lowercase literals).
KEYWORDS = ("password", "passwd", "pwd", "secret", "apikey", "api_key", "accesskey", "access_key", "token",
            "connectionstring", "connstr", "data source", "server", "initial catalog", "database", "user id",
            "uid", "accountkey", "sharedaccesskey", "eyj", "akia", "private key", "ghp_", "gho_", "ghs_",
            "github_pat_", "xox", "sk_live_")


def _has_keyword(text):
    low = text.lower()
    return any(k in low for k in KEYWORDS), low


def _candidate_spans(text, low=None):
    """(start, end) of each distinct line that contains a keyword. Lines end at \\n."""
    if low is None:
        low = text.lower()
    starts = set()
    for k in KEYWORDS:
        i = low.find(k)
        while i != -1:
            starts.add(low.rfind("\n", 0, i) + 1)
            j = low.find("\n", i)
            i = low.find(k, j) if j != -1 else -1
    for a in sorted(starts):
        b = low.find("\n", a)
        yield a, (len(text) if b == -1 else b)


def scan_text(text):
    hits = []
    ok, low = _has_keyword(text)
    if not ok:
        return hits
    for a, b in _candidate_spans(text, low):
        line = text[a:b]
        for rid, rx, g in RULES:
            for m in rx.finditer(line):
                hits.append((rid, m))
    return hits


def redact_bytes(data: bytes):
    """Return (new_bytes, replacements). Unchanged bytes if nothing to do."""
    text, enc = decode(data)
    if text is None:
        return data, 0
    ok, low = _has_keyword(text)
    if not ok:
        return data, 0
    total, out, pos = 0, [], 0
    for a, b in _candidate_spans(text, low):
        line = text[a:b]
        for rid, rx, g in RULES:
            line, n = rx.subn(lambda m: m.group(1) + MARK + m.group(3), line)
            total += n
        out.append(text[pos:a]); out.append(line); pos = b
    if total == 0:
        return data, 0
    out.append(text[pos:])
    return encode("".join(out), enc, data), total


def _shape(rid, m):
    v = m.group(2)
    if rid.startswith("R1"):
        keys = sorted({re.sub(r"\s+", " ", k.lower()) for k in re.findall(CONN_KEY + r"(?=\s*=)", v, re.I)})
        return f"{rid}: literal len={len(v)} keys={','.join(keys)}"
    if rid.startswith("R5"):
        return f"{rid}: name={m.group(1)[1:].strip().rstrip('=')[-40:]} value len={len(v)}"
    if rid.startswith(("R2", "R3")):
        ident = re.split(r"\s*[=:,]", m.group(1).strip().strip('"'))[0][-40:]
        return f"{rid}: name={ident} value len={len(v)}"
    return f"{rid}: value len={len(v)}"


def _git(repo, *args, data=None):
    return subprocess.run(["git", "-C", repo, *args], input=data, capture_output=True, check=True).stdout


def iter_history_blobs(repo):
    """Yield (blob_sha, path, bytes) for every blob reachable from any ref (first path seen)."""
    objs = _git(repo, "rev-list", "--objects", "--all").decode("utf-8", "replace").splitlines()
    paths = {}
    for line in objs:
        sha, _, path = line.partition(" ")
        if path and sha not in paths:
            paths[sha] = path
    shas = list(paths)
    if not shas:
        return
    types = _git(repo, "cat-file", "--batch-check=%(objectname) %(objecttype)", data="\n".join(shas).encode()).decode().split("\n")
    blobs = [t.split()[0] for t in types if t.endswith(" blob")]
    p = subprocess.Popen(["git", "-C", repo, "cat-file", "--batch"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    try:
        for sha in blobs:
            p.stdin.write((sha + "\n").encode()); p.stdin.flush()
            header = p.stdout.readline().split()
            size = int(header[2])
            data = p.stdout.read(size); p.stdout.read(1)
            yield sha, paths[sha], data
    finally:
        p.stdin.close(); p.wait()


def iter_tree(d):
    import os
    for root, dirs, files in os.walk(d):
        dirs[:] = [x for x in dirs if x != ".git"]
        for f in files:
            fp = os.path.join(root, f)
            try:
                with open(fp, "rb") as fh:
                    yield os.path.relpath(fp, d), fh.read()
            except OSError:
                continue


def main(argv):
    mode, target = argv[1], argv[2]
    report = None
    if "--private-report" in argv:
        report = argv[argv.index("--private-report") + 1]
    per_rule, files, lines = Counter(), set(), []
    if mode == "scan-tree":
        source = ((p, d) for p, d in iter_tree(target))
    elif mode in ("scan-history", "shapes"):
        source = ((p, d) for _, p, d in iter_history_blobs(target))
    else:
        print("unknown mode"); return 2
    shapes = Counter()
    for path, data in source:
        text, enc = decode(data)
        if text is None:
            continue
        for rid, m in scan_text(text):
            per_rule[rid] += 1
            files.add(path)
            if mode == "shapes":
                shapes[_shape(rid, m)] += 1
            if report:
                lines.append(f"| `{path}` | {rid} |")
    total = sum(per_rule.values())
    print(f"hits={total} files={len(files)} " + " ".join(f"{k}={v}" for k, v in sorted(per_rule.items())))
    if mode == "shapes":
        for s, n in sorted(shapes.items()):
            print(f"  {n:4d}  {s}")
    if report:
        with open(report, "a", encoding="utf-8") as fh:
            fh.write(f"\n### {mode} — {total} hits in {len(files)} files\n\n| File | Rule |\n|---|---|\n")
            for l in sorted(set(lines)):
                fh.write(l + "\n")
    return 3 if total else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
