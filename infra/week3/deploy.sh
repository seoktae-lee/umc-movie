#!/usr/bin/env bash
# 3주차 이미지를 빌드·푸시하고 시작 템플릿 새 버전으로 순차 교체한다.
# 사용법: DB_POOL_SIZE=20 MOVIE_RECORD_LEAN_WRITE=true bash infra/week3/deploy.sh
set -euo pipefail
source "$(dirname "$0")/common.sh"
TAG="week3-$(git rev-parse --short HEAD)"
IMAGE="$REGISTRY/umc-movie-week1:$TAG"
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY"
if ! aws ecr describe-images --repository-name umc-movie-week1 --image-ids imageTag="$TAG" >/dev/null 2>&1; then
  docker build -t "$IMAGE" .
  docker push "$IMAGE"
fi
# 메모리 지표를 CloudWatch Agent가 PutMetricData로 보낼 수 있게 한다.
aws iam attach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy
export IMAGE DB_POOL_SIZE="${DB_POOL_SIZE:-10}" MOVIE_RECORD_LEAN_WRITE="${MOVIE_RECORD_LEAN_WRITE:-false}"
python3 - <<'PY'
import base64, json, os
src = open('infra/week3/bootstrap-ec2.sh').read()
head = '#!/bin/bash\nAPP_IMAGE={IMAGE}\nDB_POOL_SIZE={DB_POOL_SIZE}\nMOVIE_RECORD_LEAN_WRITE={MOVIE_RECORD_LEAN_WRITE}\n'.format(**os.environ)
src = src.replace('#!/bin/bash\n', head, 1)
json.dump({'UserData': base64.b64encode(src.encode()).decode()}, open('/tmp/umc-week3-template.json', 'w'))
PY
LATEST=$(aws ec2 describe-launch-templates --launch-template-names "$ASG" --query 'LaunchTemplates[0].LatestVersionNumber' --output text)
VERSION=$(aws ec2 create-launch-template-version --launch-template-name "$ASG" --source-version "$LATEST" \
  --launch-template-data file:///tmp/umc-week3-template.json --query LaunchTemplateVersion.VersionNumber --output text)
aws autoscaling start-instance-refresh --auto-scaling-group-name "$ASG" --strategy Rolling \
  --desired-configuration "{\"LaunchTemplate\":{\"LaunchTemplateName\":\"$ASG\",\"Version\":\"$VERSION\"}}" \
  --preferences '{"MinHealthyPercentage":100,"MaxHealthyPercentage":150,"InstanceWarmup":60,"SkipMatching":false}' \
  --query InstanceRefreshId --output text
echo "image=$IMAGE template=$VERSION pool=$DB_POOL_SIZE lean=$MOVIE_RECORD_LEAN_WRITE"
