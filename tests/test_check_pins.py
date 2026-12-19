from pathlib import Path

from tools.check_pins import is_pinned, main, scan

SHA = "3d3c42e5aac5ba805825da76410c181273ba90b1"


def test_full_sha_is_pinned():
    assert is_pinned(f"actions/checkout@{SHA}")


def test_reusable_workflow_with_sha_is_pinned():
    assert is_pinned(f"org/platform/.github/workflows/ci.yml@{SHA}")


def test_tag_is_not_pinned():
    assert not is_pinned("actions/checkout@v4")


def test_branch_is_not_pinned():
    assert not is_pinned("org/platform/.github/workflows/ci.yml@main")


def test_short_sha_is_not_pinned():
    assert not is_pinned("actions/checkout@3d3c42e")


def test_local_action_is_allowed():
    assert is_pinned("./.github/actions/require-pinned-actions")


def test_docker_needs_digest():
    assert not is_pinned("docker://alpine:3.20")
    assert is_pinned("docker://alpine@sha256:" + "a" * 64)


def test_scan_reports_file_and_line(tmp_path: Path):
    wf = tmp_path / "ci.yml"
    wf.write_text(
        "jobs:\n"
        "  build:\n"
        "    steps:\n"
        f"      - uses: actions/checkout@{SHA} # v7.0.1\n"
        "      - uses: actions/setup-python@v5\n"
        "      - name: x\n"
        "        uses: 'some/action@main'\n"
    )
    findings = scan([str(tmp_path)])
    assert [(f.line, f.ref) for f in findings] == [
        (5, "actions/setup-python@v5"),
        (7, "some/action@main"),
    ]
    assert findings[0].annotation().startswith(f"::error file={wf},line=5::")


def test_main_exit_codes(tmp_path: Path):
    good = tmp_path / "good.yml"
    good.write_text(f"steps:\n  - uses: actions/checkout@{SHA}\n")
    bad = tmp_path / "bad.yaml"
    bad.write_text("steps:\n  - uses: actions/checkout@v4\n")
    assert main(["x", str(good)]) == 0
    assert main(["x", str(bad)]) == 1


ROOT = Path(__file__).resolve().parents[1]


def test_this_repository_is_fully_pinned():
    assert scan([str(ROOT / ".github")]) == []


def test_rendered_golden_path_template_is_fully_pinned(tmp_path: Path):
    """Terraform replaces the placeholders; the rendered result must pass the check."""
    template = ROOT / "templates" / "golden-path" / ".github"
    for src in template.rglob("*.yml"):
        out = tmp_path / src.relative_to(template)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(
            src.read_text()
            .replace("__PLATFORM_REPO__", "Tonyk91/paved-road")
            .replace("__PLATFORM_SHA__", SHA)
        )
    assert scan([str(tmp_path)]) == []
    # ...and an unrendered placeholder would be caught, not silently accepted.
    assert scan([str(template)]) != []
