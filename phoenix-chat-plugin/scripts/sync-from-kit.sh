#!/usr/bin/env bash
# Re-copies the phoenix-guide reference notes from the kit's .claude/ folder.
#
# Usage:
#   scripts/sync-from-kit.sh --repo <kit-repo> --ref <kit-ref> [--phoenix <clone>]   # by hand: --repo .. --ref HEAD
#   scripts/sync-from-kit.sh --checkout <path-to-checkout> [--phoenix <path>]          # CI (reads HEAD)
#
# --phoenix: a Phoenix git clone (history is enough; a sparse checkout works). For each note, SOURCE then
# records which code files the note cites changed between the commit the note was checked at and that
# clone's HEAD ("code-changed"), using the kit's own .claude/hooks/lib/notes-tags.ps1 (needs pwsh).
# It runs only git diff --name-only there: no Phoenix file is opened. Without it: "unchecked".
# It reads the kit ONLY through `git show <ref>:<path>`, never from working-tree files.
# It writes only into plugins/phoenix/skills/phoenix-guide/references/ and never
# touches SKILL.md, plugin.json or marketplace.json. The version bump is the
# workflow's job, because behaviour changes go through reviewed PRs.
# It is idempotent: when nothing differs it prints "no changes" and exits 0.
# references/SOURCE is the list of synced files; the workflow reads it too.
set -euo pipefail

usage() { sed -n '2,12p' "$0" >&2; exit 2; }

SRC_REPO="" REF="" PHX=""
while [ $# -gt 0 ]; do
  case "$1" in
    --phoenix)  PHX="${2:?}"; shift 2 ;;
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

# 3. Which notes' cited code changed since they were checked (only with --phoenix).
#    Output lines: "<file>\t<N:a.cs,b.cs | none | unknown-commit>".
STALE="$TMP/stale.tsv"; : > "$STALE"; PHX_AT="unchecked"
if [ -n "$PHX" ]; then
  command -v pwsh >/dev/null || { echo "error: --phoenix needs PowerShell 7 (pwsh)" >&2; exit 1; }
  git -C "$PHX" rev-parse --verify --quiet HEAD >/dev/null || { echo "error: $PHX is not a git clone" >&2; exit 1; }
  PHX_AT="$(git -C "$PHX" rev-parse --abbrev-ref HEAD) @ $(git -C "$PHX" rev-parse --short=9 HEAD)"
  kit hooks/lib/notes-tags.ps1 > "$TMP/notes-tags.ps1" || { echo "error: the kit has no hooks/lib/notes-tags.ps1" >&2; exit 1; }
  mkdir -p "$TMP/claude/docs"
  while read -r f path; do [ -n "$f" ] && cp "$TMP/$f" "$TMP/claude/docs/$f"; done <<< "$COPIES"
  cat > "$TMP/stale.ps1" <<'PS1'
param([string]$Lib, [string]$Dir, [string]$Phx)
$ErrorActionPreference = 'Stop'
. $Lib
$tags = Get-NoteTags $Dir @('docs')
$byNote = [ordered]@{}
foreach ($t in $tags) { $n = [IO.Path]::GetFileName($t.Note); if (-not $byNote.Contains($n)) { $byNote[$n] = [pscustomobject]@{ Changed = [Collections.Generic.List[string]]::new(); Error = $false } } }
foreach ($s in (Get-StaleNotes $Phx $tags)) {
  $e = $byNote[[IO.Path]::GetFileName($s.Note)]
  if ($s.Error) { $e.Error = $true }
  foreach ($c in $s.Changed) { if (-not $e.Changed.Contains($c)) { $e.Changed.Add($c) } }
}
foreach ($k in $byNote.Keys) {
  $e = $byNote[$k]
  if ($e.Changed.Count) { "$k`t$($e.Changed.Count):$((@($e.Changed | Sort-Object) | Select-Object -First 6) -join ',')" }
  elseif ($e.Error) { "$k`tunknown-commit" }
  else { "$k`tnone" }
}
PS1
  pwsh -NoProfile -NonInteractive -File "$TMP/stale.ps1" "$TMP/notes-tags.ps1" "$TMP/claude" "$PHX" > "$STALE" \
    || { echo "error: the stale check failed" >&2; exit 1; }
fi
code_changed() {   # a note with no code tags at all: n/a
  local v; v="$(awk -F'\t' -v f="$1" '$1 == f {print $2}' "$STALE")"
  if [ -n "$v" ]; then printf '%s' "$v"; elif [ -n "$PHX" ]; then printf 'n/a'; else printf 'unchecked'; fi
}

# 4. Stamp file: where each reference came from, the date the kit last checked it
#    against the code (the note's own "verified-at:" line), its sha256, and whether the code it cites
#    has changed since (see 3).
verified_date() {   # "verified-at: 5b26475 (14 Dec 2026, ...)" -> "14 Dec 2026"; none -> n/a
  local d
  d="$(sed -n '1,10{s/^verified-at:[^(]*(\([0-9]\{1,2\} [A-Z][a-z]\{2\} [0-9]\{4\}\).*/\1/p}' "$1" | head -1)"
  printf '%s' "${d:-n/a}" | tr ' ' '-'
}
{
  echo "# Source of each reference file. Written by scripts/sync-from-kit.sh; do not edit."
  echo "# kit-commit: $COMMIT"
  echo "# code-checked-against: $PHX_AT"
  echo "# columns: file  kit-path  verified-at  sha256  how  code-changed"
  while read -r f path; do
    [ -n "$f" ] || continue
    printf '%s  %s  %s  %s  %s  %s\n' "$f" ".claude/$path" "$(verified_date "$TMP/$f")" \
      "$(sha256sum < "$TMP/$f" | cut -d' ' -f1)" byte-for-byte "$(code_changed "$f")"
  done <<< "$COPIES"
  printf '%s  %s  %s  %s  %s  %s\n' handbook-digest.md .claude/CLAUDE.md n/a \
    "$(sha256sum < "$TMP/handbook-digest.md" | cut -d' ' -f1)" derived:intro+traps n/a
} > "$TMP/SOURCE"

FILES="$(awk 'NF && $1 !~ /^#/ {print $1}' "$TMP/SOURCE")"

# A kit commit that changes none of these files is "no changes": SOURCE is compared
# without its kit-commit and code-checked-against lines, so unrelated kit or Phoenix commits don't bump
# the plugin (a change in which notes' code changed does).
changed=0
for f in $FILES; do
  cmp -s "$TMP/$f" "$DEST/$f" || changed=1
done
strip() { grep -v -e '^# kit-commit:' -e '^# code-checked-against:' "$1"; }
if [ -f "$DEST/SOURCE" ] && ! cmp -s <(strip "$TMP/SOURCE") <(strip "$DEST/SOURCE"); then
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
