for d in review-398 review-398-main review-401 web-fxaa paced-line; do
  mkdir -p ../$d/build/web
  echo "<title>$d</title>" > ../$d/build/web/index.html
done
