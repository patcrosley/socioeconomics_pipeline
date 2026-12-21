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
from collections import defaultdict
from pathlib import Path

TARGET = Path(__file__).resolve().parent.parent / "dbt" / "target"
LAYERS = {"stg_": "staging", "int_": "intermediate", "dim_": "marts", "fct_": "marts", "mart_": "marts"}


def layer(node: dict) -> str:
    if node["resource_type"] == "seed":
        return "seeds"
    return next((group for prefix, group in LAYERS.items() if node["name"].startswith(prefix)), "other")


def main() -> int:
    manifest = json.loads((TARGET / "manifest.json").read_text(encoding="utf-8"))
    catalog_path = TARGET / "catalog.json"
    if catalog_path.exists():
        catalog = json.loads(catalog_path.read_text(encoding="utf-8"))["nodes"]
    else:
        catalog = {}
        print("note: no target/catalog.json, so only columns declared in YAML are checked\n")

    checked = defaultdict(list)  # layer -> [(item, description)]
    for unique_id, node in manifest["nodes"].items():
        if node["resource_type"] not in ("model", "seed"):
            continue
        columns = {name.lower(): col.get("description", "") for name, col in node["columns"].items()}
        for name in catalog.get(unique_id, {}).get("columns", {}):
            columns.setdefault(name.lower(), "")

        items = checked[layer(node)]
        items.append((node["name"], node.get("description", "")))
        items += [(f"{node['name']}.{name}", desc) for name, desc in sorted(columns.items())]

    failed = False
    for group, items in sorted(checked.items()):
        missing = [item for item, desc in items if not desc.strip()]
        print(f"{group}: {len(items) - len(missing)}/{len(items)} documented")
        for item in missing:
            print(f"  missing: {item}")
        failed = failed or (group == "marts" and bool(missing))
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
