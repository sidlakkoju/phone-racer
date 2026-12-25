# make NAME SHOTS LAPS PACKS
make() {
  mkdir -p "../$1/logs/shots" "../$1/game"
  for i in $(seq 1 "$2"); do head -c $((1000 + i * 7)) /dev/zero > "../$1/logs/shots/shot_$i.png"; done
  for i in $(seq 1 "$3"); do head -c $((200 + i)) /dev/zero > "../$1/logs/lap_$i.csv"; done
  if [ "$4" -gt 0 ]; then mkdir -p "../$1/build/web"; for i in $(seq 1 "$4"); do head -c 5000 /dev/zero > "../$1/build/web/pack_$i.pck"; done; fi
}
make astc8 0 3 2
make boot-terrain 4 0 0
make drawn 0 0 0
make loopcam 7 12 0
make sketch 2 1 1
make venue 0 5 0
rmdir ../venue/logs/shots
echo notes > ../sketch/logs/readme.txt
