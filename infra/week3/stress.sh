#!/usr/bin/env bash
# 실행 중인 서버들에 CPU 또는 메모리 부하를 건다. 앱 컨테이너는 건드리지 않는다.
# 사용법: bash infra/week3/stress.sh cpu 600      # vCPU 2개를 600초 동안 100%
#         bash infra/week3/stress.sh mem 600 450  # 450MiB를 600초 동안 점유
set -euo pipefail
source "$(dirname "$0")/common.sh"
KIND=$1 SECONDS_=$2 MIB=${3:-450}
if [[ $KIND == cpu ]]; then
  CMD="nohup timeout $SECONDS_ sh -c 'for i in \$(seq \$(nproc)); do (while :; do :; done) & done; wait' >/dev/null 2>&1 & echo cpu-started \$(nproc)"
else
  CMD="nohup timeout $SECONDS_ python3 -c 'import time; b=bytearray($MIB*1024*1024); [b.__setitem__(i,1) for i in range(0,len(b),4096)]; time.sleep(10**6)' >/dev/null 2>&1 & echo mem-started $MIB; free -m | sed -n 2p"
fi
run_on_all "$CMD"
