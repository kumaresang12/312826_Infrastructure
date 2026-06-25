# set-github-environment.ps1

PowerShell helper that creates (or updates) **any GitHub Environment** on a repository and
populates it with **variables** and **secrets** using the GitHub CLI (`gh`).

The script is flexible — you configure three things in the **USER CONFIGURATION** block
(see [section 3](#3-configure-the-script)):

| Setting          | What to set                                                              |
| ---------------- | ----------------------------------------------------------------------- |
| Environment name | The GitHub Environment to target (e.g. `dev`, `qa`, `staging`, `prod`, `myisp`). |
| Variables        | Any non-secret key/value pairs to publish as environment variables.      |
| Secrets          | Any secret key/value pairs to publish as encrypted environment secrets.  |

---

## 1. Prerequisites

1. **PowerShell** 5.1+ (Windows) or PowerShell 7+.
2. **GitHub CLI (`gh`)** installed and on your `PATH`.
   - Verify: `gh --version`
   - Install: https://cli.github.com/
3. **Repository access** — your GitHub account needs **admin** (or `maintain` with the
   correct policy) permission on the target repo to manage environments, variables, and secrets.

---

## 2. Authenticate with GitHub

Authenticate once per machine. The script performs a pre-flight check and aborts if you are
not logged in.

```powershell
gh auth login
```

Recommended answers:

| Prompt                                              | Answer                   |
| --------------------------------------------------- | ------------------------ |
| Where do you use GitHub?                             | `GitHub.com`             |
| Preferred protocol for Git operations               | `HTTPS`                  |
| Authenticate Git with your GitHub credentials?      | `Yes`                    |
| How would you like to authenticate GitHub CLI?      | `Login with a web browser` |

Then copy the one-time code shown in the terminal, open the displayed URL, paste the code,
and authorize the CLI.

Verify your session:

```powershell
gh auth status
```

> The login token needs the `repo` and `workflow` scopes to manage environment secrets/variables.

---

## 3. Configure the script

Open [set-github-environment.ps1](set-github-environment.ps1) and edit the
**USER CONFIGURATION** block:

1. **`$EnvironmentName`** — the GitHub Environment to create/update. Set this to whatever
   environment you are targeting (e.g. `dev`, `qa`, `staging`, `prod`, `myisp`, or a
   per-client name). The script applies all variables and secrets to this one environment.
2. **`$Variables`** — add the non-secret key/value pairs you need and replace every `"xxxx"`
   placeholder with the real value.
3. **`$Secrets`** — add the secret key/value pairs you need. **Do not commit real secrets
   to source control.**

> Tip: to manage several environments, keep one copy of the configured values per
> environment (or change `$EnvironmentName` and the values, then re-run). Each run targets
> only the single environment named in `$EnvironmentName`.

### Supplying secrets safely (preferred)

Leave the secret values as `"xxxx"` in the file and override them via environment variables
in your shell session **before** running. Any secret whose name matches an existing
`$env:<NAME>` is replaced with that value:

```powershell
$env:<SECRET_NAME> = "<real-value>"
# Repeat for each secret you want to supply at runtime.
```

> Security note: environment variables only live for the current session and keep secrets
> out of the committed file. Never push a version of the script containing real secret values.

---

## 4. Run the script

From the `scripts` folder:

```powershell
cd C:\Project\riai\312826_Infrastructure\scripts
.\set-github-environment.ps1
```

### Target environment

Set `$EnvironmentName` in the script before running to target a different environment
(for example `dev`, `qa`, `staging`, `prod`, or `myisp`).

### If script execution is blocked

If PowerShell refuses to run the script due to execution policy, run it for the current
process only (does not change machine-wide settings):

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\set-github-environment.ps1
```

---

## 5. What the script does

1. Confirms `gh` is installed and authenticated.
2. Confirms the target repository is accessible.
3. Creates the environment (`PUT /repos/{org}/{repo}/environments/{env}`) — idempotent.
4. Sets every entry in `$Variables` as an **environment variable**.
5. Sets every entry in `$Secrets` as an **encrypted environment secret**.
6. Prints a summary: `Done: N variables, M secrets configured.`

---

## 6. Verify the result

Replace `<env>` with the environment name you configured in `$EnvironmentName`
(e.g. `dev`, `qa`, `staging`, `prod`, `myisp`):

```powershell
# List environment variables
gh variable list --repo Accenture-NEU/312826_Infrastructure --env <env>

# List environment secrets (names only — values are never shown)
gh secret list --repo Accenture-NEU/312826_Infrastructure --env <env>
```

Or check in the GitHub UI:
**Repository → Settings → Environments → `<env>`**.

---

## 7. Troubleshooting

| Symptom                                             | Cause / Fix                                                                 |
| --------------------------------------------------- | --------------------------------------------------------------------------- |
| `gh ... is not installed or not authenticated`      | Run `gh auth login`, then `gh auth status` to confirm.                       |
| `Cannot access repository '...'`                    | Wrong `-Org`/`-RepoName`, or your account lacks access/permission.           |
| `HTTP 403` when setting secrets/variables           | Token missing `repo`/`workflow` scope, or you lack admin on the repo.        |
| Script won't run (execution policy)                 | Use `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass`.            |
| Secret value still shows `xxxx`                     | The matching `$env:<NAME>` was not set in the same shell session.            |
