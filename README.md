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

## GCP Cloud Run 배포

`main` 브랜치에 push하면 GitHub Actions([deploy.yml](.github/workflows/deploy.yml))가 이미지를 빌드해 Artifact Registry에 올리고 Cloud Run에 배포합니다.

- **과금**: 요청 기반 과금(`--cpu-throttling`), `min-instances=0`이라 트래픽이 없으면 비용이 발생하지 않습니다.
- **스케일**: `max-instances=3`, `concurrency=80`
- **시크릿**: `OPENAI_API_KEY`는 Secret Manager(`openai-api-key`)에서 주입됩니다.
- **인증**: GitHub Actions는 Workload Identity Federation으로 키 없이 인증합니다.

### 최초 1회 설정

```bash
gcloud auth login
PROJECT_ID=<gcp-project-id> ./scripts/gcp-setup.sh
```

스크립트가 끝나면 출력되는 `GCP_PROJECT_ID`, `GCP_REGION`, `GCP_WIF_PROVIDER`, `GCP_DEPLOY_SA`를 GitHub 저장소 Variables에 등록합니다.

### OpenAI API 키 변경

```bash
printf '%s' "sk-..." | gcloud secrets versions add openai-api-key --data-file=-
```

새 리비전이 배포될 때 최신 버전이 반영됩니다.

## 환경 변수

- `OPENAI_API_KEY`: OpenAI API 키
- `OPENAI_BASE_URL`: 기본 `https://api.openai.com/v1`
- `OPENAI_MODEL`: 기본 모델
- `REQUEST_TIMEOUT_SECONDS`: 요청 타임아웃 (초)
- `CORS_ALLOW_ORIGINS`: JSON 배열 문자열 (예: `["https://example.com"]`)
