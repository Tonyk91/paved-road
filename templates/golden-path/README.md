# Service from the golden path

This repository was created by the platform's self-service onboarding. It
already has CI, guardrails, code scanning, a signed SBOM and (if requested) a
gated AWS deploy. You only write the service.

| What | Where |
|---|---|
| Your code | `src/app/` |
| Your tests | `tests/` |
| Pipeline (do not copy jobs in, call the platform) | `.github/workflows/ci.yml` |
| Who reviews | `.github/CODEOWNERS` (managed by the platform) |

## Rules on `main`

Changes go through a pull request with one approval from a code owner, and
`ci / lint`, `ci / test`, `guardrails / pinned-actions` and
`codeql / analyze` must pass. Force pushes and branch deletion are blocked.

## Run locally

```bash
python -m venv .venv && . .venv/bin/activate
pip install -e ".[dev]"
pytest
```
