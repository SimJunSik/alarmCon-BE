import logging
from typing import Any, Dict

from fastapi import Body, FastAPI, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from httpx import HTTPError
from slowapi import Limiter
from slowapi.errors import RateLimitExceeded
from slowapi.util import get_remote_address

from app.core.config import get_settings
from app.core.logging import setup_logging
from app.schemas import HealthResponse, VibrationPatternRequest, VibrationPatternResponse
from app.services.openai_client import OpenAIClient

settings = get_settings()
setup_logging(settings.log_level)
logger = logging.getLogger(__name__)
VibrationPatternRequest.model_rebuild()

app = FastAPI(title=settings.app_name)
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_allow_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

openai_client = OpenAIClient()
limiter = Limiter(key_func=get_remote_address)
app.state.limiter = limiter


@app.exception_handler(RateLimitExceeded)
async def rate_limit_handler(request: Request, exc: RateLimitExceeded) -> JSONResponse:
    return JSONResponse(status_code=429, content={"detail": "Rate limit exceeded"})

VIBRATION_SYSTEM_PROMPT = (
    "You generate Android vibration patterns. Output ONLY a comma-separated "
    "list of non-negative integers in milliseconds starting with 0. "
    "Example: 0,150,80,300. No extra text."
)


def extract_output_text(data: Dict[str, Any]) -> str:
    text = data.get("output_text")
    if isinstance(text, str) and text.strip():
        return text.strip()

    output = data.get("output") or []
    parts: list[str] = []
    for item in output:
        if not isinstance(item, dict):
            continue
        content = item.get("content") or []
        for part in content:
            if not isinstance(part, dict):
                continue
            if part.get("type") == "output_text" and part.get("text"):
                parts.append(str(part["text"]))

    return "\n".join(parts).strip()


@app.get("/health", response_model=HealthResponse)
async def health_check() -> HealthResponse:
    return HealthResponse(status="ok")


@app.post("/v1/vibration/pattern", response_model=VibrationPatternResponse)
@limiter.limit("10/minute")
async def create_vibration_pattern(
    request: Request,
    payload: VibrationPatternRequest = Body(...),
) -> VibrationPatternResponse:
    user_prompt = (payload.user_prompt or "").strip()
    final_prompt = (
        "Create a clean, noticeable vibration pattern."
        if not user_prompt
        else f"Create a vibration pattern that feels like: {user_prompt}"
    )

    request_payload: Dict[str, Any] = {
        "model": payload.model or settings.openai_model,
        "instructions": VIBRATION_SYSTEM_PROMPT,
        "input": final_prompt,
    }

    try:
        data = await openai_client.responses(request_payload)
    except RuntimeError as exc:
        logger.exception("OpenAI API key error")
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    except HTTPError as exc:
        logger.exception("OpenAI request failed")
        raise HTTPException(status_code=502, detail="OpenAI request failed") from exc

    content = extract_output_text(data)

    if not content:
        raise HTTPException(status_code=502, detail="Empty response from model")

    return VibrationPatternResponse(
        pattern=content,
        system_prompt=VIBRATION_SYSTEM_PROMPT,
        user_prompt=final_prompt,
    )
