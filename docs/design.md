# Design decisions

Each section: the decision, why, and what it would take to change it.

## 1. Everything as code, one front door

**Decision.** Members cannot create repositories (`members_can_create_repositories = false`).
The only way to get one is an entry in `catalog/repositories.yaml`, merged by pull request.

**Why.** A repository that exists outside the catalog has no owner, no rules and no
security features: the platform cannot help it and cannot see it. Making the catalog the
only path means "secure by default" is not a guideline people can skip.

**Cost.** Teams wait for a review. IssueOps (section 6) keeps that wait to "fill in a form,
get a PR", and the review is the point where a platform engineer catches a wrong
classification before it becomes a public repository.

## 2. Guardrails are enforced in three places

| Layer | Example | Stops |
|---|---|---|
| Catalog policy (OPA, on the PR) | restricted code must not be public | a bad repository from ever being created |
| GitHub settings (Terraform) | rulesets, `sha_pinning_required`, read-only `GITHUB_TOKEN` | unsafe changes inside an existing repository |
| Pipeline (reusable workflows) | pin check, CodeQL, attestations | unsafe code and dependencies from shipping |

One layer failing open (a mistaken policy, a missing setting) does not open the whole
system. SHA pinning is the clearest case: `tools/check_pins.py` fails the PR, and GitHub
itself refuses to run an unpinned action because of the organization setting.

## 3. GitHub App, not personal access tokens

Terraform and the onboarding workflow run as a GitHub App installation:

- tokens are short-lived (one hour) and minted per run, so nothing long-lived sits in a secret;
- the App has exactly the permissions it needs, not those of a human admin;
- actions show up as the App in the audit log, not as a person who might leave;
- the App can be a ruleset **bypass actor** (it maintains CODEOWNERS) without giving any
  human that right.

There is a second, practical reason. Pull requests opened with the default `GITHUB_TOKEN`
do **not** trigger other workflows, so an onboarding PR opened that way would sit with
its required checks never starting. The App token avoids that.

## 4. Pin everything to a commit SHA, including our own workflows

A tag (`@v4`) can be moved by whoever controls the action's repository; a commit SHA cannot.
The golden-path template pins the platform's own reusable workflows by SHA too, so a team's
pipeline changes only when the team merges a Dependabot PR that moves the pin. Each upgrade
is visible, reviewable and revertible per repository.

The trade-off is update lag: a fix in the platform reaches a team at the speed of its
Dependabot PR. On Enterprise Cloud the guardrails would also be a **required workflow** in
an organization ruleset (`terraform/org/enterprise.tf`), which runs regardless of the
team's `ci.yml`.

## 5. Identity: what is built, what is documented

**Built: OIDC from GitHub Actions to AWS** (`terraform/aws-oidc`). No AWS keys exist
anywhere. The role trust policy matches the token's `sub` claim exactly:

```
repo:<org>/<repo>:environment:production
```

So a workflow in another repository, on another branch, or outside the approved
environment cannot assume the role. The `production` environment needs an approval from
the platform team (`prevent_self_review = true`), so deploys are gated by GitHub and
by AWS independently.

**Documented, not built: SAML SSO, SCIM and Enterprise Managed Users.** They need GitHub
Enterprise Cloud. In a defence setting I would expect EMU:

| | SAML SSO on normal accounts | Enterprise Managed Users (EMU) |
|---|---|---|
| Who owns the account | the person | the company (identity provider) |
| Leaves the company | SSO link removed, personal account stays | account disabled centrally via SCIM |
| Can contribute to public repos | yes | no, by design |
| Team membership | managed in GitHub | synced from IdP groups (SCIM / team sync) |

With EMU, `catalog/teams.yaml` would map to IdP groups instead of creating members, and
`github_team_sync_group_mapping` replaces manual membership.

## 6. IssueOps onboarding treats the issue as hostile input

The issue body is controlled by whoever opens the issue. The workflow:

- passes the body only through an **environment variable**, never `${{ }}` inside `run:`
  (that would let a crafted issue run shell commands on the runner: script injection);
- validates every field against an allow-list (`tools/onboard.py`), with tests for shell
  metacharacters and YAML injection;
- produces a **pull request**, so the catalog policy and a human review still apply.

## 7. Free plan vs Enterprise, honestly

| Capability | Free (this demo) | Enterprise Cloud |
|---|---|---|
| Rulesets | per repository, public repos only | one organization ruleset by custom property |
| Required workflows | no | yes (`enterprise.tf`) |
| Secret scanning, push protection, CodeQL | public repos | private and internal repos too (GHAS) |
| Artifact attestations | public repos | private repos too |
| SAML / SCIM / EMU | no | yes |
| Audit log streaming to a SIEM | no | yes |

`var.plan` switches the Terraform between these, so the same code runs on both.

## 8. Drift

Someone with admin rights can still change a setting in the web UI. The daily `drift`
workflow runs `terraform plan -detailed-exitcode`; exit code 2 opens one issue with the
difference. The team then either codifies the change by PR or lets the next apply revert it.

## Roadmap

**First weeks:** remote state with locking, the App and `PLATFORM_APPLY_ENABLED` on,
apply behind the `platform-production` environment; onboard one pilot team and measure
time from request to first green pipeline.

**Next:** self-hosted runners on Kubernetes (Actions Runner Controller) in isolated runner
groups for restricted repositories; audit log streaming into the SIEM; a merge queue for
busy repositories; templates for more languages.

**Later:** a developer portal (Backstage) on top of the same catalog, so the catalog
becomes the system of record for ownership, not only for repository settings.
