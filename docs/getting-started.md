# Getting started (for development teams)

## I need a new repository

1. Open an issue with the **New repository** form.
2. Pick an owner team, a visibility and a classification. Only `open` code can be public.
3. Within a minute the platform comments with a pull request. If something is wrong
   (unknown team, bad name, a policy violation), the comment says what. Edit the issue
   and it re-runs.
4. When the platform team merges the PR, the repository is created.

## What my repository comes with

| You get | So you do not have to |
|---|---|
| CI that lints and tests on every PR | write a pipeline |
| CodeQL, secret scanning with push protection, Dependabot | set up security tooling |
| A ruleset on `main`: PR + code-owner review + green checks, no force push | configure branch protection |
| CODEOWNERS pointing at your team | track who reviews what |
| On merge to `main`: a build, an SBOM and signed provenance | build a release process |
| If you asked for AWS: a gated `production` environment and a keyless deploy role | handle cloud credentials |

## Rules worth knowing

- **Pin actions to a commit SHA.** `uses: actions/checkout@v4` fails the
  `guardrails / pinned-actions` check, and the organization refuses to run it anyway. Use
  the full SHA with the version as a comment; Dependabot keeps it current.
- **Do not copy jobs from the platform into your `ci.yml`.** Call the reusable workflow;
  improvements then reach you through Dependabot.
- **Secrets in a push are blocked.** If push protection stops you, rotate the secret,
  even if you remove it from the commit.

## Verifying a build

```bash
gh attestation verify dist/app-0.1.0-py3-none-any.whl --repo <org>/<repo>
```

This proves the file was built by your repository's workflow on GitHub, from a specific
commit, and has not been changed since.
