from __future__ import annotations

from typing import Optional

from pydantic import BaseModel, Field


class HealthResponse(BaseModel):
    status: str


class VibrationPatternRequest(BaseModel):
    user_prompt: Optional[str] = ""
    model: Optional[str] = None


class VibrationPatternResponse(BaseModel):
    pattern: str
    system_prompt: str
    user_prompt: str
