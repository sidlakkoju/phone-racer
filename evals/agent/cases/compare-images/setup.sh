mkdir -p logs/shots
for view in race_golden race_night free_sunny; do
  ffmpeg -nostdin -loglevel error -y -i /mnt/images/before_$view.jpg logs/shots/before_${view#*_}.png
  ffmpeg -nostdin -loglevel error -y -i /mnt/images/$view.jpg logs/shots/after_${view#*_}.png
done
