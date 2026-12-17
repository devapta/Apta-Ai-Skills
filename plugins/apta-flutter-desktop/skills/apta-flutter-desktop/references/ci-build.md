# CI build (GitHub Actions + Infisical)

Adds one manual workflow, `.github/workflows/build-desktop.yml`, that builds the Windows installer and the Linux archive on GitHub-hosted runners with the project's own `build.ps1` and `build-ubuntu.sh`. The `.env` that gets bundled into the app is fetched from Infisical just before each build, so nobody has to keep a production `.env` on a laptop. Template: `../assets/github/build-desktop.yml`.

## Flow

- Run **Build Desktop** from the Actions tab (`workflow_dispatch`). Inputs:
  - `infisical_env`: Infisical environment slug that becomes `.env` (default `prod`).
  - `version`: optional `x.y.z` that overrides `pubspec.yaml` for this run only. Nothing is committed.
  - `release`: also publish both files as a GitHub Release.
- The `windows` job (`windows-latest`) installs FVM and Inno Setup, writes `.env` from Infisical, runs `fvm install`, `fvm flutter pub get --enforce-lockfile` and `build.ps1`, then uploads `<app-slug>-v<version>-windows-installer`.
- The `linux` job (`ubuntu-22.04`) writes `.env` from Infisical, runs `bash ./build-ubuntu.sh` (Docker), then uploads `<app-slug>-v<version>-linux-x64`.
- With `release` ticked, a third job tags the built commit `v<version>` and attaches both files, with notes generated from the merged pull requests. Any env other than `prod` gives `v<version>-<env>` as a pre-release, so a dev build never becomes "Latest". The run fails if the tag already exists.
- Artifacts are kept for 7 days. Use a Release for anything that must stay.

**Everything in the Infisical environment ships inside the app.** `.env` is a Flutter asset, so anyone with the installer can read it. Put only client-side config there (`BASE_URL`, `BASE_URL_FALLBACK`, ...), never a server secret.

## Step 0 — Prerequisites (check first, tell the user before anything else)

The first message to the user shows both tables below (0a logins, 0b project and infrastructure) with their status, before gathering values or writing files.

### 0a — Logins and tools on this machine

Run these checks and show the result as a short table (requirement, purpose, status ✅/❌, what to do if ❌):

```bash
gh auth status 2>&1 | grep -E "Logged in|Token scopes"                 # needs scopes: repo, workflow
which infisical >/dev/null && echo "infisical CLI: installed" || echo "infisical CLI: missing"
infisical user get token --plain >/dev/null 2>&1 && echo "infisical: logged in" || echo "infisical: not logged in"
```

| Requirement | Purpose | If missing |
|---|---|---|
| **gh** logged in, scopes `repo` + `workflow`, admin on the target repo | Push `.github/workflows/*`, set repo secrets and the variable (Step 4) | `! gh auth login` or `! gh auth refresh -s workflow` |
| **Infisical CLI** logged in to `https://infisical.apta.works`, read on project `general-ci-secrets-uy-kt` (`dev`) and on the app's project | Read the CI identity in Step 4, list the app's keys in Step 3 | `npm install -g @infisical/cli` (or `brew install infisical/get-cli/infisical`), then `! infisical login` → Self-Hosting → `https://infisical.apta.works` |

Interactive logins must be run by the user with `!`. You may write the workflow meanwhile, but Steps 3 and 4 wait until both are ✅.

### 0b — Project and infrastructure

Check what can be checked from the repo, and list the rest for the user to confirm, in the same first message:

```bash
ls build.ps1 installer.iss build-ubuntu.sh Dockerfile.linux .fvmrc pubspec.lock .env.example
git ls-files --error-unmatch pubspec.lock >/dev/null 2>&1 && echo "pubspec.lock: committed" || echo "pubspec.lock: NOT committed"
git check-ignore -q .env && echo ".env: ignored" || echo ".env: NOT ignored"
ls .github/workflows 2>/dev/null
```

| Requirement | Why | How to fix / confirm |
|---|---|---|
| **Local build scripts** `build.ps1` + `installer.iss`, `build-ubuntu.sh` + `Dockerfile.linux`, from this skill's `assets/` with the placeholders filled | The workflow only calls them | Set them up first (`build-release.md`) and do one local build on each OS |
| **`.fvmrc`** with an exact version, **`pubspec.lock`** committed | `fvm install` and `pub get --enforce-lockfile` | `fvm use <version>`; commit `pubspec.lock` |
| **`.env` gitignored** | The real values come from Infisical | Add `.env` to `.gitignore` |
| **App Infisical project** `<INFISICAL_PROJECT_SLUG>` with a `prod` environment (and `dev` if wanted) holding every key in `.env.example` | It becomes the bundled `.env` | Create it in Infisical. The slug usually has a generated suffix, so copy it from project settings |
| **CI machine identity** (the `INFISICAL_CLIENT_ID` stored in `general-ci-secrets-uy-kt`) added to the app project with read on each env the workflow uses | Otherwise **Fetch .env from Infisical** fails with 403 | Infisical → app project → Access Control → Machine Identities → add |
| **GitHub Actions** enabled, with GitHub-hosted runners allowed | Both jobs run on `windows-latest` / `ubuntu-22.04` | Repo → Settings → Actions. On private repos, Windows minutes cost more than Linux ones |

## Step 1 — Gather values

| Placeholder | Meaning | How to get it |
|---|---|---|
| `<app-slug>` | Artifact and archive name prefix | Read `$AppSlug` in `build.ps1` and `app_name` in `build-ubuntu.sh`. They must be equal; if not, ask the user which to keep and fix the other |
| `<INFISICAL_PROJECT_SLUG>` | The app's Infisical project slug | Ask the user (Infisical → project settings) |

Fixed across projects: Infisical `https://infisical.apta.works`, Universal Auth, CI identity from `general-ci-secrets-uy-kt`.

## Step 2 — Write the workflow

Copy `../assets/github/build-desktop.yml` to `.github/workflows/build-desktop.yml` and replace every `<app-slug>`. If that file already exists, show the user the difference before overwriting.

Keep these as they are:
- No `continue-on-error` on **Fetch .env from Infisical**. Without `.env` the build must stop, not ship an app with no backend URL.
- `domain: https://infisical.apta.works`. The action defaults to `app.infisical.com`, where our identity gets a 401.
- Inputs without `description`, so the Run workflow dialog shows the input names as labels.

If the project's `build.ps1` has extra switches (e.g. a `-Dev` flavor), add a boolean input and pass the switch in **Build installer**, and add the flavor to the artifact names and the release tag so the two builds never collide.

## Step 3 — Check the app's Infisical environment (names only)

Compare the key names in Infisical with `.env.example`. Print names only, never values:

```bash
SLUG=<INFISICAL_PROJECT_SLUG>; ENV=prod
TOKEN=$(infisical user get token --plain)
curl -sf -H "Authorization: Bearer $TOKEN" \
  "https://infisical.apta.works/api/v3/secrets/raw?workspaceSlug=$SLUG&environment=$ENV&secretPath=/" \
  | python3 -c 'import json,sys; print("\n".join(sorted(s["secretKey"] for s in json.load(sys.stdin)["secrets"])))' \
  || echo "Infisical fetch failed (check login / project access / env slug)"
grep -oE '^[A-Z0-9_]+' .env.example | sort
```

Report keys that are missing in Infisical, and keys in Infisical that `.env.example` does not list (they would ship too). Do not create or change Infisical secrets; the user does that.

## Step 4 — GitHub secrets and variable

The workflow needs two secrets, `INFISICAL_CLIENT_ID` and `INFISICAL_CLIENT_SECRET`, and one repository variable, `INFISICAL_PROJECT_SLUG`. `<OWNER/REPO>` comes from `git remote get-url origin`.

**4a. Check what the repo already has.**

```bash
gh secret list -R <OWNER/REPO>
gh api repos/<OWNER/REPO>/actions/organization-secrets --jq '.secrets[].name'   # org secrets shared with the repo
gh variable list -R <OWNER/REPO>
```

Never overwrite an existing secret or variable without asking.

**4b. Set the missing secrets from Infisical.** The values live in project `general-ci-secrets-uy-kt`, environment `dev`, path `/`, under the same names. Read them with the user's own login (the per-app identities get 403 on that project). Run this as one command, so the values go straight from Infisical into `gh` through stdin and are never printed, written to a file, or put on a command line:

```bash
REPO=<OWNER/REPO>
TOKEN=$(infisical user get token --plain)
JSON=$(curl -sf -H "Authorization: Bearer $TOKEN" \
  "https://infisical.apta.works/api/v3/secrets/raw?workspaceSlug=general-ci-secrets-uy-kt&environment=dev&secretPath=/") \
  || { echo "Infisical fetch failed (check login / project access)"; exit 1; }
EXISTING=$(gh secret list -R "$REPO" --json name --jq '.[].name')
for NAME in INFISICAL_CLIENT_ID INFISICAL_CLIENT_SECRET; do
  if printf '%s\n' "$EXISTING" | grep -qx "$NAME"; then echo "skip   $NAME (already set)"; continue; fi
  VAL=$(printf '%s' "$JSON" | python3 -c 'import json,sys
n=sys.argv[1]
v=[s["secretValue"] for s in json.load(sys.stdin)["secrets"] if s["secretKey"]==n]
sys.stdout.write(v[0]) if v and v[0] else sys.exit(1)' "$NAME") \
    || { echo "MISSING $NAME in Infisical"; continue; }
  printf '%s' "$VAL" | gh secret set "$NAME" -R "$REPO" && echo "set    $NAME"
done
gh secret list -R "$REPO"
```

**4c. Set the variable.** The slug is not a secret, so it is a variable (visible in the run log):

```bash
gh variable set INFISICAL_PROJECT_SLUG -R <OWNER/REPO> --body "<INFISICAL_PROJECT_SLUG>"
```

Report which secrets and variables were set, skipped, or missing. If a key is missing in Infisical, tell the user rather than inventing a value.

## Step 5 — First run

The **Run workflow** button appears only once the file is on the default branch, so the first run happens after the user merges it. Do not commit or push unless the user asks. Then:

```bash
gh workflow run build-desktop.yml -R <OWNER/REPO> -f infisical_env=prod
gh run watch -R <OWNER/REPO> "$(gh run list -R <OWNER/REPO> -w build-desktop.yml -L 1 --json databaseId --jq '.[0].databaseId')"
```

Leave `release` off for the first run, download both artifacts, and install them on a clean machine (the "Before a release" list in `build-release.md`). Common failures:

| Step | Error | Cause |
|---|---|---|
| Fetch .env from Infisical | 401 | `domain` missing, or a wrong client ID/secret |
| Fetch .env from Infisical | 403 / project not found | The CI identity is not in the app project, or the variable holds a wrong slug or env |
| Install dependencies | `--enforce-lockfile` fails | `pubspec.lock` is stale or not committed |
| Build installer / Build Linux archive | `.env` missing | The fetch step wrote nothing; check its log |
| Create release | Release already exists | Raise the version, or delete that release and tag first |

## Step 6 — Checklist for the user

At the end, repeat only the Step 0 items that are still ❌ or unconfirmed, the keys Step 3 found missing, and any secret Step 4 reported missing. Don't re-list items already confirmed.
