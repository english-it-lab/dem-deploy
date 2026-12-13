# AGENTS.md

Orientation for coding agents and new contributors. Details live in `README.md` (Russian).

## What this is

GitOps repository of the Digital Event Manager. It holds no application code: `compose.yaml`
pins the released images of `dem-backend` and `dem-frontend`, and the workflows test, release and
deploy that combination.

## Rules

- The `dem-backend` / `dem-frontend` image tags in `compose.yaml` are the deployed versions.
  Change them only with `scripts/bump-version.sh` (or `bump.yml`), one service per PR.
  `release.yml` and `deploy.yml` refuse tags that are not `X.Y.Z`.
- Never put secrets in the repository: runtime settings come from `.env`, which on servers is
  the `ENV_FILE` secret of the GitHub environment. Keep `.env.example` in sync with the settings
  the backend reads (`dem-backend/app/core/config.py`).
- Third-party actions are pinned to a full commit SHA with the version in a comment; Dependabot
  updates them. First-party `actions/*` use major tags.
- Untrusted values (dispatch payloads, workflow inputs) reach shell steps only through `env:`,
  never through `${{ }}` inside `run:`.
- Commits and PR titles: Conventional Commits in English.

## Commands

```bash
bash scripts/versions.sh [--strict]                 # pinned versions
bash scripts/bump-version.sh <backend|frontend> X.Y.Z
cp .env.example .env && docker compose up -d --wait # whole stack on :8080
cd e2e && npm ci && npx playwright test             # smoke tests (BASE_URL, default :8080)
```
