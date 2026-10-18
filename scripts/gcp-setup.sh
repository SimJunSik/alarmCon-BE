#!/bin/bash
# One-time GCP setup for deploying alarmcon-be to Cloud Run from GitHub Actions.
# Usage: PROJECT_ID=my-project ./scripts/gcp-setup.sh
set -euo pipefail

PROJECT_ID="${PROJECT_ID:?Set PROJECT_ID}"
REGION="${REGION:-asia-northeast1}"
GITHUB_REPO="${GITHUB_REPO:-SimJunSik/alarmCon-BE}"
REPOSITORY="alarmcon"
RUN_SA="alarmcon-run"
DEPLOY_SA="alarmcon-deploy"
POOL="github"
PROVIDER="github-actions"

RUN_SA_EMAIL="${RUN_SA}@${PROJECT_ID}.iam.gserviceaccount.com"
DEPLOY_SA_EMAIL="${DEPLOY_SA}@${PROJECT_ID}.iam.gserviceaccount.com"

echo "=== GCP setup for alarmcon-be (project: ${PROJECT_ID}, region: ${REGION}) ==="

gcloud config set project "$PROJECT_ID"
PROJECT_NUMBER="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"

# Enable APIs
gcloud services enable \
  run.googleapis.com \
  artifactregistry.googleapis.com \
  secretmanager.googleapis.com \
  iamcredentials.googleapis.com \
  sts.googleapis.com

# Artifact Registry repo (keep only the 5 most recent images to minimize storage cost)
gcloud artifacts repositories describe "$REPOSITORY" --location="$REGION" >/dev/null 2>&1 || \
  gcloud artifacts repositories create "$REPOSITORY" \
    --repository-format=docker \
    --location="$REGION"
cat > /tmp/alarmcon-ar-cleanup.json <<'EOF'
[
  {"name": "keep-recent", "action": {"type": "Keep"}, "mostRecentVersions": {"keepCount": 5}},
  {"name": "delete-old", "action": {"type": "Delete"}, "condition": {"tagState": "ANY"}}
]
EOF
gcloud artifacts repositories set-cleanup-policies "$REPOSITORY" \
  --location="$REGION" \
  --policy=/tmp/alarmcon-ar-cleanup.json \
  --no-dry-run
rm -f /tmp/alarmcon-ar-cleanup.json

# OpenAI API key secret
if ! gcloud secrets describe openai-api-key >/dev/null 2>&1; then
  if [ -z "${OPENAI_API_KEY:-}" ]; then
    read -rsp "OPENAI_API_KEY: " OPENAI_API_KEY
    echo
  fi
  printf '%s' "$OPENAI_API_KEY" | gcloud secrets create openai-api-key --data-file=-
fi

# Runtime service account (used by the Cloud Run service)
gcloud iam service-accounts describe "$RUN_SA_EMAIL" >/dev/null 2>&1 || \
  gcloud iam service-accounts create "$RUN_SA" --display-name="alarmcon Cloud Run runtime"
gcloud secrets add-iam-policy-binding openai-api-key \
  --member="serviceAccount:${RUN_SA_EMAIL}" \
  --role="roles/secretmanager.secretAccessor" >/dev/null

# Deploy service account (used by GitHub Actions)
gcloud iam service-accounts describe "$DEPLOY_SA_EMAIL" >/dev/null 2>&1 || \
  gcloud iam service-accounts create "$DEPLOY_SA" --display-name="alarmcon GitHub Actions deployer"
for role in roles/run.admin roles/artifactregistry.writer; do
  gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:${DEPLOY_SA_EMAIL}" \
    --role="$role" \
    --condition=None >/dev/null
done
gcloud iam service-accounts add-iam-policy-binding "$RUN_SA_EMAIL" \
  --member="serviceAccount:${DEPLOY_SA_EMAIL}" \
  --role="roles/iam.serviceAccountUser" >/dev/null

# Workload Identity Federation (keyless auth from GitHub Actions)
gcloud iam workload-identity-pools describe "$POOL" --location=global >/dev/null 2>&1 || \
  gcloud iam workload-identity-pools create "$POOL" \
    --location=global \
    --display-name="GitHub Actions"
gcloud iam workload-identity-pools providers describe "$PROVIDER" \
  --location=global --workload-identity-pool="$POOL" >/dev/null 2>&1 || \
  gcloud iam workload-identity-pools providers create-oidc "$PROVIDER" \
    --location=global \
    --workload-identity-pool="$POOL" \
    --issuer-uri="https://token.actions.githubusercontent.com" \
    --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository" \
    --attribute-condition="assertion.repository == '${GITHUB_REPO}'"
gcloud iam service-accounts add-iam-policy-binding "$DEPLOY_SA_EMAIL" \
  --member="principalSet://iam.googleapis.com/projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${POOL}/attribute.repository/${GITHUB_REPO}" \
  --role="roles/iam.workloadIdentityUser" >/dev/null

WIF_PROVIDER="projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${POOL}/providers/${PROVIDER}"

echo ""
echo "=== Setup complete ==="
echo ""
echo "Add these GitHub repository variables (Settings > Secrets and variables > Actions > Variables):"
echo "  GCP_PROJECT_ID   = ${PROJECT_ID}"
echo "  GCP_REGION       = ${REGION}"
echo "  GCP_WIF_PROVIDER = ${WIF_PROVIDER}"
echo "  GCP_DEPLOY_SA    = ${DEPLOY_SA_EMAIL}"
echo ""
echo "Or with gh CLI:"
echo "  gh variable set GCP_PROJECT_ID --body '${PROJECT_ID}'"
echo "  gh variable set GCP_REGION --body '${REGION}'"
echo "  gh variable set GCP_WIF_PROVIDER --body '${WIF_PROVIDER}'"
echo "  gh variable set GCP_DEPLOY_SA --body '${DEPLOY_SA_EMAIL}'"
echo ""
echo "Custom domain (after first deploy):"
echo "  gcloud beta run domain-mappings create --service=alarmcon-be --domain=alarmcon.xyz --region=${REGION}"
