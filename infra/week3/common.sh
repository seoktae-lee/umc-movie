# 3주차 스크립트 공통 값. CloudShell(ap-southeast-2)에서 source 한다.
export AWS_DEFAULT_REGION=ap-southeast-2 AWS_PAGER=""
ASG=umc-movie-week1
DB_ID=umc-movie-week1
ROLE=umc-movie-week1-ec2
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REGISTRY="$ACCOUNT_ID.dkr.ecr.$AWS_DEFAULT_REGION.amazonaws.com"

in_service() {
  aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`].InstanceId' --output text
}

# 사용법: run_on_all "명령" — ASG의 InService 인스턴스 전부에서 실행하고 결과를 출력한다.
run_on_all() {
  local ids; ids=$(in_service)
  python3 -c 'import json,sys; json.dump({"commands":[sys.argv[1]]},open("/tmp/umc-week3-cmd.json","w"))' "$1"
  local cid; cid=$(aws ssm send-command --instance-ids $ids --document-name AWS-RunShellScript \
    --timeout-seconds 900 --parameters file:///tmp/umc-week3-cmd.json --query Command.CommandId --output text)
  for id in $ids; do
    aws ssm wait command-executed --command-id "$cid" --instance-id "$id" 2>/dev/null || true
    echo "== $id"
    aws ssm get-command-invocation --command-id "$cid" --instance-id "$id" \
      --query '[Status,StandardOutputContent,StandardErrorContent]' --output text
  done
}
