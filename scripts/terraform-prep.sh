#!/bin/sh
# ==============================================================================
# terraform-prep.sh
#
# Sparse-clones a working directory from a git repository and runs
# 'terraform init -input=false' in that directory.
#
# For private repositories, authentication is handled via a GitHub Personal
# Access Token supplied through the GIT_TOKEN environment variable — nothing
# is ever hardcoded or written to disk. GIT_TOKEN is not required for public
# repositories.
#
# Requirements:
#   - git >= 2.25
#   - terraform
#   - Direct write access to /home/itential/terraform_spaces
#
# Usage (public repo):
#   terraform-prep.sh --repo <repo_url> --working-dir <path_within_repo>
#
# Usage (private repo):
#   export GIT_TOKEN="ghp_xxxxxxxxxxxxxxxxxxxx"
#   terraform-prep.sh --repo <repo_url> --working-dir <path_within_repo>
#
# Usage (cleanup):
#   terraform-prep.sh --cleanup --repo <repo_url>
#
# Example:
#   terraform-prep.sh \
#     --repo https://github.com/donnielpage/terraform-azure-infra \
#     --working-dir azure-infra/examples/basic
# ==============================================================================
set -eu

# ── Colour helpers ─────────────────────────────────────────────────────────────
# Colors are only applied when stdout is a terminal. When output is captured
# by automation (piped or redirected), plain text is used instead.
if [ -t 1 ]; then
  RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
else
  RED=''; GREEN=''; YELLOW=''; NC=''
fi
info()  { printf "${GREEN}[INFO]${NC}  %s\n" "$*"; }
warn()  { printf "${YELLOW}[WARN]${NC}  %s\n" "$*"; }
error() { printf "${RED}[ERROR]${NC} %s\n" "$*" >&2; }

# ── Argument parsing ───────────────────────────────────────────────────────────
REPO=""
WORKING_DIR=""
CLEANUP=false

usage() {
  printf "\n"
  printf "Usage: %s --repo <repo_url> --working-dir <path_within_repo>\n" "$(basename "$0")"
  printf "       %s --cleanup [true|false] --repo <repo_url>\n" "$(basename "$0")"
  printf "\n"
  printf "  --repo         Full HTTPS URL of the git repository to clone\n"
  printf "  --working-dir  Path within the cloned repo to run terraform init\n"
  printf "  --cleanup      Remove the cloned repo from /home/itential/terraform_spaces\n"
  printf "                 Accepts optional value: --cleanup true | --cleanup false\n"
  printf "\n"
  printf "Environment:\n"
  printf "  GIT_TOKEN      GitHub Personal Access Token (required for private repos only)\n"
  printf "\n"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --repo)        REPO="$2";        shift 2 ;;
    --working-dir) WORKING_DIR="$2"; shift 2 ;;
    --cleanup)
      case "${2:-}" in
        true|1)   CLEANUP=true;  shift 2 ;;
        false|0)  CLEANUP=false; shift 2 ;;
        --*|"")   CLEANUP=true;  shift 1 ;;
        *)        CLEANUP=true;  shift 2 ;;
      esac
      ;;
    --help|-h)     usage; exit 0 ;;
    *) error "Unknown argument: $1"; usage; exit 1 ;;
  esac
done

if [ -z "$REPO" ]; then
  error "--repo is required."
  usage; exit 1
fi

# ── Derive repo name from URL ──────────────────────────────────────────────────
REPO_CLEAN="${REPO%.git}"
REPO_NAME="$(basename "$REPO_CLEAN")"
REPO_HOST="$(echo "$REPO_CLEAN" | awk -F/ '{print $3}')"
REPO_PATH="$(echo "$REPO_CLEAN" | awk -F/ '{for(i=4;i<=NF;i++) printf "%s%s",$i,(i<NF?"/":""); print ""}')"

DEST_DIR="/home/itential/terraform_spaces"
FINAL_DEST="${DEST_DIR}/${REPO_NAME}"

# ── Cleanup mode ───────────────────────────────────────────────────────────────
if [ "$CLEANUP" = "true" ]; then
  if [ ! -d "$FINAL_DEST" ]; then
    warn "Nothing to clean up — ${FINAL_DEST} does not exist."
    exit 0
  fi
  info "Removing ${FINAL_DEST} ..."
  rm -rf "$FINAL_DEST"
  info "Cleanup complete."
  exit 0
fi

# ── Validate remaining required args ──────────────────────────────────────────
if [ -z "$WORKING_DIR" ]; then
  error "--working-dir is required."
  usage; exit 1
fi

# ── Preflight checks ───────────────────────────────────────────────────────────
if ! git --version >/dev/null 2>&1; then
  error "git is not installed or not on PATH."
  exit 1
fi

if ! terraform version >/dev/null 2>&1; then
  error "terraform is not installed or not on PATH."
  exit 1
fi

if [ ! -d "$DEST_DIR" ]; then
  error "Destination directory does not exist: ${DEST_DIR}"
  exit 1
fi

if [ ! -w "$DEST_DIR" ]; then
  error "Destination directory is not writable: ${DEST_DIR}"
  exit 1
fi

# ── Build clone URL ────────────────────────────────────────────────────────────
if [ -n "${GIT_TOKEN:-}" ]; then
  CLONE_URL="https://x-access-token:${GIT_TOKEN}@${REPO_HOST}/${REPO_PATH}"
  info "GIT_TOKEN detected — cloning with authentication."
else
  CLONE_URL="${REPO_CLEAN}.git"
  warn "GIT_TOKEN not set — cloning without authentication (public repos only)."
fi

# ── Temp workspace ─────────────────────────────────────────────────────────────
TEMP_DIR=$(mktemp -d)

cleanup() {
  rm -rf "$TEMP_DIR"
}
trap cleanup EXIT

# ── Clone ──────────────────────────────────────────────────────────────────────
info "Cloning from ${REPO} ..."

if [ -n "${GIT_TOKEN:-}" ]; then
  git clone --depth=1 "$CLONE_URL" "${TEMP_DIR}/${REPO_NAME}" 2>&1 | grep -v "$GIT_TOKEN" || true
else
  git clone --depth=1 "$CLONE_URL" "${TEMP_DIR}/${REPO_NAME}"
fi

if [ ! -d "${TEMP_DIR}/${REPO_NAME}/.git" ]; then
  error "git clone failed — repository directory was not created."
  exit 1
fi

# ── Scrub credentials from .git/config (only if token was used) ───────────────
if [ -n "${GIT_TOKEN:-}" ]; then
  git -C "${TEMP_DIR}/${REPO_NAME}" remote set-url origin "${REPO_CLEAN}.git"
  info "Credentials scrubbed from .git/config — remote reset to plain HTTPS."
fi

# ── Verify working directory was checked out ──────────────────────────────────
TARGET_DIR="${TEMP_DIR}/${REPO_NAME}/${WORKING_DIR}"

if [ ! -d "$TARGET_DIR" ] || [ -z "$(find "$TARGET_DIR" -maxdepth 1 -name '*.tf' -print -quit)" ]; then
  error "working-dir '${WORKING_DIR}' was not found or contains no .tf files."
  error "Check that the path exists in the repository and try again."
  exit 1
fi

# ── Deploy to destination ──────────────────────────────────────────────────────
if [ -d "$FINAL_DEST" ]; then
  warn "Existing clone found at ${FINAL_DEST} — removing before replacing."
  rm -rf "$FINAL_DEST"
fi

info "Copying clone to ${FINAL_DEST} ..."
cp -r "${TEMP_DIR}/${REPO_NAME}" "${DEST_DIR}/"

if [ ! -d "$FINAL_DEST" ]; then
  error "Failed to copy repository to ${FINAL_DEST}."
  exit 1
fi

# ── Terraform init ─────────────────────────────────────────────────────────────
TF_DIR="${FINAL_DEST}/${WORKING_DIR}"

info "Running terraform init in ${TF_DIR} ..."
terraform -chdir="$TF_DIR" init -input=false

info "terraform init complete."
