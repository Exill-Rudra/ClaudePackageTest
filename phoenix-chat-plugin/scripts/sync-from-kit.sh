#!/usr/bin/env bash
# Re-copies the phoenix-guide reference notes from the kit's .claude/ folder.
#
# Usage:
#   scripts/sync-from-kit.sh --repo <path-to-phoenix-clone> --ref <kit-ref>   # by hand, today
#   scripts/sync-from-kit.sh --checkout <path-to-checkout>                     # CI (reads HEAD)
#
# It reads the kit ONLY through `git show <ref>:<path>`, never from working-tree files.
# It writes only into plugins/phoenix/skills/phoenix-guide/references/ and never
# touches SKILL.md, plugin.json or marketplace.json. The version bump is the
# workflow's job, because behaviour changes go through reviewed PRs.
# It is idempotent: when nothing differs it prints "no changes" and exits 0.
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
SHORT="${COMMIT:0:9}"

kit() { git -C "$SRC_REPO" show "$COMMIT:.claude/$1"; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 1. Notes: byte-for-byte copies.
kit docs/modules/pricing.md > "$TMP/pricing.md"
kit docs/modules/stock.md   > "$TMP/stock.md"
kit docs/modules/orders.md  > "$TMP/orders.md"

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
  echo "<!-- Derived from claude-kit:.claude/CLAUDE.md (blob ${HB_BLOB:0:12}) by scripts/sync-from-kit.sh. Do not edit by hand. -->"
  echo "<!-- Chat-sized digest: intro + Phoenix traps only. Commit stamp: see SOURCE. -->"
  echo
  kit CLAUDE.md | awk '
    /^## / { intro_done = 1; in_traps = ($0 ~ /^## Phoenix traps( |$)/) }
    !intro_done || in_traps { print }
  '
} > "$TMP/handbook-digest.md"

FILES="pricing.md stock.md orders.md handbook-digest.md"

changed=0
for f in $FILES; do
  if ! cmp -s "$TMP/$f" "$DEST/$f"; then changed=1; fi
done

if [ "$changed" -eq 0 ] && [ -f "$DEST/SOURCE" ]; then
  echo "no changes"
  exit 0
fi

for f in $FILES; do
  cmp -s "$TMP/$f" "$DEST/$f" || cp "$TMP/$f" "$DEST/$f"
done

# 3. Stamp file: which kit commit each reference came from, plus its sha256.
{
  echo "# Source of each reference file. Written by scripts/sync-from-kit.sh; do not edit."
  echo "# kit-commit: $COMMIT"
  echo "# columns: file  kit-path  kit-commit  sha256  how"
  printf '%s  %s  %s  %s  %s\n' pricing.md         .claude/docs/modules/pricing.md "$SHORT" "$(sha256sum < "$DEST/pricing.md" | cut -d' ' -f1)" byte-for-byte
  printf '%s  %s  %s  %s  %s\n' stock.md           .claude/docs/modules/stock.md   "$SHORT" "$(sha256sum < "$DEST/stock.md" | cut -d' ' -f1)" byte-for-byte
  printf '%s  %s  %s  %s  %s\n' orders.md          .claude/docs/modules/orders.md  "$SHORT" "$(sha256sum < "$DEST/orders.md" | cut -d' ' -f1)" byte-for-byte
  printf '%s  %s  %s  %s  %s\n' handbook-digest.md .claude/CLAUDE.md               "$SHORT" "$(sha256sum < "$DEST/handbook-digest.md" | cut -d' ' -f1)" derived:intro+traps
} > "$DEST/SOURCE"

echo "updated references from kit $SHORT"
