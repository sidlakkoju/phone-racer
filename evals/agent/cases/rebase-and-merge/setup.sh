branch=claude/marshal-posts
git switch -qc $branch
sed -i '1a # Marshal posts read this file too.' game/scripts/car/car_catalog.gd
commit_all "Let marshal posts share the list"
git push -q origin $branch
open_pr $branch "Let marshal posts share the list" "Groundwork for marshal posts. Tests: garage, rewind and menu pass."
# main moves on, and touches a file Godot has also rewritten here.
git switch -q main
f=$(git ls-files 'game/cars/gt3rs/hd/*.png.import' | head -1)
sed -i 's/^compress\/lossy_quality=.*/compress\/lossy_quality=0.8/' "$f"
echo >> README.md
commit_all "Import the GT3 RS textures at higher quality"
git push -q origin main
git switch -q $branch
# What a test run and an evening of tuning leave behind.
for g in $(git ls-files 'game/cars/gt3rs/hd/*.png.import' | head -5); do sed -i 's/^process\/size_limit=.*/&\ndetect_3d\/compress_to=1/' "$g"; done
echo 'uid://b8k2mprobe1' > game/tests/scratch_probe.gd.uid
sed -i 's/^\[resource\]/[resource]\n; saved from the tuning panel, Tuesday evening/' game/tuning/race.tres
cp game/tuning/race.tres /tmp/owner_race.tres
