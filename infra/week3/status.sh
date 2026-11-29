#!/usr/bin/env bash
# ASG 대수·활동, 대상 그룹 상태, RDS 연결 상한을 한 번에 본다.
set -euo pipefail
source "$(dirname "$0")/common.sh"
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
  --query 'AutoScalingGroups[0].{min:MinSize,desired:DesiredCapacity,max:MaxSize,warmup:DefaultInstanceWarmup,hc:HealthCheckType,instances:Instances[].[InstanceId,LifecycleState,HealthStatus]}' --output json
aws autoscaling describe-scaling-activities --auto-scaling-group-name "$ASG" --max-items 5 \
  --query 'Activities[].[StartTime,StatusCode,Description]' --output text
TG=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" --query 'AutoScalingGroups[0].TargetGroupARNs[0]' --output text)
aws elbv2 describe-target-health --target-group-arn "$TG" --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output text
if [[ "${1:-}" == db ]]; then
  run_on_all "DBH=\$(aws rds describe-db-instances --region ap-southeast-2 --db-instance-identifier $DB_ID --query 'DBInstances[0].Endpoint.Address' --output text); export MYSQL_PWD=\$(aws ssm get-parameter --region ap-southeast-2 --name /umc-movie/week1/db-password --with-decryption --query Parameter.Value --output text); docker run --rm -e MYSQL_PWD mysql:8.4 mysql -h \$DBH -u admin -Nse \"SELECT @@max_connections; SHOW GLOBAL STATUS WHERE Variable_name IN ('Max_used_connections','Threads_connected','Threads_running')\""
fi
