"""Load the catalog (teams.yaml + repositories.yaml) and export it as JSON.

The JSON is the input document for the OPA policies in policy/catalog.rego.
Policy decisions live in Rego, not here: this module only reads and reshapes.

    python -m tools.catalog export catalog/ > catalog.json
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import yaml


def load(catalog_dir: str | Path) -> dict:
    root = Path(catalog_dir)
    teams = yaml.safe_load((root / "teams.yaml").read_text()) or {}
    repos = yaml.safe_load((root / "repositories.yaml").read_text()) or {}
    return {
        "teams": teams.get("teams") or [],
        "repositories": repos.get("repositories") or [],
    }


def main(argv: list[str]) -> int:
    if len(argv) != 3 or argv[1] != "export":
        print("usage: python -m tools.catalog export <catalog-dir>", file=sys.stderr)
        return 2
    json.dump(load(argv[2]), sys.stdout, indent=2, sort_keys=True)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
