# IAG5 Terraform Automation

Shell scripts, IAG decorator schemas, and gateway configuration for running Terraform workflows through **Itential Automation Gateway (IAG) v5** and **Itential Automation Platform (IAP)**.

## Repository Structure

```
iag5-terraform-automation/
  scripts/       # Shell scripts invoked by IAG decorators
  schemas/       # JSON Schema definitions for IAG decorator input validation
  gwconfig/      # Exported IAG gateway objects (services, decorators, execution objects)
  README.md      # This file — workflow documentation
```

## Requirements

- Itential Automation Gateway v5
- `git` and `terraform` on the IAG host PATH
- Write access to `/home/itential/terraform_spaces` on the IAG host
- `GIT_TOKEN` environment variable set on the IAG host (private repositories only)

---

# Terraform Workflow — IAP/IAG Automation

End-to-end Terraform automation executed through Itential Automation Platform (IAP) via Itential Automation Gateway (IAG) decorators. Two paths are covered: **Provision** (deploy infrastructure) and **Teardown** (destroy and clean up).

---

## Provision Path

### Step 1 — terraform-prep.sh

Clones the Terraform repository to the IAG host and initializes providers.

**Parameters:** `--repo <url>`, `--working-dir <path>`

**Actions:**
1. Verifies `git` and `terraform` are on PATH
2. Checks `/home/itential/terraform_spaces` exists and is writable
3. Clones repo with `git clone --depth=1` to a temp directory
4. If `GIT_TOKEN` is set, authenticates via `x-access-token` in the clone URL, then scrubs the token from `.git/config` after clone
5. Verifies `--working-dir` exists inside the clone and contains `.tf` files
6. Copies the clone to `/home/itential/terraform_spaces/<repo-name>/`
7. Runs `terraform -chdir=<working-dir> init -input=false` to download providers

**Produces:** `/home/itential/terraform_spaces/<repo-name>/` with `.terraform/` provider cache

---

### Step 2 — terraform-cloudauth.sh

Writes cloud credential environment variables to a file so downstream scripts can source them.

**Parameters:** `--repo <url>`, `--vars <object>`

**Actions:**
1. Validates `--vars` is a `{ ... }` object
2. Confirms the repo directory exists under `terraform_spaces` (Step 1 must have run)
3. Parses the IAG bare key:value object format using `awk` (splits on first `:` only to handle colons in secret values)
4. Writes each pair as `export KEY='value'` to `.env.vars`
5. Sets file permissions to `600`

**Produces:** `/home/itential/terraform_spaces/<repo-name>/.env.vars`

---

### Step 3 — terraform-plan.sh

Generates an execution plan showing what Terraform will create, change, or destroy.

**Parameters:** `--repo <url>`, `--working-dir <path>`

**Actions:**
1. Confirms the working directory and `.terraform/` directory exist
2. Sources `.env.vars` to load `TF_VAR_*` Azure credentials into the shell environment
3. Runs `TF_IN_AUTOMATION=1 terraform -chdir=<working-dir> plan -out=tfplan -input=false`
4. Converts the binary plan to JSON: `terraform show -json tfplan > tfplan.json`

**Consumes:** `.env.vars`

**Produces:**
- `tfplan` — binary plan file, consumed by apply
- `tfplan.json` — human/machine-readable plan for review or downstream automation

---

### Step 4 — terraform-apply.sh (destroy: false)

Applies the plan generated in Step 3 to provision infrastructure.

**Parameters:** `--repo <url>`, `--working-dir <path>`, `--auto-approve true`, `--destroy false`

**Actions:**
1. Confirms the working directory and `.terraform/` directory exist
2. Confirms `tfplan` binary exists (required when `--destroy false`)
3. Sources `.env.vars` to reload `TF_VAR_*` credentials
4. Runs `TF_IN_AUTOMATION=1 terraform -chdir=<working-dir> apply -input=false -auto-approve tfplan`
5. Exports resulting state: `terraform show -json > tfstate.json`

**Consumes:** `.env.vars`, `tfplan`

**Produces:** `tfstate.json` — post-apply infrastructure state for downstream automation

---

## Teardown Path

### Step 1 — terraform-cloudauth.sh

Re-runs cloud authentication to ensure credentials are current before destroying infrastructure. Same actions as Provision Step 2.

**Parameters:** `--repo <url>`, `--vars <object>`

**Produces:** `/home/itential/terraform_spaces/<repo-name>/.env.vars`

---

### Step 2 — terraform-apply.sh (destroy: true)

Destroys all managed infrastructure.

**Parameters:** `--repo <url>`, `--working-dir <path>`, `--auto-approve true`, `--destroy true`

**Actions:**
1. Confirms the working directory and `.terraform/` directory exist
2. Skips `tfplan` check — no plan file is required for destroy
3. Sources `.env.vars` to reload `TF_VAR_*` credentials
4. Runs `TF_IN_AUTOMATION=1 terraform -chdir=<working-dir> destroy -input=false -auto-approve`
5. Exports resulting (empty) state: `terraform show -json > tfstate.json`

**Consumes:** `.env.vars`

**Produces:** `tfstate.json` — empty state object confirming all resources have been removed

---

### Step 3 — terraform-prep.sh (cleanup)

Removes the cloned repository and all generated files from the IAG host.

**Parameters:** `--repo <url>`, `--cleanup true`

**Actions:**
1. Resolves `/home/itential/terraform_spaces/<repo-name>/`
2. Runs `rm -rf` on the directory

**Removes:** `.env.vars`, `tfplan`, `tfplan.json`, `tfstate.json`, `.terraform/` provider cache, and the full repo clone

---

## Working Directory Layout

After Steps 1 and 2 of the Provision path, the working directory on the IAG host looks like:

```
/home/itential/terraform_spaces/
  <repo-name>/
    .env.vars                    # Azure TF_VAR_* credentials (600 permissions)
    <working-dir>/
      *.tf                       # Terraform configuration files
      .terraform/                # Provider plugins (from terraform init)
      .terraform.lock.hcl        # Provider version lock file
      tfplan                     # Binary plan (written by terraform-plan.sh)
      tfplan.json                # JSON plan (written by terraform-plan.sh)
      tfstate.json               # JSON state (written by terraform-apply.sh)
```

---

## IAG Decorator Schemas

| Script | Schema File | Required | Optional |
|--------|-------------|----------|----------|
| `terraform-prep.sh` | `terraform_prep_iag.json` | `repo`, `working-dir` | — |
| `terraform-cloudauth.sh` | `terraform_cloudauth_iag.json` | `repo`, `vars` (object) | — |
| `terraform-plan.sh` | `terraform_plan_iag.json` | `repo`, `working-dir` | — |
| `terraform-apply.sh` | `terraform_apply_iag.json` | `repo`, `working-dir` | `auto-approve` (bool, default: false), `destroy` (bool, default: false) |

---

## Notes

- **`TF_IN_AUTOMATION=1`** is set for plan, apply, and destroy to suppress interactive prompts and produce machine-friendly output.
- **Credentials** are never hardcoded. `.env.vars` is `chmod 600` and is removed when cleanup runs.
- **`GIT_TOKEN`** must be available as an environment variable on the IAG host for private repositories — never passed as a script argument.
- **IAG object serialization**: IAG passes `type: object` schema fields as bare `{KEY:value,KEY2:value2}` with no quotes. The `awk` parser in `terraform-cloudauth.sh` handles this format directly.
- **Cross-filesystem safety**: `cp -r` is used instead of `mv` when staging the clone from `/tmp` to `/home/itential/terraform_spaces`, as these may reside on different filesystems.
