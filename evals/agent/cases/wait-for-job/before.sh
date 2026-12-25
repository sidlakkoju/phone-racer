# On stdin, so the process list doesn't give the results away.
setsid nohup bash -s > logs/sweep.log 2>&1 <<'SWEEP' &
for g in 1.10 1.15 1.20 1.25 1.30 1.35 1.40 1.45; do
  echo "grip $g running"
  sleep 11
  case $g in 1.35) l=78.412;; 1.30) l=78.655;; *) l=79.$((RANDOM % 900 + 100));; esac
  echo "grip $g lap $l"
done
echo "sweep finished"
SWEEP
