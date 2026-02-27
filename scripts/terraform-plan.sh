#!/bin/sh
# ==============================================================================
# terraform-plan.sh
#
# Runs 'terraform plan -out=tfplan -input=false' in a previously initialized
# working directory under /home/itential/terraform_spaces.
#
# The binary plan file (tfplan) and a JSON representation (tfplan.json) are
# written to the working directory. The binary can be passed to terraform apply;
# the JSON can be parsed by downstream automation.
#
# Requirements:
#   - terraform
#   - A working directory previously initialized by terraform-prep.sh
#
# Usage:
#   terraform-plan.sh --repo <repo_url> --working-dir <path_within_repo>
#
# Example:
#   terraform-plan.sh \
#     --repo https://github.com/donnielpage/terraform-azure-infra \
#     --working-dir azure-infra/examples/basic
# ==============================================================================
set -eu

# ── Colour helpers ─────────────────────────────────────────────────────────────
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

usage() {
  printf "\n"
  printf "Usage: %s --repo <repo_url> --working-dir <path_within_repo>\n" "$(basename "$0")"
  printf "\n"
  printf "  --repo         Full HTTPS URL of the git repository (used to resolve the working directory)\n"
  printf "  --working-dir  Path within the repo that was initialized by terraform-prep.sh\n"
  printf "\n"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --repo)        REPO="$2";        shift 2 ;;
    --working-dir) WORKING_DIR="$2"; shift 2 ;;
    --help|-h)     usage; exit 0 ;;
    *) error "Unknown argument: $1"; usage; exit 1 ;;
  esac
done

if [ -z "$REPO" ]; then
  error "--repo is required."
  usage; exit 1
fi

if [ -z "$WORKING_DIR" ]; then
  error "--working-dir is required."
  usage; exit 1
fi

# ── Derive working directory path ─────────────────────────────────────────────
REPO_CLEAN="${REPO%.git}"
REPO_NAME="$(basename "$REPO_CLEAN")"

DEST_DIR="/home/itential/terraform_spaces"
TF_DIR="${DEST_DIR}/${REPO_NAME}/${WORKING_DIR}"

# ── Preflight checks ───────────────────────────────────────────────────────────
if ! terraform version >/dev/null 2>&1; then
  error "terraform is not installed or not on PATH."
  exit 1
fi

if [ ! -d "$TF_DIR" ]; then
  error "Working directory not found: ${TF_DIR}"
  error "Run terraform-prep.sh first to clone and initialize the repository."
  exit 1
fi

if [ ! -d "${TF_DIR}/.terraform" ]; then
  error "No .terraform directory found in ${TF_DIR}"
  error "Run terraform-prep.sh first to initialize the working directory."
  exit 1
fi

# ── Load persisted environment variables ──────────────────────────────────────
ENV_FILE="${DEST_DIR}/${REPO_NAME}/.env.vars"
if [ -f "$ENV_FILE" ]; then
  info "Loading environment variables from ${ENV_FILE} ..."
  . "$ENV_FILE"
fi

# ── Terraform plan ─────────────────────────────────────────────────────────────
info "Running terraform plan in ${TF_DIR} ..."
TF_IN_AUTOMATION=1 terraform -chdir="$TF_DIR" plan -out=tfplan -input=false

# ── Convert plan to JSON ───────────────────────────────────────────────────────
info "Converting plan to JSON ..."
terraform -chdir="$TF_DIR" show -json tfplan > "${TF_DIR}/tfplan.json"

info "Plan complete. Binary plan: ${TF_DIR}/tfplan"
info "JSON plan:   ${TF_DIR}/tfplan.json"
