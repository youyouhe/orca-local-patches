#!/usr/bin/env bash
# Re-apply every local patch to a fresh upstream checkout and report clean /
# conflict / obsolete. See README "补丁健康" for the conflict process.
set -uo pipefail

UPSTREAM_URL="${ORCA_PATCH_HEALTH_UPSTREAM:-https://github.com/stablyai/orca.git}"
UPSTREAM_REF="main"
WORKDIR="/mnt/data/git-work/orca-ph"
OUT=""
PATCH_BASE_TAG="v1.4.280"

usage() {
  cat <<'EOF'
Usage: scripts/patch-health.sh [options]

  --upstream-ref <ref>  Upstream branch/tag to test against (default: main)
  --workdir <dir>       Clone/fetch target for upstream (default: /mnt/data/git-work/orca-ph)
  --out <file>          Also write the Markdown report to <file>
  -h, --help            Show this help

Exit codes: 0 = every patch is clean or obsolete; 2 = at least one conflict.
Requires git and network access to the upstream repository.
EOF
}

die() { echo "patch-health: $*" >&2; exit 1; }
log() { echo "patch-health: $*" >&2; }

while [ $# -gt 0 ]; do
  case "$1" in
    --upstream-ref)
      [ $# -ge 2 ] || die "--upstream-ref needs a value"
      UPSTREAM_REF="$2"
      shift 2
      ;;
    --workdir)
      [ $# -ge 2 ] || die "--workdir needs a value"
      WORKDIR="$2"
      shift 2
      ;;
    --out)
      [ $# -ge 2 ] || die "--out needs a value"
      OUT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1 (try --help)"
      ;;
  esac
done

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
PATCH_DIR="$REPO_ROOT/patches"

command -v git >/dev/null 2>&1 || die "git is required"
[ -d "$PATCH_DIR" ] || die "patch directory not found: $PATCH_DIR"

PATCHES=()
while IFS= read -r patch; do
  PATCHES+=("$patch")
done < <(find "$PATCH_DIR" -maxdepth 1 -type f -name '*.patch' | sort)
[ "${#PATCHES[@]}" -gt 0 ] || die "no *.patch files in $PATCH_DIR"

# --- upstream checkout -------------------------------------------------------

if [ -e "$WORKDIR" ] && [ ! -d "$WORKDIR/.git" ]; then
  if [ -z "$(ls -A "$WORKDIR" 2>/dev/null)" ]; then
    rmdir "$WORKDIR" || die "cannot remove empty workdir $WORKDIR"
  else
    die "workdir exists but is not a git clone: $WORKDIR"
  fi
fi

if [ ! -d "$WORKDIR/.git" ]; then
  mkdir -p "$(dirname "$WORKDIR")"
  log "cloning $UPSTREAM_URL (depth 1) into $WORKDIR"
  git clone --depth 1 --branch main "$UPSTREAM_URL" "$WORKDIR" >&2 ||
    die "clone failed"
else
  log "reusing $WORKDIR"
  git -C "$WORKDIR" am --abort >/dev/null 2>&1 || true
  git -C "$WORKDIR" reset --hard >/dev/null 2>&1 || true
  git -C "$WORKDIR" clean -fdq >/dev/null 2>&1 || true
fi

log "fetching $UPSTREAM_REF"
git -C "$WORKDIR" fetch --depth 1 origin "$UPSTREAM_REF" >&2 ||
  die "cannot fetch upstream ref: $UPSTREAM_REF"
git -C "$WORKDIR" checkout -q --detach FETCH_HEAD || die "cannot check out $UPSTREAM_REF"
git -C "$WORKDIR" clean -fdq

# git am --3way needs the preimage blobs from the patch base; keep that tag.
if ! git -C "$WORKDIR" rev-parse --verify --quiet "refs/tags/$PATCH_BASE_TAG" >/dev/null; then
  git -C "$WORKDIR" fetch --depth 1 origin \
    "refs/tags/$PATCH_BASE_TAG:refs/tags/$PATCH_BASE_TAG" >&2 ||
    log "warning: could not fetch $PATCH_BASE_TAG; --3way may fail on missing blobs"
fi

BASE_SHA=$(git -C "$WORKDIR" rev-parse HEAD) || die "cannot resolve upstream HEAD"
SHORT_SHA=$(git -C "$WORKDIR" rev-parse --short HEAD)

if ! git -C "$WORKDIR" config user.email >/dev/null 2>&1; then
  git -C "$WORKDIR" config user.email "patch-health@localhost"
fi
if ! git -C "$WORKDIR" config user.name >/dev/null 2>&1; then
  git -C "$WORKDIR" config user.name "patch-health"
fi

reset_base() {
  git -C "$WORKDIR" am --abort >/dev/null 2>&1 || true
  git -C "$WORKDIR" reset -q --hard "$BASE_SHA" >/dev/null 2>&1 || true
  git -C "$WORKDIR" clean -fdq >/dev/null 2>&1 || true
}

# --- obsolete detection ------------------------------------------------------

# Keyword table: a patch is obsolete when the same-named upstream command or
# file already exists. Patch headers decide which keyword applies.
KEYWORDS=(
  "host add"
  "host test"
  "host stop"
  "host forget"
  "managedServer.forgetLocal"
  "robots.txt"
  "sitemap.xml"
)

patch_keywords() {
  local patch="$1" header kw
  header=$(awk '/^diff --git /{exit} {print}' "$patch"; grep '^diff --git ' "$patch" || true)
  for kw in "${KEYWORDS[@]}"; do
    if printf '%s\n' "$header" | grep -Fq -- "$kw"; then
      printf '%s\n' "$kw"
    fi
  done
}

upstream_evidence() {
  local kw="$1" sub out=""
  case "$kw" in
    "host add"|"host test"|"host stop"|"host forget")
      sub="${kw#host }"
      out=$(git -C "$WORKDIR" grep -n -E \
        "\[[[:space:]]*['\"]host['\"][[:space:]]*,[[:space:]]*['\"]${sub}['\"][[:space:]]*\]" \
        "$BASE_SHA" -- src/cli 2>/dev/null | sed -n '1p')
      if [ -z "$out" ]; then
        out=$(git -C "$WORKDIR" grep -n -F -e "'$kw'" "$BASE_SHA" -- src/cli 2>/dev/null | sed -n '1p')
      fi
      ;;
    "managedServer.forgetLocal")
      out=$(git -C "$WORKDIR" grep -n -F -e "$kw" "$BASE_SHA" -- src 2>/dev/null | sed -n '1p')
      ;;
    "robots.txt"|"sitemap.xml")
      out=$(git -C "$WORKDIR" ls-tree -r --name-only "$BASE_SHA" 2>/dev/null |
        grep -E "(^|/)${kw//./\\.}$" | sed -n '1p')
      ;;
  esac
  printf '%s' "$out" | sed -E 's/^[0-9a-f]{7,40}://'
}

conflict_files() {
  {
    git -C "$WORKDIR" diff --name-only --diff-filter=U 2>/dev/null
    git -C "$WORKDIR" ls-files -u 2>/dev/null | awk '{print $4}'
  } | awk 'NF' | sort -u | sed -n '1,10p'
}

md_escape() { sed 's/|/\\|/g'; }

# --- run ---------------------------------------------------------------------

ROWS=$(mktemp "${TMPDIR:-/tmp}/patch-health-rows.XXXXXX")
RAW=$(mktemp "${TMPDIR:-/tmp}/patch-health-raw.XXXXXX")
REPORT=$(mktemp "${TMPDIR:-/tmp}/patch-health-report.XXXXXX")
trap 'rm -f "$ROWS" "$RAW" "$REPORT"' EXIT

clean_count=0
obsolete_count=0
conflict_count=0

for patch in "${PATCHES[@]}"; do
  name=$(basename "$patch")
  log "checking $name"

  obsolete_kw=""
  obsolete_ev=""
  while IFS= read -r kw; do
    [ -n "$kw" ] || continue
    ev=$(upstream_evidence "$kw")
    if [ -n "$ev" ]; then
      obsolete_kw="$kw"
      obsolete_ev="$ev"
      break
    fi
  done < <(patch_keywords "$patch")

  reset_base
  am_out=$(git -C "$WORKDIR" am --3way "$patch" 2>&1)
  am_status=$?

  conflict_cell="—"
  evidence_cell="—"

  if [ -n "$obsolete_ev" ]; then
    conclusion="obsolete"
    obsolete_count=$((obsolete_count + 1))
    evidence_cell="\`$obsolete_kw\` → \`$obsolete_ev\`"
    log "  obsolete ($obsolete_kw at $obsolete_ev)"
  elif [ "$am_status" -ne 0 ]; then
    conclusion="conflict"
    conflict_count=$((conflict_count + 1))
    conflicts=$(conflict_files)
    if [ -z "$conflicts" ]; then
      # --3way can fail before merging (missing preimage blob); name that path.
      conflicts=$(printf '%s\n' "$am_out" |
        grep -oE 'sha1 information is lacking or useless \([^)]+\)|patch failed: [^:]+:|CONFLICT[^:]*: [^ ]+' |
        sed -E 's/^sha1 information is lacking or useless \((.*)\)$/\1/; s/^patch failed: (.*):$/\1/; s/^CONFLICT[^:]*: //' |
        sort -u)
    fi
    if [ -n "$conflicts" ]; then
      conflict_cell=$(printf '%s\n' "$conflicts" |
        awk 'NF {printf "%s`%s`", (n++ ? "<br>" : ""), $0}')
    fi
    log "  conflict"
  else
    conclusion="clean"
    clean_count=$((clean_count + 1))
    log "  clean"
  fi

  printf '| %s | %s | %s | %s |\n' \
    "\`$name\`" "$conclusion" "$conflict_cell" "$(printf '%s' "$evidence_cell" | md_escape)" \
    >>"$ROWS"

  {
    echo "<details><summary><code>$name</code> — $conclusion</summary>"
    echo
    echo '```text'
    printf '%s\n' "$am_out" | tail -n 20
    echo '```'
    echo
    echo '</details>'
    echo
  } >>"$RAW"

  reset_base
done

{
  echo "# Patch health report"
  echo
  echo "- Upstream: \`$UPSTREAM_URL\`"
  echo "- Ref: \`$UPSTREAM_REF\`"
  echo "- Upstream HEAD: \`$SHORT_SHA\`"
  echo "- Generated: \`$(date -u +'%Y-%m-%dT%H:%M:%SZ')\`"
  echo "- Patches: ${#PATCHES[@]}"
  echo "- Result: clean $clean_count, obsolete $obsolete_count, conflict $conflict_count"
  echo
  echo "| patch | 结论 | 冲突文件 | 上游证据 |"
  echo "|---|---|---|---|"
  cat "$ROWS"
  echo
  if [ "$conflict_count" -gt 0 ]; then
    echo "> **$conflict_count patch(es) need a rebase.** See the raw \`git am\` output below."
  else
    echo "> No conflicts: every patch applies cleanly or is already covered upstream."
  fi
  echo
  echo "## 原始 git am 输出"
  echo
  cat "$RAW"
} >"$REPORT"

cat "$REPORT"

if [ -n "$OUT" ]; then
  mkdir -p "$(dirname "$OUT")"
  cp "$REPORT" "$OUT"
  log "report written to $OUT"
fi

log "upstream $UPSTREAM_REF @ $SHORT_SHA: clean=$clean_count obsolete=$obsolete_count conflict=$conflict_count"

if [ "$conflict_count" -gt 0 ]; then
  exit 2
fi
exit 0
