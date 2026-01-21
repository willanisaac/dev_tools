#!/usr/bin/env bash
# ================================================================
# ESPAÑOL:
# Auditoría Forense de Ramas Git — FastInit-O2
# Visibilidad Determinística + Mutación Determinística + Linaje Estable
# v2.0.0-rc.1, 2025-12-11
#
# CHANGELOG v2.0.0-rc.1:
#
#   REESCRITURA MAYOR DE LA ARQUITECTURA
#   ------------------------------------
#   • Separación completa entre las fases de VISIBILIDAD y MUTACIÓN.
#   • La fase de visibilidad ahora ejecuta una actualización endurecida y determinística:
#         git fetch origin --prune --force \
#           +refs/heads/*:refs/remotes/origin/*
#     garantizando un espacio de referencias limpio, independiente de anomalías en Azure DevOps.
#
#   • Fase de mutación rediseñada:
#       – Rebase determinístico por rama usando hashes de commit
#         (nunca referencias simbólicas) para estabilidad ante drift multi-ref en ADO.
#
#   MODELO DE MÉTRICAS (SSDF / SAMM / ISO 25010)
#   --------------------------------------------
#   • Reescritura completa de las reglas de calidad semántica.
#   • Separación precisa de merges: multi-parent, PR-merge, manual-merge, fast-forward PR.
#   • Detección determinística de árboles duplicados.
#   • Cálculo de contaminación por autor con peso global.
#   • Nueva fórmula de puntuación total:
#         linealidad • firmado • duplicación • calidad semántica • divergencia • contribución
#
#   MATRIZ DE LINEAJE (main vs release vs dev vs sync vs feature)
#   -----------------------------------------------------------------------
#   • Modelo de columnas totalmente dinámico.
#   • Marcadores HEAD colorizados.
#   • Orden topológico determinístico.
#   • Placeholders seguros para ramas ausentes.
#
#   IMPRESIÓN Y SALIDA EN TERMINAL
#   -------------------------------
#   • Generación dinámica de separadores según ancho de terminal.
#   • Modelo de etiquetas de ancho fijo (MAX_LABEL_WIDTH) con alineación estable.
#   • Sangría correcta para PR-merges, manual merges y multi-parent breakdown.
#
#   CORRECCIONES DESDE 1.1.5-rc.3
#   ------------------------------
#   • Eliminado el bloque obsoleto de divergencia (cálculo duplicado).
#   • Eliminada la contaminación de prefijos “origin/origin/…”.
#   • Corrección en la normalización de referencias para ramas .
#   • Arreglo de alineación e indentación en reportes de merges.
#   • Corrección de error por orden de definición: `resolve_branch_ref` y
#     `resolve_branch_ref_simple` ahora se definen antes de ser invocados.
#
# ================================================================



# Script must be sourced, not executed
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  echo "ERROR: This script is designed to be sourced, not executed."
  echo "Usage: source $0 <repo_path> <branch> [--verbose] [--pull] [--no-color] [--from-commit=<hash>] [--core-branches=main,dev,sync,master]"
  exit 1
fi


# ================================================================
# CONFIGURATION
# ================================================================
LINEAR_TARGET=100      # Target linearity ratio
SIGNED_TARGET=90      # Target signed-commit ratio
QUALITY_TARGET=80     # Target semantic commit ratio
DIVERGENCE_TOL=20     # Allowed divergence tolerance
COLOR_MODE=true       # default; can be overridden with --no-color
# Default core branches for sync and lineage analysis
CORE_BRANCHES=("main" "dev" "sync" "master")
# ================================================================

# ---------------- Separator ----------------
# Terminal width detection with fallback
term_width=$(tput cols 2>/dev/null || echo 120)

# Your policy
MIN_WIDTH=80
MAX_WIDTH=160
MARGIN=0

# Apply margin
usable_width=$(( term_width - MARGIN ))

# Clamp inside min/max
(( usable_width < MIN_WIDTH )) && usable_width=$MIN_WIDTH
(( usable_width > MAX_WIDTH )) && usable_width=$MAX_WIDTH

# Build separator dynamically
printf -v separator '%*s' "$usable_width" ''
separator=${separator// /─}



# ---------------- Colors (pre-cached single tput call) ----------------
if command -v tput >/dev/null 2>&1; then
  tput init >/dev/null 2>&1 || true
  # batch color fetch to reduce subshells
  read -r GREEN YELLOW ORANGE RED CYAN LABEL_DEFAULT RESET < <(
    { tput setaf 2; echo; tput setaf 3; echo; tput setaf 208; echo; \
      tput setaf 1; echo; tput setaf 6; echo; tput setaf 170; echo; tput sgr0; } | paste -sd' ' -
  )
else
  GREEN=""; YELLOW=""; ORANGE=""; RED=""; CYAN=""; LABEL_DEFAULT=""; RESET=""
fi

print_section() {
  local title="$1"
  echo "$separator"
  echo "$title"
  echo "$separator"
}

print_separator() {
  echo $separator
}

color_for_score() {
  local v=$1
  ((v>=90)) && echo "$GREEN" && return
  ((v>=70)) && echo "$YELLOW" && return
  ((v>=50)) && echo "$ORANGE" && return
  echo "$RED"
}

# ---------------- Args ----------------
REPO_PATH=${1-}
BRANCH=${2-}
VERBOSE_FLAG=false
PULL_FLAG=false
FROM_COMMIT=""

shift 2 || true
for arg in "$@"; do
  case $arg in
    --verbose) VERBOSE_FLAG=true ;;
    --pull)    PULL_FLAG=true ;;
    --no-color) COLOR_MODE=false ;;
    --from-commit=*) FROM_COMMIT=${arg#*=} ;;
    --core-branches=*)
      IFS=',' read -ra CORE_BRANCHES <<< "${arg#*=}"
      ;;
    *) printf "Unknown flag: %s\n" "$arg" ;;
  esac
done

# guard against someone passing origin/... as BRANCH
if [[ "$BRANCH" == origin/* ]]; then
  echo "Refusing remote-qualified branch name '$BRANCH'. Pass the local ref (e.g.feature/foo)."
  return 1 2>/dev/null || exit 1
fi

# apply --no-color after we know COLOR_MODE
if [[ "$COLOR_MODE" != "true" ]]; then
  GREEN=""; YELLOW=""; ORANGE=""; RED=""; CYAN=""; LABEL_DEFAULT=""; RESET=""
fi

# ---------------- Log field separator (avoid collisions) --------------
SEP=$'\x1f'   # ASCII Unit Separator, very unlikely in names/subjects

# ---------------- Validation ----------------
if [[ -z "$REPO_PATH" || -z "$BRANCH" ]]; then
  echo "Usage: source $0 <repo_path> <branch> [--verbose] [--pull] [--no-color] [--from-commit=<hash>] [--core-branches=main,dev,sync,master]"
  return 1
fi

PREV_PWD=$(pwd)

cd "$REPO_PATH" 2>/dev/null || {
  echo "Repo not found: $REPO_PATH"
  cd "$PREV_PWD" 2>/dev/null || true
  return 1
}

[[ ! -d .git ]] && {
  echo "Not a git repository"
  cd "$PREV_PWD" 2>/dev/null || true
  return 1
}

# ===============================================================
# Header
# ===============================================================
print_section "GIT BRANCH FORENSIC AUDIT - ISAAC SOFTWARE ARCHITECT"

# fixed left indent (two spaces, like metrics)
indent="  "

printf "%s%-20s %s%s%s\n" \
  "$indent" "Repository:" "$CYAN" "$REPO_PATH" "$RESET"

printf "%s%-20s %s%s%s\n" \
  "$indent" "Target branch:" "$CYAN" "$BRANCH" "$RESET"

printf "%s%-20s %s%s%s\n" \
  "$indent" "Timestamp:" "$CYAN" "$(date '+%Y-%m-%d %H:%M:%S')" "$RESET"

if [[ -n "$FROM_COMMIT" ]]; then
  printf "%s%-20s %s%s..%s%s\n" \
    "$indent" "Range:" "$CYAN" "${FROM_COMMIT:0:9}" "$BRANCH" "$RESET"
fi

echo "$separator"
echo

# ===============================================================
# Global fetch FIRST (we want fresh refs no matter what)
# ===============================================================
echo "${CYAN}VISIBILITY STEP${RESET}:"
echo "  ├─ Fetching remote refs..."

if $VERBOSE_FLAG; then
  git fetch origin \
      --prune \
      --force \
      --verbose \
      "+refs/heads/*:refs/remotes/origin/*" 2>&1 \
    | sed 's/^/  │   /' \
    || echo "  │   Fetch failed (continuing with local refs)."
else
  # silent fetch, only print errors
  git fetch origin \
      --prune \
      --force \
      "+refs/heads/*:refs/remotes/origin/*" >/dev/null 2>&1 \
    || echo "  │   Fetch failed (continuing with local refs)."
fi

echo "  └─ Visibility scan complete."
echo


# ===============================================================
# Fast Branch Synchronization Helper (O(1) each)
# ===============================================================
declare -A SYNC_CACHE





sync_core_branches() {

  if ! $PULL_FLAG; then
    echo "Skipping MUTATION STEP (i.e., per-branch sync, no --pull flag). Global fetch already performed."
    return
  fi

  echo
  # Only reached if --pull was used
  echo "${CYAN}MUTATION STEP${RESET} (per-branch synchronization):"
  echo "  ├─ Syncing core branches (${CORE_BRANCHES[*]})"

  # Use the global CORE_BRANCHES array
  local branches=("${CORE_BRANCHES[@]}")

  # Append feature branch only if NOT already in core set
  local is_core=false
  for core_b in "${CORE_BRANCHES[@]}"; do
    if [[ "$BRANCH" == "$core_b" ]]; then
      is_core=true
      break
    fi
  done

  if ! $is_core; then
    branches+=("$BRANCH")
  fi

  # Stash once before syncing all core branches
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "  │     Stashing working directory before core sync…"
    git stash push -u -m "autostash_before_sync_core" >/dev/null 2>&1
    stashed_global=true
  else
    stashed_global=false
  fi

  for b in "${branches[@]}"; do
    [[ -z "$b" ]] && continue

    echo "  │"
    echo "  ├─ Branch: $b"


    # Ensure local branch exists; if not, create from origin
    if ! git show-ref --verify --quiet "refs/heads/$b"; then
      if git show-ref --verify --quiet "refs/remotes/origin/$b"; then
        echo "  │     Creating tracking branch $b"
        git switch -c "$b" --track "origin/$b" >/dev/null 2>&1 || {
          echo "  │     Failed to create $b; skipping."
          continue
        }
      else
        echo "  │     Remote origin/$b does not exist. Skipping."
        continue
      fi
    fi

    # Switch to branch (safe)
    git switch "$b" >/dev/null 2>&1 || {
      echo "  │     Could not switch to $b; skipping."
      continue
    }

    # Determine remote and local objects
    remote_ref="refs/remotes/origin/$b"

    # Ensure remote ref really exists after fetch
    if ! git show-ref --verify --quiet "$remote_ref"; then
      echo "  │     Remote $remote_ref not found; skipping."
      continue
    fi

    remote_hash=$(git rev-parse "$remote_ref" 2>/dev/null || echo "")
    local_hash=$(git rev-parse "$b" 2>/dev/null || echo "")

    if [[ -z "$remote_hash" || "$remote_hash" == "$local_hash" ]]; then
      echo "  │     ${GREEN}✓${RESET} $b already up to date."
      continue
    fi

    # Rebase onto exact commit hash (never onto branch ref)
    echo "  │     ├─ Rebase: origin/$b → $remote_hash"

    # We do a clean rebase using commit-hash target
    # (avoids Azure DevOps multi-ref ambiguity)
    # Capture raw git rebase output and indent it uniformly
    rebase_output=$(git rebase "$remote_hash" --rebase-merges 2>&1)
    rebase_status=$?

    # Print git’s own messages with correct indentation
    while IFS= read -r line; do
      echo "  │     │   $line"
    done <<< "$rebase_output"

    # Then print your own aligned status messages
    if (( rebase_status == 0 )); then
      echo "  │     │   Rebase completed cleanly."
    else
      echo "  │     │   Rebase failed — manual intervention recommended."
    fi


    # Emulate pull output for consistency
    echo "  │     │   Pull applied: origin/$b → $remote_hash"

  done

  echo "  └─ Core-branch mutation complete."
  echo

  # Restore global stash after all core syncs
  if $stashed_global; then
    echo "Restoring stashed changes…"
    git stash pop --index >/dev/null 2>&1 || echo "Warning: stash pop (core) had conflicts."
  fi


  # Return to feature branch
  git switch "$BRANCH" >/dev/null 2>&1 || true
}


# invoke wrapper
sync_core_branches

# ===============================================================
# Commit Range Handling + Log Aggregation (O(n))
# ===============================================================
RANGE_SPEC=$BRANCH
if [[ -n "$FROM_COMMIT" && $(git cat-file -t "$FROM_COMMIT" 2>/dev/null || echo "") == "commit" ]]; then
  RANGE_SPEC="${FROM_COMMIT}^..$BRANCH"
  echo "${CYAN}[INFO] Filtering analysis from commit: $FROM_COMMIT${RESET} (N.B.: Branch Lineage Comparison unaffected.)"
elif [[ -n "$FROM_COMMIT" ]]; then
  echo "Invalid commit '$FROM_COMMIT'; ignoring filter."
  FROM_COMMIT=""
fi

# make sure branch exists locally now (after sync)
if ! git rev-parse --verify "$BRANCH" >/dev/null 2>&1; then
  echo "Neither local nor remote branch '$BRANCH' exists. Aborting."
  cd "$PREV_PWD" 2>/dev/null || true
  return 1 2>/dev/null || exit 1
fi

# ===============================================================
# Single-pass O(n) log capture
# ===============================================================
# sha|author_name|author_email|YYYY-MM-DD|parents|subject|G?sig|tree
log_cache=$(git --no-pager log --no-color --date=short \
  --pretty=format:"%H${SEP}%an${SEP}%ae${SEP}%ad${SEP}%p${SEP}%s${SEP}%G?${SEP}%T" \
  "$RANGE_SPEC" 2>/dev/null)


if [[ -z "$log_cache" ]]; then
  echo "No commits in range."
  total_commits=0
else
  mapfile -t LOG_LINES <<<"$log_cache"
  total_commits=${#LOG_LINES[@]}
fi

# ===============================================================
# Merge Classification & Metric Derivation (single-pass O(n))
# authors is unique EMAIL count, not display name.
# ===============================================================
read -r total_merges pr_merges manual_merges ff_merges \
        multi_parent unsigned dup_trees non_semantic authors <<<"$(

  awk -F"$SEP" '
    BEGIN {
      total_merges=pr_merges=manual_merges=ff_merges=0
      multi_parent=unsigned=dup_trees=non_semantic=0
      authors=0
    }
    {
      email=$3; parents=$5; subj=$6; g=$7; tree=$8
      n=split(parents,p," ")

      # classify merges
      if(n>=2){
        total_merges++
        if(subj~/[Mm]erged[[:space:]]PR/){ pr_merges++ }
        else if(subj~/[Mm]erge[[:space:]](branch|remote|conflict|into|with|from)/){ manual_merges++ }
        else { manual_merges++ }
      } else if(n==1 && subj~/[Mm]erged[[:space:]]PR/){
        ff_merges++
      }

      if(n>2) multi_parent++

      if(g!="G") unsigned++

      author_set[email]=1

      if(!(tree in tree_seen)) tree_seen[tree]=1
      else dup_trees++

      if(subj !~ /^(feat|fix|chore|docs|refactor|test|ci|perf)(\([^)]+\))?:/ &&
         subj !~ /[Mm]erge( |d PR)/)
        non_semantic++
    }
    END {
      for(a in author_set) authors++
      printf "%d %d %d %d %d %d %d %d %d\n",
        total_merges, pr_merges, manual_merges, ff_merges,
        multi_parent, unsigned, dup_trees, non_semantic, authors
    }
  ' <<<"$log_cache"
)"

merge_commits=$(( total_merges + ff_merges ))

safe_rev_list() {
  local left=$1 right=$2
  git rev-list --left-right --count "$left...$right" 2>/dev/null || echo "0 0"
}

resolve_branch_ref_simple() {
  local b=$1
  if git show-ref --verify --quiet "refs/heads/$b"; then
    echo "$b"
  elif git show-ref --verify --quiet "refs/remotes/origin/$b"; then
    echo "origin/$b"
  else
    echo ""
  fi
}

# ===============================================================
# Divergence computation
# ===============================================================
div_main_ahead=0; div_main_behind=0
div_dev_ahead=0; div_dev_behind=0
div_rel_ahead=0; div_rel_behind=0

ref_main=$(resolve_branch_ref_simple "main")
if [[ -n "$ref_main" ]]; then
  read -r div_main_ahead div_main_behind <<<"$(safe_rev_list "$BRANCH" "$ref_main")"
fi

ref_dev=$(resolve_branch_ref_simple "dev")
if [[ -n "$ref_dev" ]]; then
  read -r div_dev_ahead div_dev_behind <<<"$(safe_rev_list "$BRANCH" "$ref_dev")"
fi



# ===============================================================
# Standards-Aligned Scoring (SSDF / SAMM / ISO 25010)
# ===============================================================
div_main_delta=$(( div_main_ahead + div_main_behind ))
div_dev_delta=$(( div_dev_ahead + div_dev_behind ))

if (( total_commits == 0 )); then
  # No commits → avoid divide-by-zero and avoid fake "100%" scores
  linear_ratio=0
  auth_ratio=0
  dup_ratio=100      # trivially no duplicate trees in an empty set
  quality_ratio=0
  contrib_ratio=0

  linear_score=0
  auth_score=0
  dup_score=100
  quality_score=0

  # Divergence: neutral for empty range
  div_score=100

  contrib_score=0
  total_score=0
else
  linear_ratio=$(( (total_commits - (manual_merges + pr_merges)) * 100 / total_commits ))
  auth_ratio=$(( (total_commits - unsigned) * 100 / total_commits ))
  dup_ratio=$(( (total_commits - dup_trees) * 100 / total_commits ))
  quality_ratio=$(( (total_commits - (manual_merges + non_semantic)) * 100 / total_commits ))

  contrib_ratio=$(( 100 - (authors * 150 / total_commits) ))
  (( contrib_ratio < 0 )) && contrib_ratio=0
  (( contrib_ratio > 100 )) && contrib_ratio=100

  linear_score=$linear_ratio

  auth_score=$(( auth_ratio * 100 / SIGNED_TARGET ))
  (( auth_score>100 )) && auth_score=100
  (( auth_score<0 )) && auth_score=0

  dup_score=$dup_ratio

  quality_score=$(( quality_ratio * 100 / QUALITY_TARGET ))
  (( quality_score>100 )) && quality_score=100
  (( quality_score<0 )) && quality_score=0

  total_div_delta=$(( div_main_delta + div_dev_delta ))
  if (( total_div_delta <= DIVERGENCE_TOL )); then
    div_score=100
  else
    div_score=$((100 - ((total_div_delta - DIVERGENCE_TOL) * 3)))
    (( div_score<0 )) && div_score=0
  fi

  contrib_score=$contrib_ratio
  (( contrib_score>100 )) && contrib_score=100
  (( contrib_score<0 )) && contrib_score=0

  total_score=$(( (linear_score*20 + auth_score*10 + dup_score*10 + quality_score*25 + div_score*15 + contrib_score*20) / 100 ))
  (( total_score>100 )) && total_score=100
  (( total_score<0 )) && total_score=0
fi


# ===============================================================
# Helpers for printing
# ===============================================================
MAX_LABEL_WIDTH=$(printf "%s\n" \
  "Total commits:" \
  "Merge commits (total, all types):" \
  "  ├─ Merges with ≥2 parents------------" \
  "  │    ├─ PR-based merges--------------" \
  "  │    ├─ Manual merges----------------" \
  "  │" \
  "  └─ Fast-forward PR merges (1 parent):" \
  "Multi-parent:" \
  "Contributors:" \
  "Duplicate trees:" \
  "Non-semantic:" \
  "Unsigned commits:" \
  "Divergence (ahead / behind):" \
  "  ├─ main:" \
  "  ├─ dev:" \
  "Overall branch health:" \
  | awk '{ if(length>max) max=length } END { print (max>50)?50:max }')


print_metric() {
  local label="$1" value="$2"
  printf "%s%-${MAX_LABEL_WIDTH}s%s %s\n" \
    "$LABEL_DEFAULT" "$label" "$RESET" "$value"
}

# ===============================================================
# Reporting basic metrics and merge breakdown
# ===============================================================
print_separator
print_metric "Total commits:" "$total_commits"

if $VERBOSE_FLAG; then
  printf "%s\n" "$log_cache" | awk -F"$SEP" \
    -vY="$YELLOW" -vC="$CYAN" -vR="$RESET" '
  {
    msg=$6
    if(length(msg) > 50) msg=substr(msg,1,50)"..."
    printf "  " Y "%-9.9s" R " | %-10s | " C "%-30s" R " | %s\n",
           $1, $4, $2, msg
  }'
fi

print_separator

print_metric "Merge commits (total, all types):" "$merge_commits"
print_metric "  ├─ Merges with ≥2 parents------------" "$total_merges"

# --- PR-based merges ---
print_metric "  │    ├─ PR-based merges--------------" "$pr_merges"
if $VERBOSE_FLAG && (( pr_merges > 0 )); then
  printf "%s\n" "$log_cache" | awk -F"$SEP" \
    -vY="$YELLOW" -vC="$CYAN" -vR="$RESET" -vRD="$RED" -vP="$LABEL_DEFAULT" '
    {
      split($5,p," ");
      if(length(p) >= 2 && $6 ~ /[Mm]erged[[:space:]]PR/){
        short1=substr(p[1],1,9);
        short2=substr(p[2],1,9);
        msg=$6; if(length(msg)>50) msg=substr(msg,1,50)"...";
        printf P"  │    │  "Y"%-9.9s"R" | %-10s | "C"%-30s"R" | "RD"%s → %s"R" | %s\n",
               substr($1,1,9), $4, $2, short2, short1, msg;
      }
    }'
fi

# --- Manual merges ---
print_metric "  │    ├─ Manual merges----------------" "$manual_merges"
if $VERBOSE_FLAG && (( manual_merges > 0 )); then
  printf "%s\n" "$log_cache" | awk -F"$SEP" \
    -vY="$YELLOW" -vC="$CYAN" -vR="$RESET" -vRD="$RED" -vP="$LABEL_DEFAULT" '
    {
      split($5,p," ");
      if(length(p) >= 2 && $6 !~ /[Mm]erged[[:space:]]PR/){
        short1=substr(p[1],1,9);
        short2=substr(p[2],1,9);
        msg=$6; if(length(msg)>50) msg=substr(msg,1,50)"...";
        printf P"  │    │  "Y"%-9.9s"R" | %-10s | "C"%-30s"R" | "RD"%s → %s"R" | %s\n",
               substr($1,1,9), $4, $2, short2, short1, msg;
      }
    }'
fi

# --- Fast-forward PR merges ---
print_metric "  │"
print_metric "  └─ Fast-forward PR merges (1 parent):" "$ff_merges"

if $VERBOSE_FLAG && (( ff_merges > 0 )); then
  printf "%s\n" "$log_cache" | awk -F"$SEP" \
    -vY="$YELLOW" -vC="$CYAN" -vR="$RESET" -vP="$LABEL_DEFAULT" '
    $6 ~ /[Mm]erged[[:space:]]PR/ && $5 !~ / / {
      msg=$6
      if (length(msg)>50) msg=substr(msg,1,50)"..."
      # Two-space indent to align with “Fast-forward”
      printf P"     "Y"%-9.9s"R" | %-10s | "C"%-30s"R" | %s\n",
             $1,$4,$2,msg
    }'
fi






print_separator

# --- Multi-parent commits (≥2 parents) ---
multi_parent_calc=$(git --no-pager log "$RANGE_SPEC" --pretty="%H %P" | awk '{if (NF>=3) c++} END{print c+0}')
print_metric "Multi-parent:" "$multi_parent_calc"

if $VERBOSE_FLAG && (( multi_parent_calc > 0 )); then
  declare -A merges_map
  while read -r m; do merges_map["$m"]=1; done < <(git rev-list --merges "$RANGE_SPEC")

  git --no-pager log "$RANGE_SPEC" --topo-order --date=short \
  --pretty="%H${SEP}%ad${SEP}%an${SEP}%P${SEP}%s" |
  while IFS="$SEP" read -r full d a parents s; do
    h="${full:0:9}"
    read -ra p <<< "$parents"
    (( ${#p[@]} < 2 )) && continue

    short_parents=""
    for ph in "${p[@]}"; do short_parents+="${ph:0:9},"; done
    short_parents="${short_parents%,}"

    short_msg="${s:0:50}"
    [ ${#s} -gt 50 ] && short_msg="${short_msg}..."

    if [[ -n "${merges_map[$full]:-}" ]]; then
      color_tag="$YELLOW"
    else
      color_tag="$ORANGE"
    fi

    printf "  ${color_tag}%-9s${RESET} | %-10s | ${CYAN}%-30s${RESET} | ${RED}%s${RESET} | %s\n" \
      "$h" "$d" "$a" "$short_parents" "$short_msg"
  done
fi

print_separator

# ---------------- Contributors ----------------
print_metric "Contributors:" "$authors"
if $VERBOSE_FLAG; then
  echo
  printf "%s\n" "$log_cache" | awk -F"$SEP" '
    {
      email=$3; gsub(/^[ \t]+|[ \t]+$/,"",email)
      parents=$5; subject=$6
      total[email]++

      n=split(parents,arr," ")
      if(n>=2 && subject !~ /[Mm]erged[[:space:]]PR/) badmerge[email]++

      if(subject !~ /^(feat|fix|chore|docs|refactor|test|ci|perf)(\([^)]+\))?:/ &&
         subject !~ /[Mm]erge( |d PR)/)
        nonsem[email]++
    }
    END {
      total_contam=0
      for(e in total){
        t=total[e]; if(t==0)t=1
        m=badmerge[e]+0
        n=nonsem[e]+0
        c=((m+n)/t)*100; if(c>100)c=100
        contam[e]=c
        total_contam+=c
      }
      for(e in total)
        printf "%s\t%d\t%d\t%d\t%.2f\t%.6f\n", e,total[e],badmerge[e]+0,nonsem[e]+0,contam[e],total_contam
    }' |
  sort -t$'\t' -k5,5nr |
  awk -F'\t' -vRED="$RED" -vORANGE="$ORANGE" -vYELLOW="$YELLOW" -vGREEN="$GREEN" -vRESET="$RESET" '
    BEGIN {
      header_fmt="  %-4s %-40s %-8s %-11s %-8s %-9s %-8s\n"
      row_fmt="  %3d. %s%-40s%s %-8d %-11d %-8d %6.0f%% %8.1f%%%s\n"
      printf header_fmt,"Rank","Email","Commits","BadMerges","NonSem","Contam%","Global%"
      rank=1
    }
    {
      e=$1; t=$2; m=$3; n=$4; c=$5; total=$6
      g=(total>0)?c/total*100:0
      if(c>100)c=100; if(g>100)g=100
      col=GREEN; if(c>=25)col=YELLOW; if(c>=50)col=ORANGE; if(c>=75)col=RED
      printf row_fmt,rank++,col,e,RESET,t,m,n,c,g,RESET
    }'
  echo

  if (( dup_trees > 0 )); then
    echo
    echo "Nota: Las métricas siguen NIST SSDF, OWASP SAMM e ISO 25010."
    echo "-- Contam% = ((BadMerges + NonSem) / Commits) × 100 → mide la contaminación individual."
    echo "-- Global% = (Contam% / Σ Contam%) × 100 → peso relativo del autor en la contaminación total."
  fi
fi

# ---------------- Remaining Metrics ----------------
print_separator

dup_tree_groups=$(git log "$RANGE_SPEC" --pretty="%T" | sort | uniq -d | wc -l)
print_metric "Duplicate trees:" "$dup_tree_groups"

if $VERBOSE_FLAG && (( dup_tree_groups > 0 )); then
  echo
  git log "$RANGE_SPEC" --reverse --pretty=format:"%H${SEP}%T${SEP}%ad${SEP}%an${SEP}%s" --date=short |
    awk -F"$SEP" -vY="$YELLOW" -vC="$CYAN" -vG="$GREEN" -vR="$RESET" '
    {
      commit = substr($1,1,9)
      treehash = $2
      date = $3
      author = $4
      msg = $5
      if (length(msg) > 50) msg = substr(msg,1,50)"..."

      entry = sprintf("  %-10s | "Y"%-7s"R" | %-22s | %s",
                      date, commit, author, msg)
      commits[treehash] = commits[treehash] entry "\n"

      if (!(treehash in root_commit)) root_commit[treehash] = commit
      count[treehash]++
    }
    END {
      first_group = 1
      for (t in commits) {
        if (count[t] > 1) {
          if (!first_group) print ""
          first_group = 0

          short_t = substr(t,1,9)
          print C "Tree:" R " " C short_t R

          split(commits[t], lines, "\n")
          for (i in lines) {
            if (length(lines[i]) == 0) continue
            if (index(lines[i], root_commit[t]) > 0)
              gsub(root_commit[t], G root_commit[t] R, lines[i])
            print lines[i]
          }
        }
      }
      print ""
    }'
fi

print_separator

print_metric "Non-semantic:" "$non_semantic"
print_metric "Unsigned commits:" "$unsigned"

print_metric "Divergence (ahead / behind):" ""
printf "  %-20s | %-7s | %-7s | %-40s\n" "Reference" "Ahead" "Behind" "Interpretation"

interpret_divergence() {
  local ref=$1 ahead=$2 behind=$3
  local msg=""
  if (( ahead == 0 && behind == 0 )); then
    msg="Aligned with $ref"
  else
    if (( ahead > 0 && behind > 0 )); then
      msg="You are ${GREEN}${ahead}${RESET} ahead of and ${RED}${behind}${RESET} behind $ref"
    elif (( ahead > 0 )); then
      msg="You are ${GREEN}${ahead}${RESET} ahead of $ref"
    elif (( behind > 0 )); then
      msg="You are ${RED}${behind}${RESET} behind $ref"
    fi
  fi
  echo "$msg"
}



printf "  %-20s | %-7d | %-7d | %s\n" \
  "main" "$div_main_ahead" "$div_main_behind" "$(interpret_divergence 'main' "$div_main_ahead" "$div_main_behind")"

printf "  %-20s | %-7d | %-7d | %s\n" \
  "dev" "$div_dev_ahead" "$div_dev_behind" "$(interpret_divergence 'dev' "$div_dev_ahead" "$div_dev_behind")"

# --- Global branch resolver (moved outside loop) ---
resolve_branch_ref() {
  local b=$1
  [[ -z "$b" ]] && { echo ""; return; }
  if git show-ref --verify --quiet "refs/heads/$b"; then
    echo "$b"
  elif git show-ref --verify --quiet "refs/remotes/origin/$b"; then
    echo "origin/$b"
  elif git show-ref --verify --quiet "refs/remotes/$b"; then
    echo "$b"
  else
    echo ""
  fi
}

echo
print_section "Branch Lineage Comparison (${CORE_BRANCHES[*]} [+ feature]) — Topologically ordered"
echo
current_branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")

# Ensure core branches exist locally if they exist remotely
for b in "${CORE_BRANCHES[@]}"; do
  if ! git show-ref --verify --quiet "refs/heads/$b" &&
     git show-ref --verify --quiet "refs/remotes/origin/$b"; then
    git switch -c "$b" --track "origin/$b" >/dev/null 2>&1 || true
  fi
done


[[ -n "$current_branch" ]] && git switch "$current_branch" >/dev/null 2>&1 || true

# Determine whether BRANCH is already part of the core set
is_core_branch=false
for core_b in "${CORE_BRANCHES[@]}"; do
  if [[ "$BRANCH" == "$core_b" ]]; then
    is_core_branch=true
    break
  fi
done

feature_label=""
if ! $is_core_branch; then
  feature_label="$BRANCH"
fi

add_or_placeholder() {
  local name=$1
  local label=$2
  if git show-ref --verify --quiet "refs/heads/$name" ||
     git show-ref --verify --quiet "refs/remotes/origin/$name"; then
    col_labels+=("$label")
    col_branches+=("$name")
  else
    col_labels+=("$label (missing)")
    col_branches+=("__missing_${name//\//_}__")
  fi
}

col_labels=()
col_branches=()

# Add core branches dynamically
for core_b in "${CORE_BRANCHES[@]}"; do
  add_or_placeholder "$core_b" "$core_b"
done

branch_exists() {
  git show-ref --verify --quiet "refs/heads/$1" || \
  git show-ref --verify --quiet "refs/remotes/origin/$1"
}



if [[ "$feature_label" != "" ]]; then
  add_or_placeholder "$feature_label" "$feature_label"
fi

num_cols=${#col_labels[@]}
col_w=18

sep_len=$(( num_cols * (col_w + 1) ))
printf -v sep_line '%*s' "$sep_len" ''
sep_line=${sep_line// /─}

printf "%s" "$CYAN"

declare -A parts_by_col
max_parts=0

for i in "${!col_labels[@]}"; do
  label="${col_labels[$i]}"

  # First split on '/'
  IFS='/' read -ra raw_parts <<<"$label"
  expanded=()

  for seg in "${raw_parts[@]}"; do
    # Split on '_' BUT keep the underscore attached to the segment
    if [[ "$seg" == *"_"* ]]; then
      # For example: int_temporary → int_ temporary
      while [[ "$seg" == *"_"* ]]; do
        prefix="${seg%%_*}_"
        expanded+=( "$prefix" )
        seg="${seg#*_}"
      done
      # Append final remainder (only if non-empty)
      [[ -n "$seg" ]] && expanded+=( "$seg" )
    else
      # segment has no underscores
      expanded+=( "$seg" )
    fi
  done

  parts_by_col[$i]="${expanded[*]}"

  # Track max number of rows
  (( ${#expanded[@]} > max_parts )) && max_parts=${#expanded[@]}
done

(( max_parts < 3 )) && max_parts=3

for (( line=0; line<max_parts; line++ )); do
  printf "  "
  for i in "${!col_labels[@]}"; do
    IFS=' ' read -ra parts <<<"${parts_by_col[$i]}"
    text="${parts[$line]:-}"
    printf "%-*s " "$col_w" "$text"
  done
  printf "\n"
done

printf "%s" "$RESET"
printf "%s%s%s\n" "$LABEL_DEFAULT" "$sep_line" "$RESET"


# helper: get short head hash for branch
get_head_short() {
  local b=$1
  local ref
  ref=$(resolve_branch_ref "$b")
  [[ -z "$ref" ]] && { echo "________"; return; }
  git rev-parse --short=8 "$ref" 2>/dev/null || echo "________"
}

# collect head hashes (or placeholder "________" for missing branches)
declare -a head_hashes=()
for b in "${col_branches[@]}"; do
  if [[ "$b" == __missing_*__ ]]; then
    head_hashes+=( "________" )
  else
    head_hashes+=( "$(get_head_short "$b")" )
  fi
done

# count how many columns are REAL branches (not __missing_*)
real_cols=0
for b in "${col_branches[@]}"; do
  [[ "$b" == __missing_*__ ]] && continue
  ((real_cols++))
done

# build frequency map for real head hashes (ignore placeholders and missing cols)
declare -A head_count=()
for idx in "${!col_branches[@]}"; do
  branch_name="${col_branches[$idx]}"
  hash_val="${head_hashes[$idx]}"

  # skip placeholders and dummy/missing cols
  if [[ "$branch_name" == __missing_*__ ]]; then
    continue
  fi
  if [[ "$hash_val" == "________" ]]; then
    continue
  fi

  (( head_count["$hash_val"]++ )) || true
done

# choose a color for each HEAD cell
get_head_color() {
  local idx="$1"
  local branch_name="${col_branches[$idx]}"
  local commit="${head_hashes[$idx]}"

  # missing branch -> neutral
  if [[ "$branch_name" == __missing_*__ ]]; then
    echo "$RESET"
    return
  fi

  # placeholder/no hash -> neutral
  if [[ "$commit" == "________" || "$commit" == "-" ]]; then
    echo "$RESET"
    return
  fi

  local count="${head_count[$commit]:-0}"

  if (( count == real_cols )); then
    echo "$GREEN"     # every real branch shares this HEAD hash
  elif (( count >= 2 )); then
    echo "$YELLOW"    # shared by multiple real branches
  else
    echo "$RED"       # unique to this branch only
  fi
}

# print HEAD row with 2-phase spacing:
#   - first cell printed directly after "HEAD → "
#   - custom indent to align column 2
#   - remaining cells printed in fixed-width blocks (col_w)

HEAD_PREFIX="HEAD → "
first_hash="${head_hashes[0]:-________}"
prefix_len_bytes=${#HEAD_PREFIX}
prefix_disp_len=$(( prefix_len_bytes ))

first_len=${#first_hash}

# we want column 2 in the HEAD row to start at the same place column 2
# starts in the matrix rows. Matrix rows look like:
#   "  " + [col0 padded to col_w] + " " + [col1 ...]
# so column 2 start offset = 2 + col_w + 1
target_col2_start=$(( 2 + col_w + 1 ))

indent1=$(( target_col2_start - (prefix_disp_len + first_len) ))
(( indent1 < 1 )) && indent1=1

# print prefix + first hash (with its color)
color0="$(get_head_color 0)"
printf "%s%s%s%s" "$HEAD_PREFIX" "$color0" "$first_hash" "$RESET"

# print the custom indent1 spaces
printf "%*s" "$indent1" ""

# now print remaining columns (index 1..end) using normal fixed-width layout
for (( i=1; i<${#head_hashes[@]}; i++ )); do
  color="$(get_head_color "$i")"
  printf "%s%-*s%s " "$color" "$col_w" "${head_hashes[$i]}" "$RESET"
done
printf "\n"

# separator again before matrix body
printf "%s%s%s\n" "$LABEL_DEFAULT" "$sep_line" "$RESET"


# We'll create associative arrays map_0, map_1, ... and remember their names.
map_names=()
for idx in "${!col_branches[@]}"; do
  declare -gA "map_$idx=()"
  map_names+=("map_$idx")
  branch_name="${col_branches[$idx]}"

  if [[ "$branch_name" == __missing_*__ ]]; then
    eval "map_${idx}[\"__placeholder__\"]=1"
    continue
  fi
    log_ref="$(resolve_branch_ref "$branch_name")"
    if [[ -n "$log_ref" ]]; then
      mapfile -t cache_commit_list < <(
          git rev-list --topo-order --abbrev-commit --abbrev=8 "$log_ref" 2>/dev/null
      )
      for h in "${cache_commit_list[@]}"; do
          [[ -n "$h" ]] && eval "map_${idx}[\"$h\"]=1"
      done
    else
      eval "map_${idx}[\"__placeholder__\"]=1"
    fi
done


# -------------------------------------------------
# Gather unified topo-ordered commit list (deduped)
# -------------------------------------------------
# Filter out dummy placeholders so git rev-list doesn't abort
valid_branches=()
for b in "${col_branches[@]}"; do
  [[ "$b" == __missing_*__ || -z "$b" ]] && continue
  ref="$(resolve_branch_ref "$b")"
  [[ -n "$ref" ]] && valid_branches+=("$ref")
done

mapfile -t all_commits < <(
  git rev-list --topo-order --abbrev-commit --abbrev=8 \
    "${valid_branches[@]}" 2>/dev/null | awk '!seen[$0]++'
)

# -------------------------------------------------
# Print commit presence matrix
# Row coloring rule:
#   shared_count = #columns where commit is present (not "-")
#   shared_count == 0 → neutral
#   shared_count == 1 → RED
#   else → YELLOW
# -------------------------------------------------

for h in "${all_commits[@]}"; do
  [[ -z "$h" ]] && continue
  declare -a row_cells=()
  for idx in "${!col_branches[@]}"; do
    branch_name="${col_branches[$idx]}"
    if [[ "$branch_name" == __missing_*__ ]]; then
      # always fill with dash for dummy sync column
      row_cells+=( "-" )
      continue
    fi
    eval "present=\${map_${idx}[\"$h\"]+x}"
    if [[ -n "$present" ]]; then
      row_cells+=( "$h" )
    else
      row_cells+=( "-" )
    fi
  done


  # calculate shared_count
  shared_count=0
  for cell in "${row_cells[@]}"; do
    [[ "$cell" != "-" ]] && ((shared_count++))
  done



  if (( shared_count == 0 )); then
    row_color="$RESET"
  elif (( shared_count == 1 )); then
    row_color="$RED"
  elif (( shared_count == real_cols )); then
    # all real branches have this commit → mark green
    row_color="$GREEN"
  else
    row_color="$YELLOW"
  fi


  # print row
  printf "  "
  for i in "${!row_cells[@]}"; do
    cell="${row_cells[$i]}"
    # if this branch doesn't have the commit, force neutral color
    if [[ "$cell" == "-" ]]; then
      printf "%s%-*s%s " "$RESET" "$col_w" "$cell" "$RESET"
    else
      printf "%s%-*s%s " "$row_color" "$col_w" "$cell" "$RESET"
    fi
  done
  printf "\n"
done

resolve_tree_ref() {
  local ref="$1"

  # Prefer local branch if it exists
  if git show-ref --verify --quiet "refs/heads/$ref"; then
    git rev-parse "refs/heads/$ref^{tree}" 2>/dev/null && return
  fi

  # Then try origin/<ref>
  if git show-ref --verify --quiet "refs/remotes/origin/$ref"; then
    git rev-parse "refs/remotes/origin/$ref^{tree}" 2>/dev/null && return
  fi

  # Nothing found
  echo ""
}


print_section "Tree Equivalence & Squash Verification"




# Missing branch diagnostics
main_missing=false
dev_missing=false

[[ -z "$tree_main" ]] && main_missing=true
[[ -z "$tree_dev"  ]] && dev_missing=true

# Color equivalence only if both main and dev exist
if ! $main_missing && ! $dev_missing; then
  if [[ -n "$tree_rel" && "$tree_main" == "$tree_rel" && "$tree_main" == "$tree_dev" ]]; then
    color_main_t=$GREEN; color_rel_t=$GREEN; color_dev_t=$GREEN
  elif [[ "$tree_main" == "$tree_rel" ]]; then
    color_main_t=$GREEN; color_rel_t=$GREEN; color_dev_t=$RED
  elif [[ "$tree_main" == "$tree_dev" ]]; then
    color_main_t=$GREEN; color_rel_t=$RED; color_dev_t=$GREEN
  else
    color_main_t=$RED; color_rel_t=$RED; color_dev_t=$RED
  fi
else
  color_main_t=$RED
  color_rel_t=$RED
  color_dev_t=$RED
fi

# Pretty-print with missing markers
pretty_main=${tree_main:-"(missing)"}
pretty_rel=${tree_rel:-"(missing)"}
pretty_dev=${tree_dev:-"(missing)"}
pretty_feat=${tree_feat:-"(missing)"}

printf "  %-30s %s%s%s\n" "main tree:"              "$color_main_t" "$pretty_main" "$RESET"
printf "  %-30s %s%s%s\n" "dev tree:"           "$color_dev_t"  "$pretty_dev"  "$RESET"

if ! $is_core; then
  printf "  %-30s %s%s%s\n" "$BRANCH tree:"             "$CYAN"         "$pretty_feat" "$RESET"
fi




# Feature-branch tree comparison (safe hash-based)
if [[ "$main_missing" == false && "$dev_missing" == false ]] && \
   [[ "$BRANCH" != "main" && "$BRANCH" != "dev" ]]; then

  echo
  echo -e "  ${LABEL_DEFAULT}Feature Branch Comparison:${RESET}"

  if [[ "$tree_feat" == "$tree_dev" ]]; then
    echo -e "  ${GREEN}${GREEN}✓${RESET} ${YELLOW}$BRANCH${RESET}${GREEN} tree matches ${YELLOW}dev${RESET}${GREEN} — ready for merge.${RESET}"

  elif [[ "$tree_feat" == "$tree_main" ]]; then
    echo -e "  ${YELLOW}⚑ ${YELLOW}$BRANCH${RESET}${YELLOW} tree matches ${YELLOW}main${RESET}${YELLOW} — possibly stale.${RESET}"

  else
    echo -e "  ${RED}✗ ${YELLOW}$BRANCH${RESET}${RED} tree diverges — rebase or update recommended.${RESET}"
  fi
fi


print_separator
# ---------------- Health Summary ----------------
if (( total_score >= 90 )); then verdict="EXCELLENT (≥90%)"; verdict_color=$GREEN
elif (( total_score >= 70 )); then verdict="MODERATE (70–89%)"; verdict_color=$YELLOW
elif (( total_score >= 50 )); then verdict="WEAK (50–69%)"; verdict_color=$ORANGE
else verdict="POOR (<50%)"; verdict_color=$RED; fi

c=$(color_for_score "$total_score")
label="Overall branch health:"; label_len=25
printf "%s%-${label_len}s %3d%%%s  %s%s%s\n" \
  "$c" "$label" "$total_score" "$RESET" "$verdict_color" "$verdict" "$RESET"

print_separator

cd "$PREV_PWD" 2>/dev/null || true
