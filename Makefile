.PHONY: check test lint policy pins validate catalog

PY ?= .venv/bin/python

check: lint test policy pins validate ## everything CI runs, locally

test:
	$(PY) -m pytest -q

lint:
	$(PY) -m ruff check .
	$(PY) -m ruff format --check .

policy: catalog
	opa fmt --fail --list policy/
	opa test policy/
	opa eval --fail-defined -d policy/catalog.rego -i catalog.json --format raw 'data.catalog.deny[_]'

catalog:
	$(PY) -m tools.catalog export catalog > catalog.json

pins:
	$(PY) -m tools.check_pins .github

validate:
	cd terraform/org && terraform fmt -check -recursive && terraform init -backend=false -input=false >/dev/null && terraform validate
	cd terraform/aws-oidc && terraform fmt -check && terraform init -backend=false -input=false >/dev/null && terraform validate
