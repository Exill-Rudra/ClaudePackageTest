#!/usr/bin/env bash
# Builds dist/phoenix-guide.zip: the phoenix-guide skill folder, for uploading to one person's
# own seat (Claude > Settings > Capabilities > Skills) to test before the organisation plugin is set up.
#
# Usage: scripts/build-skill-zip.sh
#
# It packs the committed-or-not working copy of plugins/phoenix/skills/phoenix-guide/ as
# phoenix-guide/SKILL.md, phoenix-guide/references/... It refuses if SKILL.md's frontmatter is
# not valid or its description is over 1,024 characters, or if any file has secret-like text.
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
SKILL="$HERE/plugins/phoenix/skills/phoenix-guide"
OUT="$HERE/dist/phoenix-guide.zip"
mkdir -p "$HERE/dist"

# The same check the sync workflow runs, on the same files: the notes SOURCE lists. (The skill's own
# rule files mention "secrets" on purpose, so they are not scanned.)
mapfile -t synced < <(awk -v r="$SKILL/references" 'NF && $1 !~ /^#/ {print r "/" $1}' "$SKILL/references/SOURCE")
[ "${#synced[@]}" -gt 0 ] || { echo "refusing: references/SOURCE lists no files" >&2; exit 1; }
if grep -n -i -E 'password|secret|connectionstring|server=|data source=|api[_-]?key|BEGIN [A-Z ]*PRIVATE KEY' \
     -- "${synced[@]}"; then
  echo "refusing: secret-like text in the synced notes (lines above)" >&2; exit 1
fi

python3 - "$SKILL" "$OUT" <<'PY'
import pathlib, re, sys, zipfile
skill, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
text = (skill / "SKILL.md").read_text(encoding="utf-8")
m = re.match(r"^---\n(.*?)\n---\n", text, re.S)
if not m:
    sys.exit("refusing: SKILL.md has no frontmatter")
fields = dict(line.split(": ", 1) for line in m.group(1).splitlines() if ": " in line)
if fields.get("name") != "phoenix-guide":
    sys.exit("refusing: frontmatter name is not phoenix-guide")
if not 0 < len(fields.get("description", "")) <= 1024:
    sys.exit(f"refusing: description is {len(fields.get('description', ''))} characters (limit 1,024)")
files = sorted(p for p in skill.rglob("*") if p.is_file())
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for p in files:
        z.write(p, "phoenix-guide/" + p.relative_to(skill).as_posix())
print(f"wrote {out} ({len(files)} files; description {len(fields['description'])} chars)")
PY
