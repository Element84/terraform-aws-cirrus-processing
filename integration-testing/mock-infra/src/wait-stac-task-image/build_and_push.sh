#!/bin/bash
# Build and push wait-stac-task image to ECR
# This script is called by Terraform to manage test infrastructure

set -e

# ECR configuration (provided by Terraform via environment variables)
ECR_REGISTRY="${ECR_REGISTRY:?ECR_REGISTRY environment variable is required}"
ECR_REPO="${ECR_REPO:?ECR_REPO environment variable is required}"
IMAGE_TAG="${IMAGE_TAG:?IMAGE_TAG environment variable is required}"
AWS_REGION="${AWS_REGION:?AWS_REGION environment variable is required}"
FULL_IMAGE="${ECR_REGISTRY}/${ECR_REPO}:${IMAGE_TAG}"

echo "🔑 Authenticating to ECR..."
aws ecr get-login-password --region "$AWS_REGION" | \
  docker login --username AWS --password-stdin "$ECR_REGISTRY"

echo "🔨 Building and pushing Docker image for AMD64 using buildx..."
# Use buildx with --push for consistency with ARM64 build
docker buildx build \
  --platform linux/amd64 \
  --provenance=false \
  --sbom=false \
  --push \
  -t "$FULL_IMAGE" \
  .

echo "✅ AMD64 Image built and pushed successfully: ${FULL_IMAGE}"
