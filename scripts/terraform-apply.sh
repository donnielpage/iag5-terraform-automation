#!/bin/sh
# ==============================================================================
# terraform-apply.sh
#
# Runs 'terraform apply' against a previously generated plan file (tfplan) in
# a working directory under /home/itential/terraform_spaces.
#
# Use --destroy true to destroy all managed infrastructure instead of applying
# a plan. Destroy does not require a tfplan file.
#
# Use --auto-approve true to skip the interactive approval prompt (required
# in automation). After a successful apply or destroy, the current state is
# exported to tfstate.json via 'terraform show -json' for use by downstream
# automation.
#
# Requirements:
#   - terraform
#   - A working directory previously initialized by terraform-prep.sh
#   - A plan file (tfplan) produced by terraform-plan.sh (not required for --destroy)
#
# Usage:
#   terraform-apply.sh --repo <repo_url> --working-dir <path_within_repo>
#   terraform-apply.sh --repo <repo_url> --working-dir <path_within_repo> --auto-approve true
#   terraform-apply.sh --repo <repo_url> --working-dir <path_within_repo> --destroy true --auto-approve true
#
# Example:
#   terraform-apply.sh \
#     --repo https://github.com/donnielpage/terraform-azure-infra \
#     --working-dir azure-infra/examples/basic \
#     --auto-approve true
#
#   terraform-apply.sh \
#     --repo https://github.com/donnielpage/terraform-azure-infra \
#     --working-dir azure-infra/examples/basic \
#     --destroy true \
#     --auto-approve true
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
AUTO_APPROVE=false
DESTROY=false

usage() {
  printf "\n"
  printf "Usage: %s --repo <repo_url> --working-dir <path_within_repo> [--auto-approve true|false] [--destroy true|false]\n" "$(basename "$0")"
  printf "\n"
  printf "  --repo           Full HTTPS URL of the git repository (used to resolve the working directory)\n"
  printf "  --working-dir    Path within the repo that was initialized by terraform-prep.sh\n"
  printf "  --auto-approve   Skip interactive approval prompt. Accepts: true|false (default: false)\n"
  printf "  --destroy        Destroy all managed infrastructure instead of applying a plan. Accepts: true|false (default: false)\n"
  printf "\n"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --repo)          REPO="$2";         shift 2 ;;
    --working-dir)   WORKING_DIR="$2";  shift 2 ;;
    --auto-approve)
      case "${2:-}" in
        true|1)   AUTO_APPROVE=true;  shift 2 ;;
        false|0)  AUTO_APPROVE=false; shift 2 ;;
        --*|"")   AUTO_APPROVE=true;  shift 1 ;;
        *)        AUTO_APPROVE=true;  shift 2 ;;
      esac
      ;;
    --destroy)
      case "${2:-}" in
        true|1)   DESTROY=true;  shift 2 ;;
        false|0)  DESTROY=false; shift 2 ;;
        --*|"")   DESTROY=true;  shift 1 ;;
        *)        DESTROY=true;  shift 2 ;;
      esac
      ;;
    --help|-h) usage; exit 0 ;;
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

if [ "$DESTROY" = "false" ] && [ ! -f "${TF_DIR}/tfplan" ]; then
  error "No plan file found at ${TF_DIR}/tfplan"
  error "Run terraform-plan.sh first to generate a plan, or use --destroy true to destroy infrastructure."
  exit 1
fi

# ── Load persisted environment variables ──────────────────────────────────────
ENV_FILE="${DEST_DIR}/${REPO_NAME}/.env.vars"
if [ -f "$ENV_FILE" ]; then
  info "Loading environment variables from ${ENV_FILE} ..."
  . "$ENV_FILE"
fi

# ── Terraform apply / destroy ──────────────────────────────────────────────────
if [ "$DESTROY" = "true" ]; then
  warn "Destroy mode enabled — all managed infrastructure will be removed."
  if [ "$AUTO_APPROVE" = "true" ]; then
    warn "Auto-approve enabled — destroying without interactive confirmation."
    info "Running terraform destroy in ${TF_DIR} ..."
    TF_IN_AUTOMATION=1 terraform -chdir="$TF_DIR" destroy -input=false -auto-approve
  else
    info "Running terraform destroy in ${TF_DIR} ..."
    TF_IN_AUTOMATION=1 terraform -chdir="$TF_DIR" destroy -input=false
  fi
  info "Destroy complete."
else
  if [ "$AUTO_APPROVE" = "true" ]; then
    warn "Auto-approve enabled — applying without interactive confirmation."
    info "Running terraform apply in ${TF_DIR} ..."
    TF_IN_AUTOMATION=1 terraform -chdir="$TF_DIR" apply -input=false -auto-approve tfplan
  else
    info "Running terraform apply in ${TF_DIR} ..."
    TF_IN_AUTOMATION=1 terraform -chdir="$TF_DIR" apply -input=false tfplan
  fi
  info "Apply complete."
fi

# ── Export state to JSON ───────────────────────────────────────────────────────
info "Exporting state to JSON ..."
terraform -chdir="$TF_DIR" show -json > "${TF_DIR}/tfstate.json"
info "State JSON written to ${TF_DIR}/tfstate.json"
