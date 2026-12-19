"""Turn a "New repository" issue form into a catalog entry.

The issue body is UNTRUSTED input: anyone who can open an issue controls it.
So this script never passes it to a shell, validates every field against a
strict allow-list, and writes the entry with yaml.safe_dump (which quotes
anything that could break the YAML). The workflow hands the body over through
an environment variable, never through ${{ }} interpolation in `run:`.

The result is a pull request, not a repository: a human on the platform team
still reviews it, and the catalog policy runs on it like on any other change.

    ISSUE_BODY="..." python -m tools.onboard catalog/
"""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path

import yaml

NAME = re.compile(r"^[a-z][a-z0-9-]{2,39}$")
NO_RESPONSE = "_No response_"
FIELDS = {
    "Repository name": "name",
    "Description": "description",
    "Owner team": "owner_team",
    "Visibility": "visibility",
    "Classification": "classification",
    "Deploys to AWS": "aws_deploy",
    "Read-only teams": "readers",
}


class OnboardingError(ValueError):
    pass


def parse_issue_form(body: str) -> dict[str, str]:
    """Split GitHub's rendered issue form ('### Label' + value) into a dict."""
    fields: dict[str, str] = {}
    label = None
    lines: list[str] = []
    for line in body.replace("\r\n", "\n").split("\n"):
        if line.startswith("### "):
            if label is not None:
                fields[label] = "\n".join(lines).strip()
            label, lines = line[4:].strip(), []
        elif label is not None:
            lines.append(line)
    if label is not None:
        fields[label] = "\n".join(lines).strip()
    return fields


def build_entry(fields: dict[str, str], known_teams: set[str], existing: set[str]) -> dict:
    missing = [label for label in FIELDS if label not in fields]
    if missing:
        raise OnboardingError(f"issue form is missing field(s): {', '.join(missing)}")
    raw = {FIELDS[label]: fields[label] for label in FIELDS}

    name = raw["name"]
    if not NAME.match(name):
        raise OnboardingError(
            f"invalid repository name {name!r}: use 3-40 lowercase letters, digits or dashes"
        )
    if name in existing:
        raise OnboardingError(f"repository {name!r} is already in the catalog")

    description = " ".join(raw["description"].split())[:200]
    if not description or description == NO_RESPONSE:
        raise OnboardingError("description is required")

    if raw["owner_team"] not in known_teams:
        raise OnboardingError(f"unknown team {raw['owner_team']!r}")
    if raw["visibility"] not in {"public", "private"}:
        raise OnboardingError(f"invalid visibility {raw['visibility']!r}")
    if raw["classification"] not in {"open", "internal", "restricted"}:
        raise OnboardingError(f"invalid classification {raw['classification']!r}")
    if raw["aws_deploy"] not in {"yes", "no"}:
        raise OnboardingError(f"invalid 'Deploys to AWS' value {raw['aws_deploy']!r}")

    readers: list[str] = []
    if raw["readers"] and raw["readers"] != NO_RESPONSE:
        readers = [t.strip() for t in raw["readers"].split(",") if t.strip()]
        unknown = [t for t in readers if t not in known_teams]
        if unknown:
            raise OnboardingError(f"unknown reader team(s): {', '.join(unknown)}")

    return {
        "name": name,
        "description": description,
        "owner_team": raw["owner_team"],
        "visibility": raw["visibility"],
        "classification": raw["classification"],
        "aws_deploy": raw["aws_deploy"] == "yes",
        "readers": readers,
    }


def append_entry(repositories_yaml: Path, entry: dict) -> None:
    """Append without re-serialising the file, so comments and order survive."""
    block = yaml.safe_dump([entry], sort_keys=False, default_flow_style=False)
    indented = "".join(f"  {line}" if line.strip() else line for line in block.splitlines(True))
    text = repositories_yaml.read_text()
    if not text.endswith("\n"):
        text += "\n"
    repositories_yaml.write_text(text + "\n" + indented)


def main(argv: list[str]) -> int:
    catalog_dir = Path(argv[1] if len(argv) > 1 else "catalog")
    teams = yaml.safe_load((catalog_dir / "teams.yaml").read_text())["teams"]
    repos_path = catalog_dir / "repositories.yaml"
    repos = yaml.safe_load(repos_path.read_text())["repositories"] or []
    try:
        entry = build_entry(
            parse_issue_form(os.environ.get("ISSUE_BODY", "")),
            known_teams={t["name"] for t in teams},
            existing={r["name"] for r in repos},
        )
    except OnboardingError as err:
        _output("error", str(err))
        print(f"rejected: {err}", file=sys.stderr)
        return 1
    append_entry(repos_path, entry)
    _output("name", entry["name"])
    print(f"added {entry['name']} to {repos_path}")
    return 0


def _output(key: str, value: str) -> None:
    target = os.environ.get("GITHUB_OUTPUT")
    if target:
        with open(target, "a") as fh:
            fh.write(f"{key}={value.replace(chr(10), ' ')}\n")


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
