#!/usr/bin/env bash
# Re-copies the phoenix-guide reference notes from the kit's .claude/ folder.
#
# Usage:
#   scripts/sync-from-kit.sh --repo <kit-repo> --ref <kit-ref>   # by hand: --repo .. --ref HEAD (kit-v0.1)
#   scripts/sync-from-kit.sh --checkout <path-to-checkout>       # CI (reads HEAD)
#
# It reads the kit ONLY through `git show <ref>:<path>`, never from working-tree files.
# It writes only into plugins/phoenix/skills/phoenix-guide/references/ and never
# touches SKILL.md, plugin.json or marketplace.json. The version bump is the
# workflow's job, because behaviour changes go through reviewed PRs.
# It is idempotent: when nothing differs it prints "no changes" and exits 0.
# references/SOURCE is the list of synced files; the workflow reads it too.
set -euo pipefail

usage() { sed -n '2,7p' "$0" >&2; exit 2; }

SRC_REPO="" REF=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo)     SRC_REPO="${2:?}"; shift 2 ;;
    --ref)      REF="${2:?}"; shift 2 ;;
    --checkout) SRC_REPO="${2:?}"; REF="HEAD"; shift 2 ;;
    -h|--help)  usage ;;
    *)          usage ;;
  esac
done
[ -n "$SRC_REPO" ] && [ -n "$REF" ] || usage

HERE="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$HERE/plugins/phoenix/skills/phoenix-guide/references"
mkdir -p "$DEST"

COMMIT="$(git -C "$SRC_REPO" rev-parse --verify --quiet "$REF^{commit}")" \
  || { echo "error: ref '$REF' not found in $SRC_REPO" >&2; exit 1; }

kit() { git -C "$SRC_REPO" show "$COMMIT:.claude/$1"; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 1. Byte-for-byte copies: "<file in references/>  <path under the kit's .claude/>".
#    Left out on purpose: api.md, permissions.md and code-map.md (developer-facing; they
#    describe the sign-in mechanism, which the product owner's chat does not need).
COPIES="
pricing.md     docs/modules/pricing.md
stock.md       docs/modules/stock.md
orders.md      docs/modules/orders.md
invoices.md    docs/modules/invoices.md
customers.md   docs/modules/customers.md
purchasing.md  docs/modules/purchasing.md
glossary.md    docs/glossary.md
lessons.md     docs/lessons.md
"
while read -r f path; do
  [ -n "$f" ] || continue
  kit "$path" > "$TMP/$f" || { echo "error: the kit has no .claude/$path at $COMMIT" >&2; exit 1; }
done <<< "$COPIES"

# 2. Handbook digest, derived mechanically from CLAUDE.md: the title and intro
#    (everything before the first "## " heading) plus the "## Phoenix traps"
#    section. Build, hooks and developer-workflow sections are left out.
#    The stamp is the kit's blob id for CLAUDE.md, so a kit commit that leaves
#    CLAUDE.md unchanged does not change the digest.
HB_BLOB="$(git -C "$SRC_REPO" rev-parse "$COMMIT:.claude/CLAUDE.md")"
HB_TEXT="$(kit CLAUDE.md)"
if ! printf '%s\n' "$HB_TEXT" | grep -qE '^## Phoenix traps( |$)'; then
  echo "error: the kit's CLAUDE.md has no '## Phoenix traps' section; digest not rebuilt" >&2
  exit 1
fi
{
  echo "<!-- Derived from the kit's .claude/CLAUDE.md (blob ${HB_BLOB:0:12}) by scripts/sync-from-kit.sh. Do not edit by hand. -->"
  echo "<!-- Chat-sized digest: intro + Phoenix traps only. Commit stamp: see SOURCE. -->"
  echo
  printf '%s\n' "$HB_TEXT" | awk '
    /^## / { intro_done = 1; in_traps = ($0 ~ /^## Phoenix traps( |$)/) }
    !intro_done || in_traps { print }
  '
} > "$TMP/handbook-digest.md"

# 3. Stamp file: where each reference came from, the date the kit last checked it
#    against the code (the note's own "verified-at:" line), and its sha256.
verified_date() {   # "verified-at: 5b26475 (14 Dec 2026, ...)" -> "14 Dec 2026"; none -> n/a
  local d
  d="$(sed -n '1,10{s/^verified-at:[^(]*(\([0-9]\{1,2\} [A-Z][a-z]\{2\} [0-9]\{4\}\).*/\1/p}' "$1" | head -1)"
  printf '%s' "${d:-n/a}" | tr ' ' '-'
}
{
  echo "# Source of each reference file. Written by scripts/sync-from-kit.sh; do not edit."
  echo "# kit-commit: $COMMIT"
  echo "# columns: file  kit-path  verified-at  sha256  how"
  while read -r f path; do
    [ -n "$f" ] || continue
    printf '%s  %s  %s  %s  %s\n' "$f" ".claude/$path" "$(verified_date "$TMP/$f")" \
      "$(sha256sum < "$TMP/$f" | cut -d' ' -f1)" byte-for-byte
  done <<< "$COPIES"
  printf '%s  %s  %s  %s  %s\n' handbook-digest.md .claude/CLAUDE.md n/a \
    "$(sha256sum < "$TMP/handbook-digest.md" | cut -d' ' -f1)" derived:intro+traps
} > "$TMP/SOURCE"

FILES="$(awk 'NF && $1 !~ /^#/ {print $1}' "$TMP/SOURCE")"

# A kit commit that changes none of these files is "no changes": SOURCE is compared
# without its kit-commit line, so unrelated kit commits don't bump the plugin.
changed=0
for f in $FILES; do
  cmp -s "$TMP/$f" "$DEST/$f" || changed=1
done
if [ -f "$DEST/SOURCE" ] && ! cmp -s <(grep -v '^# kit-commit:' "$TMP/SOURCE") <(grep -v '^# kit-commit:' "$DEST/SOURCE"); then
  changed=1
fi
if [ "$changed" -eq 0 ] && [ -f "$DEST/SOURCE" ]; then
  echo "no changes"
  exit 0
fi

# A file the previous SOURCE listed but this one doesn't is no longer synced: remove it.
if [ -f "$DEST/SOURCE" ]; then
  for old in $(awk 'NF && $1 !~ /^#/ {print $1}' "$DEST/SOURCE"); do
    printf '%s\n' $FILES | grep -qx -- "$old" || { rm -f "$DEST/$old"; echo "removed $old (no longer synced)"; }
  done
fi
for f in $FILES SOURCE; do
  cmp -s "$TMP/$f" "$DEST/$f" || cp "$TMP/$f" "$DEST/$f"
done

echo "updated references from kit ${COMMIT:0:9}"
