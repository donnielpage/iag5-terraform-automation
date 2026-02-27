#!/bin/sh
# ==============================================================================
# terraform-cloudauth.sh
#
# Reads a JSON object of key/value pairs and writes them as export statements
# to /home/itential/terraform_spaces/<repo-name>/.env.vars so they can be
# sourced by subsequent scripts (e.g. terraform-plan.sh).
#
# The .env.vars file is automatically removed when terraform-prep.sh --cleanup
# is run, as cleanup removes the entire repo directory.
#
# Requirements:
#   - awk
#
# Usage:
#   terraform-cloudauth.sh --repo <repo_url> --vars '<json>'
#
# Example:
#   terraform-cloudauth.sh \
#     --repo https://github.com/donnielpage/terraform-azure-infra \
#     --vars '{"TF_VAR_subscription_id":"abc","TF_VAR_tenant_id":"xyz"}'
# ==============================================================================
set -eu

# ── Colour helpers ─────────────────────────────────────────────────────────────
if [ -t 1 ]; then
  RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
else
  RED=''; GREEN=''; YELLOW=''; NC=''
fi
info()  { printf "${GREEN}[INFO]${NC}  %s\n" "$*"; }
error() { printf "${RED}[ERROR]${NC} %s\n" "$*" >&2; }

# ── Argument parsing ───────────────────────────────────────────────────────────
REPO=""
VARS_JSON=""

usage() {
  printf "\n"
  printf "Usage: %s --repo <repo_url> --vars '<json>'\n" "$(basename "$0")"
  printf "\n"
  printf "  --repo  Full HTTPS URL of the git repository (used to locate the terraform_spaces directory)\n"
  printf "  --vars  JSON object of variable names and values: {\"KEY\": \"value\", ...}\n"
  printf "\n"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --repo)    REPO="$2";      shift 2 ;;
    --vars)    VARS_JSON="$2"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) error "Unknown argument: $1"; usage; exit 1 ;;
  esac
done

if [ -z "$REPO" ]; then
  error "--repo is required."
  usage; exit 1
fi

if [ -z "$VARS_JSON" ]; then
  error "--vars is required."
  usage; exit 1
fi

# ── Validate input (basic check) ─────────────────────────────────────────────
case "$VARS_JSON" in
  "{"*"}")  ;;
  *) error "Invalid input provided to --vars — must be a { ... } object."; exit 1 ;;
esac

# ── Derive destination path ───────────────────────────────────────────────────
REPO_CLEAN="${REPO%.git}"
REPO_NAME="$(basename "$REPO_CLEAN")"
DEST_DIR="/home/itential/terraform_spaces"
ENV_FILE="${DEST_DIR}/${REPO_NAME}/.env.vars"

if [ ! -d "${DEST_DIR}/${REPO_NAME}" ]; then
  error "Repository directory not found: ${DEST_DIR}/${REPO_NAME}"
  error "Run terraform-prep.sh first to clone and initialize the repository."
  exit 1
fi

# ── Write variables to file ───────────────────────────────────────────────────
info "Writing environment variables to ${ENV_FILE} ..."

printf '%s' "$VARS_JSON" | awk '
{
  line = $0
  gsub(/^[[:space:]]*\{[[:space:]]*/, "", line)
  gsub(/[[:space:]]*\}[[:space:]]*$/, "", line)
  n = split(line, pairs, /,/)
  for (i = 1; i <= n; i++) {
    p = pairs[i]
    gsub(/^[[:space:]]*"?/, "", p)
    gsub(/"?[[:space:]]*$/, "", p)
    colon = index(p, ":")
    if (colon > 0) {
      k = substr(p, 1, colon - 1)
      v = substr(p, colon + 1)
      gsub(/^[[:space:]]*"?/, "", k)
      gsub(/"?[[:space:]]*$/, "", k)
      gsub(/^[[:space:]]*"?/, "", v)
      gsub(/"?[[:space:]]*$/, "", v)
      if (k != "" && v != "")
        print "export " k "='"'"'" v "'"'"'"
    }
  }
}
' > "$ENV_FILE"
chmod 600 "$ENV_FILE"

COUNT="$(grep -c "^export " "$ENV_FILE" || true)"
info "Wrote ${COUNT} variable(s) to ${ENV_FILE}."
info "File will be removed automatically when terraform-prep.sh --cleanup is run."
