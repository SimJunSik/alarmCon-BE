# alarmcon-be

Python 3.12 + FastAPI + Docker + OpenAI API 스펙을 기본으로 하는 백엔드 템플릿입니다.

## 로컬 개발

```bash
uv venv .venv
source .venv/bin/activate
uv sync
cp .env.example .env
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

### 확인

```bash
curl http://localhost:8000/health
```

### Vibration Pattern API

```bash
curl -X POST http://localhost:8000/v1/vibration/pattern \
  -H "Content-Type: application/json" \
  -d '{
    "user_prompt": "short, sharp alert"
  }'
```

## Docker 실행

```bash
cp .env.example .env
docker compose up --build
```

## AWS 배포 가이드 (요약)

- **ECR**: Docker 이미지를 `docker build` 후 `aws ecr get-login-password`로 로그인, `docker push`.
- **ECS/Fargate**: 컨테이너 포트 `8000` 노출, 환경 변수 `.env` 내용 등록.
- **ALB**: `/health` 헬스체크로 설정.
- **보안**: `OPENAI_API_KEY`는 Secrets Manager 사용 권장.

## 환경 변수

- `OPENAI_API_KEY`: OpenAI API 키
- `OPENAI_BASE_URL`: 기본 `https://api.openai.com/v1`
- `OPENAI_MODEL`: 기본 모델
- `REQUEST_TIMEOUT_SECONDS`: 요청 타임아웃 (초)
- `CORS_ALLOW_ORIGINS`: JSON 배열 문자열 (예: `["https://example.com"]`)
