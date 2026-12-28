#!/usr/bin/env bash
# Builds dist/phoenix-code.mcpb, the Claude Desktop extension for the read-only Phoenix code connector.
#
# Usage: connector/build.sh            (from phoenix-chat-plugin/)
#
# It runs the tests first, copies the approved-folder list from the skill (one list for the skill and
# the connector), checks that the manifest's version and tool list match the server, and packs
# manifest.json + server/ into a zip with manifest.json at the root (the .mcpb format).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PLUGIN="$(cd "$HERE/.." && pwd)"
LIST="$PLUGIN/plugins/phoenix/skills/phoenix-guide/references/approved-folders.md"
OUT="$PLUGIN/dist/phoenix-code.mcpb"

# Tests must pass, and must actually run (a broken test file that runs nothing would also "pass").
MIN_TESTS=42
results="$(node --test "$HERE/test/" 2>&1)" || { echo "refusing: tests fail (run: node --test connector/test/)" >&2; exit 1; }
ran="$(printf '%s\n' "$results" | sed -n 's/^ℹ pass \([0-9]*\)$/\1/p')"
[ "${ran:-0}" -ge "$MIN_TESTS" ] || { echo "refusing: only ${ran:-0} tests passed (expected at least $MIN_TESTS)" >&2; exit 1; }

STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/server" "$PLUGIN/dist"
cp "$HERE/manifest.json" "$STAGE/manifest.json"
cp "$HERE/server/index.js" "$STAGE/server/index.js"
cp "$LIST" "$STAGE/server/approved-folders.md"

python3 - "$STAGE" "$OUT" <<'PY'
import json, pathlib, re, subprocess, sys, zipfile
stage, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
m = json.loads((stage / "manifest.json").read_text())
src = (stage / "server/index.js").read_text()
ver = re.search(r"const VERSION = '([^']+)'", src).group(1)
if m["version"] != ver:
    sys.exit(f"refusing: manifest version {m['version']} != server VERSION {ver}")
r = subprocess.run(["node", str(stage / "server/index.js"), "--folders", str(stage / "server/approved-folders.md")],
                   input='{"jsonrpc":"2.0","id":1,"method":"tools/list"}\n', capture_output=True, text=True, check=True)
served = sorted(t["name"] for t in json.loads(r.stdout)["result"]["tools"])
listed = sorted(t["name"] for t in m["tools"])
if served != listed:
    sys.exit(f"refusing: manifest tools {listed} != server tools {served}")
lines = (stage / "server/approved-folders.md").read_text().splitlines()
folders = [l[2:].strip() for l in lines if l.startswith("- ") and not re.match(r"(?i)- not:", l)]
kept_out = [re.sub(r"(?i)^- not:\s*", "", l).strip() for l in lines if re.match(r"(?i)- not:", l)]
if not folders:
    sys.exit("refusing: approved-folders.md lists no folders")
# Every listed folder must be one the server accepts (two levels or more, no odd segments): otherwise the
# skill would suggest a folder the connector silently ignores, or someone has widened the list too far.
probe = subprocess.run(["node", "-e", "const {readApprovedFolders}=require(process.argv[1]);console.log(JSON.stringify(readApprovedFolders(process.argv[2])))",
                        str(stage / "server/index.js"), str(stage / "server/approved-folders.md")], capture_output=True, text=True, check=True)
accepted = json.loads(probe.stdout.strip().splitlines()[-1])
if sorted(accepted) != sorted(f.replace("\\", "/").rstrip("/") for f in folders):
    sys.exit(f"refusing: the server would ignore {sorted(set(folders) - set(accepted))} (top-level or odd folder names)")
# A "not:" entry the server ignores would let that file through: refuse the build instead.
probe = subprocess.run(["node", "-e", "const {readNotShared}=require(process.argv[1]);console.log(JSON.stringify(readNotShared(process.argv[2])))",
                        str(stage / "server/index.js"), str(stage / "server/approved-folders.md")], capture_output=True, text=True, check=True)
kept = json.loads(probe.stdout.strip().splitlines()[-1])
if sorted(kept) != sorted(f.replace("\\", "/").rstrip("/") for f in kept_out):
    sys.exit(f"refusing: the server would ignore these not: entries {sorted(set(kept_out) - set(kept))}")
import hashlib
digest = hashlib.sha256((stage / "server/index.js").read_bytes()).hexdigest()
files = sorted(p for p in stage.rglob("*") if p.is_file())
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for p in files:
        z.write(p, p.relative_to(stage).as_posix())
print(f"wrote {out} (v{ver}; {len(files)} files; {len(served)} tools; {len(folders)} approved folders, {len(kept_out)} kept out)")
print(f"server/index.js sha256 {digest}")
PY
