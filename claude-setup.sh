#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES="${SCRIPT_DIR}/templates"

WIKI=false
WIKI_EXPLICIT=false
INTERNALS=false
INTERNALS_EXPLICIT=false
PROJECT_NAME=""
PROJECTS_DIR=""
REPO_URL=""

die()  { echo "error: $*" >&2; exit 1; }
warn() { echo "warn:  $*"; }

usage() {
   cat <<EOF
Usage: claude-setup.sh --project <name> [options]

Required:
  --project <name>          Project wrapper name (e.g. data-quality)

Options:
  --directory <path>        Base directory for projects
  --repo <url>              Git repository URL (SSH or HTTPS)
  --wiki=true|false         Enable wiki directory [default: false]
  --internals=true|false    Expose Claude Code's internal state [default: false]
  --help
EOF
  exit 0
}

parse_args() {
  [[ $# -eq 0 ]] && usage
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project)            PROJECT_NAME="$2"; shift 2 ;;
      --project=*)          PROJECT_NAME="${1#*=}"; shift ;;
      --directory)          PROJECTS_DIR="$2"; shift 2 ;;
      --directory=*)        PROJECTS_DIR="${1#*=}"; shift ;;
      --repo)               REPO_URL="$2"; shift 2 ;;
      --repo=*)             REPO_URL="${1#*=}"; shift ;;
      --wiki=true)          WIKI=true;  WIKI_EXPLICIT=true; shift ;;
      --wiki=false)         WIKI=false; WIKI_EXPLICIT=true; shift ;;
      --internals=true)     INTERNALS=true; INTERNALS_EXPLICIT=true; shift ;;
      --internals=false)    INTERNALS=false; INTERNALS_EXPLICIT=true; shift ;;
      --help|-h)            usage ;;
      *) die "Unknown argument: $1" ;;
    esac
  done
}

validate() {
  [[ -n "$PROJECT_NAME" ]] || die "--project is required"

  echo "$PROJECT_NAME" | grep -qE '^[a-zA-Z0-9][a-zA-Z0-9_-]*[a-zA-Z0-9]$|^[a-zA-Z0-9]$' \
    || die "Invalid project name '$PROJECT_NAME'."

  command -v docker &>/dev/null || die "Docker not found in PATH"
  docker info &>/dev/null 2>&1  || die "Docker daemon is not running"
  command -v setfacl &>/dev/null || die "setfacl not found — install the 'acl' package and retry"

  [[ -f "${TEMPLATES}/Dockerfile" ]] || die "templates/Dockerfile not found"
  [[ -f "${TEMPLATES}/docker-compose.yml" ]] || die "templates/docker-compose.yml not found"
  [[ -f "${TEMPLATES}/settings.json" ]] || die "templates/settings.json not found"
  [[ -f "${TEMPLATES}/CLAUDE.md" ]] || warn "templates/CLAUDE.md not found. Agent may lack baseline rules."

  if [[ "$WIKI" == true ]]; then
    [[ -f "${TEMPLATES}/wiki-management.md" ]] || die "templates/wiki-management.md not found"
    [[ -f "${TEMPLATES}/wiki-bootstrap.md" ]] || die "templates/wiki-bootstrap.md not found"
  fi
}

grant_host_access() {
  local dir="$1"
  setfacl -R -m u:"$(whoami)":rwx "$dir"
  setfacl -R -d -m u:"$(whoami)":rwx "$dir"
}

prompt_if_missing() {
  if [[ -z "$PROJECTS_DIR" ]]; then
    local default="/home/$(whoami)/projects"
    echo -n "Projects directory [${default}]: "
    read -r input
    PROJECTS_DIR="${input:-$default}"
  fi

  if [[ "$WIKI_EXPLICIT" == false ]]; then
    echo -n "Set up wiki directory? [y/N]: "
    read -r input
    [[ "$input" =~ ^[Yy]$ ]] && WIKI=true
  fi

  if [[ "$INTERNALS_EXPLICIT" == false ]]; then
    echo -n "Expose Claude Code's internal files (history, file-history, paste-cache)? [y/N]: "
    read -r input
    [[ "$input" =~ ^[Yy]$ ]] && INTERNALS=true
  fi
}

container_name() {
  local prefix="$1" name="$2" dir="$3"
  local hash
  hash=$(echo "$dir" | md5sum | cut -c1-6)
  echo "${prefix}${name}-${hash}"
}

setup_git() {
  local dir="$1"
  cd "$dir"

  if [[ -n "$REPO_URL" ]]; then
    git clone "$REPO_URL" . --quiet
    echo "git:             cloned ${REPO_URL}"
  else
    git init --quiet
    echo "git:             initialized empty repository"
  fi

  mkdir -p .git/info
  echo "CLAUDE.local.md" >> .git/info/exclude
}

write_infra() {
  local dir="$1" repo_dir="$2" wiki_dir="$3" config_dir="$4" memory_sessions_dir="$5" internals_dir="$6" name="$7"

  mkdir -p "$dir"
  local cname
  cname=$(container_name "CLAUDE_" "$name" "$repo_dir")

  cp "${TEMPLATES}/Dockerfile" "${dir}/Dockerfile"

  sed -e "s|{{CONTAINER_NAME}}|${cname}|g" \
      -e "s|{{PROJECT_NAME}}|${name}|g" \
      -e "s|{{REPO_DIR}}|${repo_dir}|g" \
      -e "s|{{CONFIG_DIR}}|${config_dir}|g" \
      -e "s|{{MEMORY_SESSIONS_DIR}}|${memory_sessions_dir}|g" \
      "${TEMPLATES}/docker-compose.yml" > "${dir}/docker-compose.yml"

  if [[ "$WIKI" == true ]]; then
    sed -i.bak "s|{{WIKI_MOUNT}}|- ${wiki_dir}:/root/.claude/wiki\\
      - ${config_dir}/wiki-management.md:/root/.claude/wiki-management.md|g" "${dir}/docker-compose.yml"
  else
    sed -i.bak "/{{WIKI_MOUNT}}/d" "${dir}/docker-compose.yml"
  fi
  rm -f "${dir}/docker-compose.yml.bak"

  if [[ "$INTERNALS" == true ]]; then
    sed -i.bak "s|{{INTERNALS_MOUNT}}|- ${internals_dir}/user-messages/history.jsonl:/root/.claude/history.jsonl\\
      - ${internals_dir}/file-history:/root/.claude/file-history\\
      - ${internals_dir}/paste-cache:/root/.claude/paste-cache|g" "${dir}/docker-compose.yml"
  else
    sed -i.bak "/{{INTERNALS_MOUNT}}/d" "${dir}/docker-compose.yml"
  fi
  rm -f "${dir}/docker-compose.yml.bak"

  cp "${TEMPLATES}/settings.json" "${config_dir}/settings.json"
  cp "${TEMPLATES}/CLAUDE.md" "${config_dir}/CLAUDE.md"

  if [[ "$WIKI" == true ]]; then
    cp "${TEMPLATES}/wiki-management.md" "${config_dir}/wiki-management.md"
    { echo ""; echo "@./wiki-management.md"; } >> "${config_dir}/CLAUDE.md"
    sed -i.bak 's|"Read(cwd/\*\*)",|"Read(cwd/\*\*)", "Read(/wiki/**)",|' "${config_dir}/settings.json"
    rm -f "${config_dir}/settings.json.bak"
    cp "${TEMPLATES}/wiki-bootstrap.md" "${wiki_dir}/wiki-bootstrap.md"
  fi
}

main() {
  parse_args "$@"
  prompt_if_missing
  validate

  PROJECTS_DIR="${PROJECTS_DIR%/}"
  local base_dir="${PROJECTS_DIR}/${PROJECT_NAME}"

  local repo_dir="${base_dir}/repo"
  local wiki_dir="${base_dir}/wiki"
  local config_dir="${base_dir}/config"
  local memory_sessions_dir="${base_dir}/memory-and-sessions"
  local internals_dir="${base_dir}/internals"
  local infra_dir="${base_dir}/infra"

  [[ -d "$base_dir" ]] && die "Already exists: ${base_dir}"

  mkdir -p "$repo_dir" "$config_dir" "$memory_sessions_dir"
  grant_host_access "$memory_sessions_dir"

  echo "repo:            ${repo_dir}"
  setup_git "$repo_dir"
  grant_host_access "$repo_dir"

  if [[ "$WIKI" == true ]]; then
    mkdir -p "$wiki_dir"
    grant_host_access "$wiki_dir"
    echo "wiki:            ${wiki_dir} (Unified access enabled)"
  fi

  if [[ "$INTERNALS" == true ]]; then
    mkdir -p "$internals_dir/user-messages" "$internals_dir/file-history" "$internals_dir/paste-cache"
    touch "$internals_dir/user-messages/history.jsonl"
    grant_host_access "$internals_dir"
    echo "internals:       ${internals_dir} (Internal state exposed)"
  fi

  write_infra "$infra_dir" "$repo_dir" "$wiki_dir" "$config_dir" "$memory_sessions_dir" "$internals_dir" "$PROJECT_NAME"
  
  echo "infra:           ${infra_dir}"
  echo "config:          ${config_dir}"
  echo "memory-and-sessions: ${memory_sessions_dir}"

  echo ""
  echo "Setup complete. To get started:"
  echo ""
  echo "  cd ${infra_dir}"
  echo "  docker compose up -d --build"
  echo "  docker compose exec -it claude claude"
  echo ""
}

main "$@"