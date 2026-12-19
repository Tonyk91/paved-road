# paved-road

**A GitHub organization as code: golden path, guardrails and self-service onboarding.**

Development teams should be able to get a new repository with CI, security scanning,
review rules, signed builds and a keyless cloud deploy in minutes, without writing any
of it, and without being able to skip it. This repository does that for a GitHub
organization, using Terraform, reusable GitHub Actions workflows and policy as code.

```mermaid
flowchart LR
  dev[Team opens a<br/>New repository issue] --> onboard[onboarding workflow<br/>validates input]
  onboard --> pr[PR to catalog/]
  pr --> checks{policy + tests<br/>+ pin check}
  checks -- violation --> stop[blocked, reason in PR]
  checks -- ok --> review[platform review<br/>and merge]
  review --> apply[terraform apply<br/>after approval]
  apply --> repo[New repository:<br/>template + ruleset + teams<br/>+ CODEOWNERS + GHAS]
  repo --> ci[ci.yml calls pinned<br/>reusable workflows]
  ci --> aws[deploy to AWS via OIDC<br/>no stored keys]
```

## What a team gets

| | How |
|---|---|
| Repository from a template, created only through the catalog | `terraform/org` + `catalog/` |
| Team-based access: owner maintains, platform administers, readers read | `github_team_repository`, no individual access |
| Ruleset on `main`: PR, code-owner review, required checks, linear history, no force push or deletion | `modules/golden-repo` |
| Secret scanning with push protection, Dependabot, CodeQL | repository settings + `reusable-codeql.yml` |
| CI, guardrails, SBOM and signed build provenance | pinned reusable workflows in `.github/workflows/` |
| A gated `production` environment and an AWS role it can assume without keys | `terraform/aws-oidc` + `reusable-aws-deploy.yml` |
| Self-service: issue form → pull request | `onboarding.yml` + `tools/onboard.py` |

## Guardrails, and where each one is enforced

| Rule | Policy on PR | GitHub setting | Pipeline |
|---|---|---|---|
| Only `open` code may be public; restricted repos get 2 reviewers, no forks | `policy/catalog.rego` | ruleset, `allow_forking` | |
| Every action and reusable workflow pinned to a commit SHA | | `sha_pinning_required` | `require-pinned-actions` |
| Only allow-listed actions may run | | `allowed_actions = "selected"` | |
| `GITHUB_TOKEN` read-only unless a job asks | | org workflow permissions | `permissions:` per job |
| No secrets in pushes | | push protection | |
| No high-severity code-scanning alerts on merge | | `required_code_scanning` | CodeQL |
| Only this repository's production environment may assume its AWS role | | environment reviewers | IAM trust on exact `sub` |
| Live organization matches code | | | `drift.yml` |

Why three layers, and the other design choices (GitHub App vs PAT, pinning our own
workflows, EMU/SAML, Free vs Enterprise): [docs/design.md](docs/design.md).

## Layout

```
catalog/                 teams.yaml, repositories.yaml: the single source of truth
policy/                  OPA rules for the catalog + tests
terraform/org/           the organization: settings, teams, template, repositories
  modules/golden-repo/   everything one repository gets
  enterprise.tf          organization ruleset + required workflow (Enterprise only, off)
terraform/aws-oidc/      OIDC provider, artifact bucket, one deploy role per repository
templates/golden-path/   files every new repository starts with
.github/workflows/       reusable-*.yml (called by teams) and the platform's own pipelines
.github/actions/         require-pinned-actions (composite action)
tools/                   catalog export, pin checker, issue-form parser
docs/                    design decisions, getting started for teams
```

## Run it

```bash
python3 -m venv .venv && .venv/bin/pip install -e ".[dev]"
make check        # lint, tests, OPA tests, catalog policy, pin check, terraform validate
```

Apply to an organization you own:

```bash
gh auth refresh -s admin:org,delete_repo,workflow
cd terraform/org
cp terraform.tfvars.example terraform.tfvars   # set organization, platform_sha
GITHUB_TOKEN=$(gh auth token) terraform init
GITHUB_TOKEN=$(gh auth token) terraform apply
```

## Tests

- `tests/` (pytest): pin checker (tags, branches, short SHAs, docker digests, the rendered
  template), issue-form parser (shell and YAML injection attempts, unknown teams, bad
  names), catalog loading.
- `policy/catalog_test.rego`: one test per catalog rule, plus the valid cases.
- CI runs both, plus actionlint and `terraform validate` on both stacks.

## Not built (and why)

- **SAML SSO, SCIM, Enterprise Managed Users, organization rulesets, required workflows,
  audit log streaming:** need GitHub Enterprise Cloud. The organization ruleset and
  required workflow are written in `enterprise.tf` behind `var.plan`; the identity design
  is in [docs/design.md](docs/design.md#5-identity-what-is-built-what-is-documented).
- **Remote Terraform state:** the demo applies from a laptop with local state. The CI
  plan/apply/drift jobs are wired but stay off until a backend with locking exists
  (`PLATFORM_APPLY_ENABLED`).
- **Self-hosted runners on Kubernetes:** on the roadmap, not here.

## License

MIT
