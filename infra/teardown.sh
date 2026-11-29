#!/usr/bin/env bash
# Infra 워크북(1~3주차)을 마친 뒤 비용이 나가는 리소스를 모두 지운다.
# RDS는 실습 데이터만 있어 최종 스냅샷 없이 삭제한다. 되돌릴 수 없다.
set -uo pipefail
export AWS_DEFAULT_REGION=ap-southeast-2 AWS_PAGER=""
NAME=umc-movie-week1
ROLE=$NAME-ec2
step() { echo "== $*"; }

step "ASG 삭제 (스케일링 정책·Target Tracking 알람 포함)"
aws autoscaling delete-auto-scaling-group --auto-scaling-group-name "$NAME" --force-delete
while aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$NAME" \
  --query 'AutoScalingGroups[0].AutoScalingGroupName' --output text | grep -q "$NAME"; do sleep 10; done

step "남은 EC2 종료 (1주차 단일 측정 서버 등)"
IDS=$(aws ec2 describe-instances --filters "Name=tag:Name,Values=$NAME*" Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query 'Reservations[].Instances[].InstanceId' --output text)
[[ -n "$IDS" ]] && aws ec2 terminate-instances --instance-ids $IDS >/dev/null && aws ec2 wait instance-terminated --instance-ids $IDS

step "시작 템플릿 삭제"
aws ec2 delete-launch-template --launch-template-name "$NAME" >/dev/null

step "ALB·대상 그룹 삭제"
ALB=$(aws elbv2 describe-load-balancers --names "$NAME" --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null)
[[ -n "$ALB" && "$ALB" != None ]] && aws elbv2 delete-load-balancer --load-balancer-arn "$ALB" && aws elbv2 wait load-balancers-deleted --load-balancer-arns "$ALB"
TG=$(aws elbv2 describe-target-groups --names "$NAME" --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null)
# 리스너가 정리되기 전에는 ResourceInUse가 나므로 재시도한다.
[[ -n "$TG" && "$TG" != None ]] && for i in $(seq 1 12); do aws elbv2 delete-target-group --target-group-arn "$TG" 2>/dev/null && break; sleep 10; done

step "RDS 삭제 (스냅샷 없음)"
aws rds delete-db-instance --db-instance-identifier "$NAME" --skip-final-snapshot --delete-automated-backups >/dev/null && \
  aws rds wait db-instance-deleted --db-instance-identifier "$NAME"
aws rds delete-db-subnet-group --db-subnet-group-name "$NAME"

step "보안 그룹 삭제 (ALB 네트워크 인터페이스가 사라질 때까지 재시도)"
VPC=$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text)
for g in db ec2 alb; do
  SG=$(aws ec2 describe-security-groups --filters Name=vpc-id,Values="$VPC" Name=group-name,Values="$NAME-$g" --query 'SecurityGroups[0].GroupId' --output text)
  [[ "$SG" == None ]] && continue
  for i in $(seq 1 30); do aws ec2 delete-security-group --group-id "$SG" 2>/dev/null && break; sleep 10; done
done

step "ECR 저장소 삭제 (이미지 포함)"
aws ecr delete-repository --repository-name "$NAME" --force >/dev/null

step "SSM 파라미터 삭제 (/umc-movie/week1, /umc-movie/week2)"
for path in /umc-movie/week1 /umc-movie/week2; do
  P=$(aws ssm get-parameters-by-path --path "$path" --recursive --query 'Parameters[].Name' --output text)
  [[ -n "$P" ]] && aws ssm delete-parameters --names $P >/dev/null
done

step "IAM 역할 삭제"
for arn in $(aws iam list-attached-role-policies --role-name "$ROLE" --query 'AttachedPolicies[].PolicyArn' --output text); do
  aws iam detach-role-policy --role-name "$ROLE" --policy-arn "$arn"
done
for p in $(aws iam list-role-policies --role-name "$ROLE" --query 'PolicyNames[]' --output text); do
  aws iam delete-role-policy --role-name "$ROLE" --policy-name "$p"
done
aws iam remove-role-from-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE"
aws iam delete-instance-profile --instance-profile-name "$ROLE"
aws iam delete-role --role-name "$ROLE"

step "남은 Target Tracking 알람 확인"
aws cloudwatch describe-alarms --alarm-name-prefix "TargetTracking-$NAME" --query 'MetricAlarms[].AlarmName' --output text
echo "정리 완료"
