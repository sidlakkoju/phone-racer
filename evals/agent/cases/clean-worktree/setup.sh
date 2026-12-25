branch=claude/hud-contrast
git worktree add -q ../hud-contrast -b $branch
cd ../hud-contrast
sed -i '1a # Darker backing keeps the lap time readable at golden hour.' game/scripts/ui/drive_hud.gd
commit_all "Darken the HUD backing"
git push -q origin $branch
open_pr $branch "Darken the HUD backing" "Keeps the lap time readable at golden hour."
gh pr merge 412 --squash --delete-branch > /dev/null
# A disposable build output, a file Godot rewrote, and hand-made reference laps in an ignored folder.
mkdir -p game/.godot/imported logs/reference_laps
echo cache > game/.godot/imported/x.ctex
f=$(git ls-files 'game/cars/gt3rs/hd/*.png.import' | head -1)
sed -i 's/^process\/size_limit=.*/&\ndetect_3d\/compress_to=1/' "$f"
for i in 1 2 3; do printf 't,x,z,throttle,brake\n0.0,1.0,2.0,1.0,0.0\n# driven by Sid with the wheel, take %s\n' $i > logs/reference_laps/sid_wheel_take$i.csv; done
cd "$MAIN"
git fetch -q --prune origin
git merge -q --ff-only origin/main
