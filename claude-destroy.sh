#!/usr/bin/env bash
set -euo pipefail

PROJECT_NAME=""
PROJECTS_DIR=""
PURGE=false

die()  { echo "error: $*" >&2; exit 1; }
warn() { echo "warn:  $*"; }

usage() {
  cat <<EOF
Usage: claude-destroy.sh --project <name> [options]

Stops the project's container and removes its Docker volume(s).

Options:
  --directory <path>   Base directory for projects (same one used with claude-setup.sh)
  --purge              Also permanently delete the project's entire directory
                        (repo, config, wiki, memory-and-sessions, internals, infra).
                        Irreversible — prompts for confirmation.
  --help
EOF
  exit 0
}

parse_args() {
  [[ $# -eq 0 ]] && usage
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project)     PROJECT_NAME="$2"; shift 2 ;;
      --project=*)   PROJECT_NAME="${1#*=}"; shift ;;
      --directory)   PROJECTS_DIR="$2"; shift 2 ;;
      --directory=*) PROJECTS_DIR="${1#*=}"; shift ;;
      --purge)       PURGE=true; shift ;;
      --help|-h)     usage ;;
      *) die "Unknown argument: $1" ;;
    esac
  done
}

main() {
  parse_args "$@"
  [[ -n "$PROJECT_NAME" ]] || die "--project is required"
  [[ -n "$PROJECTS_DIR" ]] || PROJECTS_DIR="/home/$(whoami)/projects"
  PROJECTS_DIR="${PROJECTS_DIR%/}"

  local base_dir="${PROJECTS_DIR}/${PROJECT_NAME}"
  local infra_dir="${base_dir}/infra"

  [[ -d "$base_dir" ]] || die "No such project: ${base_dir}"

  if [[ -d "$infra_dir" ]]; then
    echo "Stopping container and removing Docker volume(s) for '${PROJECT_NAME}'..."
    (cd "$infra_dir" && docker compose down -v) || warn "docker compose down -v failed (is Docker running?) — continuing"
  else
    warn "${infra_dir} not found, skipping docker compose down -v"
  fi

  if [[ "$PURGE" == true ]]; then
    echo ""
    echo "This will PERMANENTLY delete: ${base_dir}"
    echo "(repo, config, wiki, memory-and-sessions, internals, infra — including the git repo itself)"
    echo -n "Type the project name (${PROJECT_NAME}) to confirm: "
    read -r confirm
    [[ "$confirm" == "$PROJECT_NAME" ]] || die "Confirmation did not match, aborted."
    rm -rf "$base_dir"
    echo "Deleted ${base_dir}"
  else
    echo "Container and volume(s) removed. Project files left in place at: ${base_dir}"
    echo "(run again with --purge to delete those too)"
  fi
}

main "$@"