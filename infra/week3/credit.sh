#!/usr/bin/env bash
# t3 CPU 크레딧 모드를 바꾼다. 실행 중 서버 + 시작 템플릿 새 버전(스케일아웃 서버용) 모두.
# 새 t3 Standard 서버는 크레딧 0에서 시작해 10% 기준선으로 묶이므로 측정 동안만 unlimited를 쓴다.
# 사용법: bash infra/week3/credit.sh unlimited   /   bash infra/week3/credit.sh standard
set -euo pipefail
source "$(dirname "$0")/common.sh"
MODE=$1
for id in $(in_service); do
  aws ec2 modify-instance-credit-specification \
    --instance-credit-specifications "InstanceId=$id,CpuCredits=$MODE" \
    --query 'SuccessfulInstanceCreditSpecifications[].InstanceId' --output text
done
LATEST=$(aws ec2 describe-launch-templates --launch-template-names "$ASG" --query 'LaunchTemplates[0].LatestVersionNumber' --output text)
VERSION=$(aws ec2 create-launch-template-version --launch-template-name "$ASG" --source-version "$LATEST" \
  --launch-template-data "{\"CreditSpecification\":{\"CpuCredits\":\"$MODE\"}}" \
  --query LaunchTemplateVersion.VersionNumber --output text)
aws autoscaling update-auto-scaling-group --auto-scaling-group-name "$ASG" \
  --launch-template "LaunchTemplateName=$ASG,Version=$VERSION"
echo "credit=$MODE template=$VERSION"
