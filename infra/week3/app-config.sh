#!/usr/bin/env bash
# 실험 단계마다 앱 컨테이너만 같은 이미지로 다시 띄운다. (풀 크기·쓰기 경로 비교용)
# 사용법: bash infra/week3/app-config.sh <풀 크기> <lean true|false>
# 주의: 컨테이너가 재시작되는 동안 그 서버는 요청을 못 받는다. 측정 전에만 쓰고 한 대씩 바꾼다.
set -euo pipefail
source "$(dirname "$0")/common.sh"
POOL=$1 LEAN=$2
CMD=$(cat <<SH
set -eu
IMG=\$(docker inspect -f '{{.Config.Image}}' umc-movie)
docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' umc-movie | grep -v -e '^DB_POOL_SIZE=' -e '^MOVIE_RECORD_LEAN_WRITE=' -e '^PATH=' -e '^JAVA_HOME=' -e '^LANG=' -e '^LANGUAGE=' -e '^LC_ALL=' -e '^JAVA_VERSION=' > /tmp/umc.env
echo DB_POOL_SIZE=$POOL >> /tmp/umc.env
echo MOVIE_RECORD_LEAN_WRITE=$LEAN >> /tmp/umc.env
docker rm -f umc-movie >/dev/null
docker run -d --name umc-movie --restart unless-stopped -p 8080:8080 -p 127.0.0.1:9091:9091 --env-file /tmp/umc.env "\$IMG" >/dev/null
rm -f /tmp/umc.env
for i in \$(seq 1 60); do curl -fs localhost:8080/health >/dev/null && break; sleep 2; done
curl -fs localhost:9091/actuator/prometheus | grep -m1 '^hikaricp_connections_max'
SH
)
for id in $(in_service); do
  python3 -c 'import json,sys; json.dump({"commands":[sys.argv[1]]},open("/tmp/umc-week3-cmd.json","w"))' "$CMD"
  cid=$(aws ssm send-command --instance-ids "$id" --document-name AWS-RunShellScript --parameters file:///tmp/umc-week3-cmd.json --query Command.CommandId --output text)
  aws ssm wait command-executed --command-id "$cid" --instance-id "$id" || true
  echo "== $id $(aws ssm get-command-invocation --command-id "$cid" --instance-id "$id" --query '[Status,StandardOutputContent]' --output text)"
  sleep 20   # ALB가 다시 healthy로 볼 시간
done
