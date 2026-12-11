import pytest
from pydantic import ValidationError

from socio_extractors.config import Settings, load_indicators

VALID = """
indicators:
  - {code: SI.POV.GINI, name: Gini index, theme: inequality}
  - {code: SP.POP.TOTL, name: "Population, total", theme: demographics, enabled: false}
"""


def load(tmp_path, text):
    path = tmp_path / "indicators.yml"
    path.write_text(text, encoding="utf-8")
    return load_indicators(path)


def entry(**overrides):
    fields = {"code": "SI.POV.GINI", "name": "Gini", "theme": "inequality", **overrides}
    body = ", ".join(f"{key}: {value}" for key, value in fields.items())
    return f"indicators:\n  - {{{body}}}\n"


def test_valid_file_returns_enabled_indicators_only(tmp_path):
    result = load(tmp_path, VALID)
    assert [i.code for i in result] == ["SI.POV.GINI"]
    assert result[0].start_year == 2000


def test_duplicate_codes_are_rejected(tmp_path):
    text = VALID.replace("SP.POP.TOTL", "SI.POV.GINI")
    with pytest.raises(ValueError, match="duplicate indicator codes: SI.POV.GINI"):
        load(tmp_path, text)


@pytest.mark.parametrize("code", ["gini", "SI", "si.pov.gini", "SI.POV."])
def test_malformed_codes_are_rejected(tmp_path, code):
    with pytest.raises(ValidationError):
        load(tmp_path, entry(code=f"'{code}'"))


def test_unknown_key_is_rejected(tmp_path):
    with pytest.raises(ValidationError, match="enabeld"):
        load(tmp_path, entry(enabeld="true"))


def test_unknown_theme_is_rejected(tmp_path):
    with pytest.raises(ValidationError):
        load(tmp_path, entry(theme="weather"))


def test_start_year_before_1960_is_rejected(tmp_path):
    with pytest.raises(ValidationError):
        load(tmp_path, entry(start_year=1900))


def test_missing_file_raises(tmp_path):
    with pytest.raises(FileNotFoundError):
        load_indicators(tmp_path / "nope.yml")


def test_real_config_file_is_valid():
    assert load_indicators()


def test_settings_read_from_environment(monkeypatch):
    monkeypatch.setenv("RAW_BUCKET", "socio-dev-raw-123456789012-ap-southeast-1")
    assert Settings(_env_file=None).raw_bucket == "socio-dev-raw-123456789012-ap-southeast-1"


def test_settings_require_a_bucket_name_without_prefix(monkeypatch):
    monkeypatch.delenv("RAW_BUCKET", raising=False)
    with pytest.raises(ValidationError):
        Settings(_env_file=None)
    monkeypatch.setenv("RAW_BUCKET", "s3://my-bucket/")
    with pytest.raises(ValidationError):
        Settings(_env_file=None)
