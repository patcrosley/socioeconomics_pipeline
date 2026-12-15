import pytest
from pydantic import ValidationError

from socio_extractors.config import load_unhcr_datasets

VALID = """
datasets:
  - {name: population, path: population, start_year: 2000, params: {coo_all: true}}
  - {name: countries, path: countries}
  - {name: asylum_decisions, path: asylum-decisions, enabled: false}
"""


def load(tmp_path, text):
    path = tmp_path / "unhcr_datasets.yml"
    path.write_text(text, encoding="utf-8")
    return load_unhcr_datasets(path)


def entry(**overrides):
    fields = {"name": "population", "path": "population", **overrides}
    body = ", ".join(f"{key}: {value}" for key, value in fields.items())
    return f"datasets:\n  - {{{body}}}\n"


def test_valid_file_returns_enabled_datasets_only(tmp_path):
    result = load(tmp_path, VALID)
    assert [d.name for d in result] == ["population", "countries"]
    assert result[0].params == {"coo_all": True}
    assert result[1].start_year is None
    assert result[1].params == {}


def test_duplicate_names_are_rejected(tmp_path):
    text = VALID.replace("name: countries", "name: population")
    with pytest.raises(ValueError, match="duplicate dataset names: population"):
        load(tmp_path, text)


@pytest.mark.parametrize("overrides", [{"name": "Population"}, {"path": "/population"}])
def test_malformed_name_or_path_is_rejected(tmp_path, overrides):
    with pytest.raises(ValidationError):
        load(tmp_path, entry(**overrides))


def test_unknown_key_is_rejected(tmp_path):
    with pytest.raises(ValidationError, match="enabeld"):
        load(tmp_path, entry(enabeld="true"))


def test_start_year_before_1951_is_rejected(tmp_path):
    with pytest.raises(ValidationError):
        load(tmp_path, entry(start_year=1900))


def test_real_file_loads_with_population_and_countries():
    datasets = {d.name: d for d in load_unhcr_datasets()}
    assert set(datasets) == {"population", "countries"}
    assert datasets["population"].params == {"coo_all": True, "coa_all": True}
