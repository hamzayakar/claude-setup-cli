#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES="${SCRIPT_DIR}/templates"

PROJECT_NAME=""
PROJECTS_DIR=""

die()  { echo "error: $*" >&2; exit 1; }
warn() { echo "warn:  $*"; }

usage() {
  cat <<EOF
Usage: claude-add-wiki.sh --project <name> [options]

Required:
  --project <name>          Name of the project to add a wiki to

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
  local config_dir="${base_dir}/config"
  local wiki_dir="${base_dir}/wiki"
  local compose_file="${infra_dir}/docker-compose.yml"

  [[ -d "$base_dir" ]] || die "Project not found: ${base_dir}"
  [[ -d "$infra_dir" ]] || die "Infra directory not found: ${infra_dir}"
  [[ -d "$config_dir" ]] || die "Config directory not found: ${config_dir}"

  if [[ -d "$wiki_dir" ]]; then
    warn "A wiki directory already exists in this project!"
    exit 0
  fi

  echo "1. Creating wiki directory..."
  mkdir -p "$wiki_dir"
  grant_host_access "$wiki_dir"
  cp "${TEMPLATES}/wiki-bootstrap.md" "${wiki_dir}/wiki-bootstrap.md"

  echo "2. Updating docker-compose.yml..."
  if ! grep -q ":/root/.claude/wiki" "$compose_file"; then
    sed -i.bak "s|:/root/.claude/projects/-workspace\$|:/root/.claude/projects/-workspace\\
      - ${wiki_dir}:/root/.claude/wiki\\
      - ${config_dir}/wiki-management.md:/root/.claude/wiki-management.md|" "$compose_file"
    rm -f "${compose_file}.bak"
  fi
  
  echo "3. Wiring wiki rules into CLAUDE.md and settings.json..."
  cp "${TEMPLATES}/wiki-management.md" "${config_dir}/wiki-management.md"
  if ! grep -qF "@./wiki-management.md" "${config_dir}/CLAUDE.md" 2>/dev/null; then
    { echo ""; echo "@./wiki-management.md"; } >> "${config_dir}/CLAUDE.md"
  fi
  if ! grep -qF '"Read(/wiki/**)"' "${config_dir}/settings.json" 2>/dev/null; then
    sed -i.bak 's|"Read(cwd/\*\*)",|"Read(cwd/\*\*)", "Read(/wiki/**)",|' "${config_dir}/settings.json"
    rm -f "${config_dir}/settings.json.bak"
  fi

  echo "4. Restarting container..."
  cd "$infra_dir"
  docker compose down 2>/dev/null || true
  docker compose up -d

  echo ""
  echo "Successfully completed! Wiki is now active in your project."
  echo "No CLAUDE.md was overwritten — the wiki rules were appended as an import line."
}

main "$@"