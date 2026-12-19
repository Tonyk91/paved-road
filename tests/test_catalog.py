from pathlib import Path

from tools.catalog import load

ROOT = Path(__file__).resolve().parents[1]


def test_real_catalog_loads():
    catalog = load(ROOT / "catalog")
    assert {t["name"] for t in catalog["teams"]} >= {"platform", "security"}
    assert all("name" in r for r in catalog["repositories"])


def test_empty_repositories_becomes_list(tmp_path: Path):
    (tmp_path / "teams.yaml").write_text("teams:\n  - name: a\n")
    (tmp_path / "repositories.yaml").write_text("repositories:\n")
    assert load(tmp_path) == {"teams": [{"name": "a"}], "repositories": []}
