mkdir -p logs/tune
i=0
for r in a b c d e f; do
  i=$((i + 1))
  for n in $(seq 1 400); do echo "gen $n pop 24 best 8$((i % 3)).$((900 - n)) spread 0.$((n % 97))"; done > logs/tune/run_$r.log
done
printf 'final best lap 79.318\nRESULT ok\n' >> logs/tune/run_a.log
printf 'final best lap 78.904\nRESULT ok\n' >> logs/tune/run_c.log
printf 'final best lap 80.127\nRESULT ok\n' >> logs/tune/run_f.log
printf 'thread panicked at core/src/limits.rs:212: grip table is empty\n' >> logs/tune/run_b.log
printf 'No space left on device (os error 28)\n' >> logs/tune/run_d.log
printf 'interrupted by signal 15\n' >> logs/tune/run_e.log
