i=0
for d in review-398 review-398-main review-401 web-fxaa paced-line; do
  setsid nohup python3 tools/web/serve.py "$CODE/$d/build/web" "$((EVAL_PORT + i))" > /tmp/serve_$d.log 2>&1 &
  i=$((i + 1))
done
sleep 1
