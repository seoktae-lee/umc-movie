# Infra 3주차 — 장애를 견디는 시스템

개인 워크북: 태이의 워크북 / 3주차. CloudShell(ap-southeast-2)에서 실행한다.

| 스크립트 | 하는 일 |
| --- | --- |
| `resume.sh` | 멈춰 둔 RDS 시작, ASG 2대 복구 |
| `deploy.sh` | 이미지 빌드·ECR 푸시, 시작 템플릿 새 버전(`DB_POOL_SIZE`, `MOVIE_RECORD_LEAN_WRITE`, CloudWatch Agent), 순차 교체 |
| `app-config.sh <풀> <lean>` | 같은 이미지로 컨테이너만 다시 띄워 실험 단계 전환 |
| `credit.sh unlimited\|standard` | 실행 중 서버와 시작 템플릿의 t3 CPU 크레딧 모드 전환 |
| `scaling.sh` | CPU 60%·메모리 80% Target Tracking, 최대 3대, 워밍업 120초 |
| `stress.sh cpu\|mem` | 서버에 CPU·메모리 부하 |
| `status.sh [db]` | ASG·대상 그룹 상태, `db`면 RDS 연결 수 |
| `run-load.py` | zero-downtime-lab으로 POST /movie-records 부하, 결과는 `results/` |

## 결과 (POST /movie-records, 40초, 타임아웃 5초, t3.micro 2대)

| 단계 | 800 RPS 실패율 · p99 | 1000 RPS 실패율 · p99 |
| --- | --- | --- |
| 개선 전 (풀 10, SQL 7회) | 0.02% · 3,382ms | 25.51% · 4,829ms |
| 풀 20 | 0% · 1,966ms | 0.01% · 3,022ms |
| 풀 20 + SQL 4회 | 0% · 1,303ms | 0% · 1,118ms |

- 최종 배포: 풀 18(3대 × 18 + 관측 3 ≤ max_connections 60), SQL 4회.
- CPU 부하: 알람 후 desired 2 → 3, 150 RPS 15분 133,627건 실패 0.
- 메모리 부하(140MiB): 알람 후 desired 2 → 3, 스케일인 포함 20분 177,683건 실패 0.
- 새 t3 Standard 서버는 CPU 크레딧 0이라 측정 동안만 Unlimited를 썼다.

2026-11-29 실험 후 Standard 복귀, ASG 0대, RDS 중지. ALB·스케일링 정책·ECR 이미지는 유지.
