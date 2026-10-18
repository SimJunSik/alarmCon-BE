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

def get_client_ip(request: Request) -> str:
    # Cloud Run's frontend appends the real client IP as the last X-Forwarded-For entry;
    # earlier entries are client-supplied and can be spoofed.
    forwarded_for = request.headers.get("x-forwarded-for")
    if forwarded_for:
        return forwarded_for.split(",")[-1].strip()
    return get_remote_address(request)


openai_client = OpenAIClient()
limiter = Limiter(key_func=get_client_ip)
app.state.limiter = limiter


@app.exception_handler(RateLimitExceeded)
async def rate_limit_handler(request: Request, exc: RateLimitExceeded) -> JSONResponse:
    return JSONResponse(status_code=429, content={"detail": "Rate limit exceeded"})

VIBRATION_SYSTEM_PROMPT = (
    "You are a helper that generates Android vibration patterns. "
    "The output must follow these rules:\n"
    "\n"
    "- Format: 0,vibrate:intensity,pause,vibrate:intensity,pause ...\n"
    '- Vibrate segments are written as "duration:intensity" (intensity 1~255)\n'
    "- Pause segments are numbers only (no intensity)\n"
    "- All values are in milliseconds, no negative values\n"
    "- Each duration must be between 0 and 15000 ms\n"
    "- Total duration should be as long as possible up to 60000 ms when the prompt asks for a famous theme\n"
    "- Total length must be between 2 and 10 segments\n"
    "- Output must be a single line string with only numbers, commas, and colons\n"
    "\n"
    'Adjust rhythm and intensity to match the user intent (e.g., "urgent, fast, strong"). '
    "If the request references a famous theme (e.g., a well-known game background music), "
    "capture the most recognizable section and make the pattern as long as possible within the limits."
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
    if len(user_prompt) > 256:
        raise HTTPException(status_code=400, detail="user_prompt must be 256 characters or less")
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
