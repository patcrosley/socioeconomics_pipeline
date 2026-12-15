"""Configuration for the extractors: the indicator list (indicators.yml) and runtime settings."""

from pathlib import Path
from typing import Literal

import yaml
from pydantic import BaseModel, ConfigDict, Field, TypeAdapter
from pydantic_settings import BaseSettings, SettingsConfigDict

# extractors/src/socio_extractors/config.py -> the repository root is three folders up
INDICATORS_FILE = Path(__file__).resolve().parents[3] / "config" / "indicators.yml"
UNHCR_FILE = Path(__file__).resolve().parents[3] / "config" / "unhcr_datasets.yml"


class Indicator(BaseModel):
    model_config = ConfigDict(extra="forbid")  # a typo in a YAML key is an error, not ignored

    code: str = Field(pattern=r"^[A-Z0-9]+(\.[A-Z0-9_]+)+$")
    name: str
    theme: Literal["poverty", "inequality", "migration", "economy", "demographics", "labour"]
    start_year: int = Field(default=2000, ge=1960)
    enabled: bool = True
    note: str | None = None


class UnhcrDataset(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: str = Field(pattern=r"^[a-z][a-z_]*$")  # becomes the S3 folder name
    path: str = Field(pattern=r"^[a-z][a-z-]*$")  # endpoint under the API base URL
    start_year: int | None = Field(default=None, ge=1951)  # None = endpoint has no year filter
    params: dict[str, str | int | bool] = Field(default_factory=dict)  # fixed query parameters
    enabled: bool = True
    note: str | None = None


class Settings(BaseSettings):
    """Runtime settings, read from environment variables of the same name (or a .env file)."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    raw_bucket: str = Field(pattern=r"^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$")  # name only, no s3://
    worldbank_api_url: str = "https://api.worldbank.org/v2"
    unhcr_api_url: str = "https://api.unhcr.org/population/v1"
    page_size: int = 1000
    unhcr_page_size: int = 10000
    http_timeout_seconds: float = 30


def load_indicators(path: Path | str = INDICATORS_FILE) -> list[Indicator]:
    """Return the enabled indicators. Raises ValueError (pydantic's included) for a bad file."""
    raw = yaml.safe_load(Path(path).read_text(encoding="utf-8"))
    indicators = TypeAdapter(list[Indicator]).validate_python(raw["indicators"])

    _reject_duplicates("indicator codes", [i.code for i in indicators])
    return [i for i in indicators if i.enabled]


def load_unhcr_datasets(path: Path | str = UNHCR_FILE) -> list[UnhcrDataset]:
    """Return the enabled UNHCR datasets. Raises ValueError (pydantic's included) for a bad file."""
    raw = yaml.safe_load(Path(path).read_text(encoding="utf-8"))
    datasets = TypeAdapter(list[UnhcrDataset]).validate_python(raw["datasets"])

    _reject_duplicates("dataset names", [d.name for d in datasets])
    return [d for d in datasets if d.enabled]


def _reject_duplicates(label: str, values: list[str]) -> None:
    if duplicates := {v for v in values if values.count(v) > 1}:
        raise ValueError(f"duplicate {label}: {', '.join(sorted(duplicates))}")
