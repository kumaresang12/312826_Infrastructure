"""Base model with camelCase alias generation for all domain models."""

from __future__ import annotations

from pydantic import BaseModel, ConfigDict


def _to_camel(field_name: str) -> str:
    """Convert snake_case to camelCase."""
    parts = field_name.split("_")
    return parts[0] + "".join(w.capitalize() for w in parts[1:])


class CamelModel(BaseModel):
    """Base model that auto-generates camelCase aliases and allows population by field name."""

    model_config = ConfigDict(
        alias_generator=_to_camel,
        populate_by_name=True,
    )
