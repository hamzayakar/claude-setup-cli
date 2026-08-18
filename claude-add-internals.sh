#!/usr/bin/env bash
set -euo pipefail

PROJECT_NAME=""
PROJECTS_DIR=""

die()  { echo "error: $*" >&2; exit 1; }
warn() { echo "warn:  $*"; }

usage() {
   cat <<EOF
Usage: claude-add-internals.sh --project <name> [options]

Required:
  --project <name>          Name of the project to add internals to

Options:
  --directory <path>        Base directory where projects are located
  --help
EOF
  exit 0
}

parse_args() {
  [[ $# -eq 0 ]] && usage
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project)        PROJECT_NAME="$2"; shift 2 ;;
      --project=*)      PROJECT_NAME="${1#*=}"; shift ;;
      --directory)      PROJECTS_DIR="$2"; shift 2 ;;
      --directory=*)    PROJECTS_DIR="${1#*=}"; shift ;;
      --help|-h)        usage ;;
      *) die "Unknown argument: $1" ;;
    esac
  done
}

prompt_if_missing() {
  if [[ -z "$PROJECTS_DIR" ]]; then
    local default="/home/$(whoami)/projects"
    echo -n "Projects directory [${default}]: "
    read -r input
    PROJECTS_DIR="${input:-$default}"
  fi
}

grant_host_access() {
  local dir="$1"
  setfacl -R -m u:"$(whoami)":rwx "$dir"
  setfacl -R -d -m u:"$(whoami)":rwx "$dir"
}

main() {
  parse_args "$@"
  prompt_if_missing

  [[ -n "$PROJECT_NAME" ]] || die "--project is required"

  PROJECTS_DIR="${PROJECTS_DIR%/}"
  local base_dir="${PROJECTS_DIR}/${PROJECT_NAME}"
  local infra_dir="${base_dir}/infra"
  local internals_dir="${base_dir}/internals"
  local compose_file="${infra_dir}/docker-compose.yml"

  [[ -d "$base_dir" ]] || die "Project not found: ${base_dir}"
  [[ -d "$infra_dir" ]] || die "Infra directory not found: ${infra_dir}"

  if [[ -d "$internals_dir" ]]; then
    warn "An internals directory already exists in this project!"
    exit 0
  fi

  echo "1. Creating internals directory..."
  mkdir -p "$internals_dir/user-messages" "$internals_dir/file-history" "$internals_dir/paste-cache"
  touch "$internals_dir/user-messages/history.jsonl"
  
  grant_host_access "$internals_dir"

  echo "2. Updating docker-compose.yml..."
  if ! grep -q ":/root/.claude/history.jsonl" "$compose_file"; then
    sed -i.bak "s|:/root/.claude/projects/-workspace\$|:/root/.claude/projects/-workspace\\
      - ${internals_dir}/user-messages/history.jsonl:/root/.claude/history.jsonl\\
      - ${internals_dir}/file-history:/root/.claude/file-history\\
      - ${internals_dir}/paste-cache:/root/.claude/paste-cache|" "$compose_file"
    rm -f "${compose_file}.bak"
  fi

  echo "3. Restarting container..."
  cd "$infra_dir"
  docker compose down 2>/dev/null || true
  docker compose up -d

  echo ""
  echo "Successfully completed! Internals are now active in your project."
}

main "$@"