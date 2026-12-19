"""Fail if any workflow or action references something that is not pinned.

A tag like `actions/checkout@v4` can be moved by whoever controls the action's
repository, so a compromised upstream would run in our pipelines. A full
40-character commit SHA cannot be moved. This check enforces the SHA rule in
every repository; the organization setting `sha_pinning_required` enforces it
again on GitHub's side (defence in depth).

Allowed:
    uses: ./local/action                       (same repository)
    uses: owner/repo@<40 hex>                  (pinned action / reusable workflow)
    uses: docker://image@sha256:<64 hex>       (pinned container)

    python -m tools.check_pins .github/ templates/
"""

from __future__ import annotations

import re
import sys
from dataclasses import dataclass
from pathlib import Path

USES = re.compile(r"^\s*(?:-\s*)?uses:\s*['\"]?([^'\"\s#]+)")
SHA = re.compile(r"@[0-9a-f]{40}$")
DOCKER_DIGEST = re.compile(r"^docker://[^@]+@sha256:[0-9a-f]{64}$")
SUFFIXES = {".yml", ".yaml"}


@dataclass(frozen=True)
class Finding:
    path: str
    line: int
    ref: str

    def annotation(self) -> str:
        return (
            f"::error file={self.path},line={self.line}::"
            f"'{self.ref}' is not pinned to a full commit SHA"
        )


def is_pinned(ref: str) -> bool:
    if ref.startswith("./"):
        return True
    if ref.startswith("docker://"):
        return bool(DOCKER_DIGEST.match(ref))
    return bool(SHA.search(ref))


def scan_file(path: Path) -> list[Finding]:
    findings = []
    for number, text in enumerate(path.read_text().splitlines(), start=1):
        match = USES.match(text)
        if match and not is_pinned(match.group(1)):
            findings.append(Finding(str(path), number, match.group(1)))
    return findings


def scan(paths: list[str]) -> list[Finding]:
    files: list[Path] = []
    for raw in paths:
        p = Path(raw)
        if p.is_dir():
            files.extend(f for f in sorted(p.rglob("*")) if f.suffix in SUFFIXES)
        elif p.suffix in SUFFIXES:
            files.append(p)
    return [finding for f in files for finding in scan_file(f)]


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print("usage: python -m tools.check_pins <path> [<path> ...]", file=sys.stderr)
        return 2
    findings = scan(argv[1:])
    for finding in findings:
        print(finding.annotation())
    print(f"checked {len(argv) - 1} path(s): {len(findings)} unpinned reference(s)")
    return 1 if findings else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
