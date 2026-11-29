#!/usr/bin/env bash
# CPU·메모리 기준 Target Tracking 정책과 최대 대수·워밍업을 건다.
# 사용법: CPU_TARGET=60 MEM_TARGET=80 bash infra/week3/scaling.sh
set -euo pipefail
source "$(dirname "$0")/common.sh"
CPU_TARGET=${CPU_TARGET:-60} MEM_TARGET=${MEM_TARGET:-80}
aws autoscaling put-scaling-policy --auto-scaling-group-name "$ASG" \
  --policy-name umc-cpu-tracking --policy-type TargetTrackingScaling \
  --target-tracking-configuration "{\"PredefinedMetricSpecification\":{\"PredefinedMetricType\":\"ASGAverageCPUUtilization\"},\"TargetValue\":$CPU_TARGET}" \
  --query PolicyARN --output text
aws autoscaling put-scaling-policy --auto-scaling-group-name "$ASG" \
  --policy-name umc-mem-tracking --policy-type TargetTrackingScaling \
  --target-tracking-configuration "{\"CustomizedMetricSpecification\":{\"Namespace\":\"CWAgent\",\"MetricName\":\"mem_used_percent\",\"Dimensions\":[{\"Name\":\"AutoScalingGroupName\",\"Value\":\"$ASG\"}],\"Statistic\":\"Average\"},\"TargetValue\":$MEM_TARGET}" \
  --query PolicyARN --output text
aws autoscaling update-auto-scaling-group --auto-scaling-group-name "$ASG" --max-size 3 --default-instance-warmup 120
aws autoscaling describe-policies --auto-scaling-group-name "$ASG" \
  --query 'ScalingPolicies[].{name:PolicyName,alarms:Alarms[].AlarmName}' --output json
