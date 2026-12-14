"""Configuration for the extractors: the indicator list (indicators.yml) and runtime settings."""

from pathlib import Path
from typing import Literal

import yaml
from pydantic import BaseModel, ConfigDict, Field, TypeAdapter
from pydantic_settings import BaseSettings, SettingsConfigDict

# extractors/src/socio_extractors/config.py -> repository root - 3 lvls down
INDICATORS_FILE = Path(__file__).resolve().parents[3] / "config" / "indicators.yml"


# pydantic data validation for indicators
class Indicator(BaseModel):
    model_config = ConfigDict(extra="forbid")  # to prevent igoring errors

    # World Bank code: upper-case/digit segments joined by dots, e.g. SI.POV.GINI
    code: str = Field(pattern=r"^[A-Z0-9]+(\.[A-Z0-9]+)+$")
    name: str
    theme: Literal["poverty", "inequality", "migration", "economy", "demographics", "labour"]
    start_year: int = Field(default=2000, ge=1960)
    enabled: bool = True
    # optional field, either a string or None, = None makes the field optional
    note: str | None = None


class Settings(BaseSettings):
    """Runtime settings, read from environment variables of the same name (or an .env file)."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    # pattern: S3 bucket name only - without s3://
    raw_bucket: str = Field(pattern="^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$")
    worldbank_api_url: str = "https://api.worldbank.org/v2"
    page_size: int = 1000
    http_timeout_seconds: float = 30


def load_indicators(path: Path | str = INDICATORS_FILE) -> list[Indicator]:
    """Return the enabled indicators. Raises ValueError for a bad file."""

    raw = yaml.safe_load(Path(path).read_text(encoding="utf-8"))
    indicators = TypeAdapter(list[Indicator]).validate_python(raw["indicators"])

    codes = [i.code for i in indicators]
    if duplicates := {c for c in codes if codes.count(c) > 1}:
        raise ValueError(f"duplicate indicator codes: {','.join(sorted(duplicates))}")

    return [i for i in indicators if i.enabled]
