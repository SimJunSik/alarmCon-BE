FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

RUN addgroup --system appgroup && adduser --system --ingroup appgroup appuser

RUN pip install --no-cache-dir uv

COPY pyproject.toml uv.lock ./
RUN uv venv /app/.venv \
    && uv sync --frozen --no-dev

COPY app ./app

EXPOSE 8000

ENV VIRTUAL_ENV=/app/.venv
ENV PATH="$VIRTUAL_ENV/bin:$PATH"

USER appuser

# Cloud Run injects PORT (default 8080); fall back to 8000 for local docker compose
CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000}"]
