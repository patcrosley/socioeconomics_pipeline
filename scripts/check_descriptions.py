"""List models, seeds and columns without a description.

Run after `dbt compile --write-catalog` (needs target/manifest.json, and uses target/catalog.json):

    python scripts/check_descriptions.py

If target/catalog.json exists, columns that exist in the warehouse but are not declared in YAML are
checked too. dbt 2.x writes it only with --write-catalog (dbt docs generate ignores the flag), so after
a plain compile or docs generate only declared columns are checked.

Exits with 1 if any mart (dim_*, fct_*, mart_*) has a model or column without a description.
Other layers are reported but do not fail the check.
"""

import json
import sys
from pathlib import Path

TARGET = Path(__file__).resolve().parent.parent / "dbt" / "target"
MART_PREFIXES = ("dim_", "fct_", "mart_")


def layer(name: str, resource_type: str) -> str:
    if resource_type == "seed":
        return "seeds"
    if name.startswith("stg_"):
        return "staging"
    if name.startswith("int_"):
        return "intermediate"
    if name.startswith(MART_PREFIXES):
        return "marts"
    return "other"


def main() -> int:
    manifest = json.loads((TARGET / "manifest.json").read_text(encoding="utf-8"))
    catalog_path = TARGET / "catalog.json"
    if catalog_path.exists():
        catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
    else:
        catalog = {"nodes": {}}
        print("note: no target/catalog.json, so only columns declared in YAML are checked\n")

    missing: dict[str, list[str]] = {}
    totals: dict[str, int] = {}

    for unique_id, node in manifest["nodes"].items():
        if node["resource_type"] not in ("model", "seed"):
            continue
        group = layer(node["name"], node["resource_type"])
        documented = {name: col.get("description", "") for name, col in node.get("columns", {}).items()}
        catalog_columns = catalog["nodes"].get(unique_id, {}).get("columns", {})
        column_names = {name.lower() for name in catalog_columns} | {name.lower() for name in documented}

        totals[group] = totals.get(group, 0) + 1 + len(column_names)
        if not node.get("description", "").strip():
            missing.setdefault(group, []).append(node["name"])
        for column in sorted(column_names):
            if not documented.get(column, "").strip():
                missing.setdefault(group, []).append(f"{node['name']}.{column}")

    for group in sorted(totals):
        gaps = missing.get(group, [])
        print(f"{group}: {totals[group] - len(gaps)}/{totals[group]} documented")
        for item in gaps:
            print(f"  missing: {item}")

    return 1 if missing.get("marts") else 0


if __name__ == "__main__":
    sys.exit(main())
