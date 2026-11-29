#!/usr/bin/env bash
# 11/28에 멈춰 둔 1주차 자원을 다시 켠다. (RDS 시작 → ASG 2대)
set -euo pipefail
source "$(dirname "$0")/common.sh"
STATUS=$(aws rds describe-db-instances --db-instance-identifier "$DB_ID" --query 'DBInstances[0].DBInstanceStatus' --output text)
[[ "$STATUS" == stopped ]] && aws rds start-db-instance --db-instance-identifier "$DB_ID" >/dev/null
aws rds wait db-instance-available --db-instance-identifier "$DB_ID"
aws autoscaling update-auto-scaling-group --auto-scaling-group-name "$ASG" --min-size 2 --desired-capacity 2 --max-size 3
echo "RDS available, ASG desired 2"
