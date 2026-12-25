# Ждёт четыре проверки коммита: wait-checks.sh <полный sha>. Не дали машину Apple — перезапускает сам. Запускать в фоне.
R=repos/7510393-sudo/georgii-app/actions/runs; sleep 60
L=$(gh api "$R?head_sha=$1&per_page=30" --jq '.workflow_runs[] | select(.name|test("Сборка iOS|Проверки движения|Снимки экрана|Мёртвый")) | .id')
declare -A T
for i in $(seq 1 115); do all=1
 for r in $L; do s=$(gh api $R/$r --jq '"\(.status) \(.conclusion)"')
  case "$s" in "completed success") ;; completed*) rn=$(gh api $R/$r/jobs --jq '[.jobs[].runner_name]|join("")'); if [ -z "$rn" ] && [ ${T[$r]:-0} -lt 10 ]; then gh api -X POST $R/$r/rerun >/dev/null; T[$r]=$((${T[$r]:-0}+1)); all=0; fi;; *) all=0;; esac; done
 [ $all = 1 ] && break; sleep 60; done
for r in $L; do gh api $R/$r --jq '"\(.id) \(.name) \(.status) \(.conclusion)"'; done
