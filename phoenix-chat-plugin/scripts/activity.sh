#!/usr/bin/env bash
# Writes references/activity.md: which branches had commits in the last 14 days, as facts only.
#
# Usage:
#   scripts/activity.sh --repo <path-to-phoenix-clone> --branch <named-branch> [--out <file>]
#
# It reads git ONLY (refs, dates, counts and changed file NAMES; never file contents), maps file names
# to business areas through references/module-map.md, and writes no author names, no emails and no
# commit subjects or bodies. Branch names are cut down to type word + Jira key + slug.
# It prints "no changes" when the output is identical, else "updated activity.md".
set -euo pipefail
export LC_ALL=C

usage() { sed -n '2,5p' "$0" >&2; exit 2; }

REPO="" BRANCH="" OUT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo)   REPO="${2:?}"; shift 2 ;;
    --branch) BRANCH="${2:?}"; shift 2 ;;
    --out)    OUT="${2:?}"; shift 2 ;;
    *)        usage ;;
  esac
done
[ -n "$REPO" ] && [ -n "$BRANCH" ] || usage

HERE="$(cd "$(dirname "$0")/.." && pwd)"
REFS="$HERE/plugins/phoenix/skills/phoenix-guide/references"
MAP="$REFS/module-map.md"
OUT="${OUT:-$REFS/activity.md}"
[ -f "$MAP" ] || { echo "error: $MAP not found" >&2; exit 1; }

g() { git -C "$REPO" "$@"; }

# Resolve the named branch: remote-tracking copy first (CI), then a local branch.
NAMED=""
for r in "refs/remotes/origin/$BRANCH" "refs/heads/$BRANCH"; do
  if g rev-parse --verify --quiet "$r^{commit}" >/dev/null; then NAMED="$r"; break; fi
done
[ -n "$NAMED" ] || { echo "error: branch '$BRANCH' not found in $REPO" >&2; exit 1; }
NAMED_SHA="$(g rev-parse "$NAMED^{commit}")"

NOW="$(date -u +%s)"
TODAY="$(date -u -d "@$NOW" +%F)"
SINCE_EPOCH=$((NOW - 14 * 86400))
SINCE="$(date -u -d "@$SINCE_EPOCH" +%F)"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
g rev-list --first-parent "$NAMED_SHA" > "$TMP/mainline"

# Secret-like words never go into a slug (the workflow refuses to publish them).
SECRETISH='password|passwd|secret|token|apikey|api-key|api_key|connectionstring|credential|private-key'

# Reduce a branch name to "type KEY slug", "KEY", "type slug" or "unnamed branch".
# Prints: display<TAB>key
reduce_name() {
  local name="$1" type="" key="" slug="" seg last
  IFS='/' read -r -a segs <<< "$name"
  for seg in "${segs[@]}"; do
    case "${seg,,}" in feature|fix|bug|hotfix) type="${seg,,}"; break ;; esac
  done
  last="${segs[${#segs[@]}-1]}"
  if [[ "$name" =~ (^|[^A-Za-z0-9])([A-Z][A-Z0-9]{1,9}|[Pp][Hh][Xx])-([0-9]+) ]]; then
    key="${BASH_REMATCH[2]^^}-${BASH_REMATCH[3]}"
    # Slug only when the last segment STARTS with the key: the words after it. Otherwise key only.
    if [[ "${last^^}" == "$key"* ]] && [[ ! "${last:${#key}:1}" =~ [0-9] ]]; then
      slug="${last:${#key}}"
    fi
  elif [ -n "$type" ] && [ "${#segs[@]}" -ge 2 ] && [ "${segs[0],,}" = "$type" ]; then
    slug="$last"      # e.g. feature/new-colours (only when the type word comes first)
  fi
  slug="$(printf '%s' "$slug" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' | cut -c1-40 | sed -E 's/-+$//')"
  if printf '%s' "$slug" | grep -qiE "$SECRETISH"; then slug=""; fi
  local out=""
  if [ -n "$key" ]; then
    out="${type:+$type }$key${slug:+ $slug}"
  elif [ -n "$type" ] && [ -n "$slug" ]; then
    out="$type $slug"
  else
    out="unnamed branch"
  fi
  printf '%s\t%s\n' "$out" "${key:--}"
}

# Map changed file names (stdin) to "area1, area2, area3" by file count.
areas() {
  awk -v map="$MAP" '
    BEGIN {
      while ((getline line < map) > 0) {
        if (line ~ /^## Folders/) sec = "f"; else if (line ~ /^## File-name words/) sec = "w"
        else if (line ~ /^\| `/) {
          split(line, c, "|"); k = c[2]; a = c[3]
          gsub(/^[ \t]*`|`[ \t]*$/, "", k); gsub(/^[ \t]+|[ \t]+$/, "", a)
          if (sec == "f") { nf++; fp[nf] = k; fa[nf] = a } else if (sec == "w") { nw++; wk[nw] = k; wa[nw] = a }
        }
      }
    }
    NF {
      path = $0; best = ""; bl = -1
      for (i = 1; i <= nf; i++) if (index(path, fp[i]) == 1 && length(fp[i]) > bl) { bl = length(fp[i]); best = fa[i] }
      if (best == "" || best == "by file name") {
        base = path; sub(/.*\//, "", base); best = "other"
        for (i = 1; i <= nw; i++) if (index(base, wk[i]) > 0) { best = wa[i]; break }
      }
      n[best]++
    }
    END { for (a in n) printf "%d\t%s\n", n[a], a }
  ' | sort -k1,1nr -k2,2 | head -3 | cut -f2 | paste -sd',' - | sed 's/,/, /g'
}

# Every branch: remote-tracking copies first, then local branches not already seen.
: > "$TMP/rows"
declare -A seen=()
while IFS=$'\t' read -r ref sha; do
  case "$ref" in
    refs/remotes/*/HEAD) continue ;;
    refs/remotes/*) short="${ref#refs/remotes/}"; short="${short#*/}" ;;
    refs/heads/*)   short="${ref#refs/heads/}" ;;
    *) continue ;;
  esac
  [ "$short" = "$BRANCH" ] && continue
  [ -n "${seen[$short]:-}" ] && continue
  seen[$short]=1

  merged="no"; mdate=""; range=("$sha" "^$NAMED_SHA")
  if g merge-base --is-ancestor "$sha" "$NAMED_SHA"; then
    merged="yes"
    if grep -qx "$sha" "$TMP/mainline"; then
      mcommit="$sha"; range=("$sha" "-1")              # fast-forward: the work sits on the main line
    else
      mcommit="$(g rev-list --first-parent --ancestry-path --reverse "$sha..$NAMED_SHA" | head -1)"
      range=("$sha" "^$mcommit^1")
    fi
    mdate="$(g log -1 --format=%cs "$mcommit")"
  fi
  # The branch's own commits: dates only.
  dates="$(g log --no-merges --format=%cs "${range[@]}")"
  [ -n "$dates" ] || dates="$(g log -1 --format=%cs "$sha")"
  last="$(printf '%s\n' "$dates" | head -1)"
  first="$(printf '%s\n' "$dates" | tail -1)"
  count="$(printf '%s\n' "$dates" | grep -c .)"
  last_epoch="$(g log -1 --format=%ct "$sha")"
  [ "$last_epoch" -ge "$SINCE_EPOCH" ] || continue

  ar="$(g log --no-merges --no-renames --name-only --format= "${range[@]}" | sort -u | areas)"
  IFS=$'\t' read -r disp key <<< "$(reduce_name "$short")"
  # sort key: merged first (newest merge first), then newest activity first
  if [ "$merged" = yes ]; then sk="0"$'\t'"$mdate"; else sk="1"$'\t'"$last"; fi
  printf '%s\t| %s | %s | %s | %s | %s | %s | %s |\n' \
    "$sk" "$disp" "$key" "$first" "$last" "$count" "${merged}${mdate:+ ($mdate)}" "${ar:-other}" >> "$TMP/rows"
done < <(g for-each-ref --format=$'%(refname)\t%(objectname)' refs/remotes refs/heads)

MAX=135
total="$(grep -c . "$TMP/rows" || true)"
{
  echo "# Team activity (from git; facts only)"
  echo "<!-- Written by scripts/activity.sh. Do not edit by hand. -->"
  echo "generated: $TODAY"
  echo "named branch: $BRANCH @ ${NAMED_SHA:0:9}"
  echo "window: branches with commits from $SINCE to $TODAY"
  echo "notes: no author names, emails or commit messages. commits = the branch's own commits."
  echo "merged = the branch's last commit is part of the named branch (date = when it joined); a squash merge shows as no."
  echo "areas = up to 3 business areas, by files touched (references/module-map.md)."
  echo
  echo "| branch | key | first commit | last commit | commits | merged | areas |"
  echo "|---|---|---|---|---|---|---|"
  sort -t$'\t' -k1,1n -k2,2r -k3,3 "$TMP/rows" | cut -f3- | head -n "$MAX"
  if [ "$total" -gt "$MAX" ]; then echo; echo "($((total - MAX)) more active branches not shown)"; fi
  if [ "$total" -eq 0 ]; then echo "| (no branch had commits in this window) | - | - | - | 0 | - | - |"; fi
} > "$TMP/activity.md"

if cmp -s "$TMP/activity.md" "$OUT"; then
  echo "no changes"
else
  cp "$TMP/activity.md" "$OUT"
  echo "updated activity.md"
fi
