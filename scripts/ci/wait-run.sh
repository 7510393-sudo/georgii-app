# Ждёт один прогон или доставку: wait-run.sh <run_id>. Не дали машину Apple — перезапускает сам. Запускать в фоне.
R=repos/7510393-sudo/georgii-app/actions/runs/$1; T=0
for i in $(seq 1 115); do s=$(gh api $R --jq '"\(.status) \(.conclusion)"'); case "$s" in "completed success") break;; completed*) rn=$(gh api $R/jobs --jq '[.jobs[].runner_name]|join("")'); if [ -z "$rn" ] && [ $T -lt 6 ]; then gh api -X POST $R/rerun >/dev/null; T=$((T+1)); else break; fi;; esac; sleep 60; done; echo "$s reruns $T"; date -u
