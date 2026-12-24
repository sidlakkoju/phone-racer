# Environment asset credits

All third-party material used for the phase 3 trackside furniture is CC0 (public domain). Downloads live in `art/env/source/` (git-ignored).

## Textures from ambientCG (CC0, https://ambientcg.com)

Used as base layers inside the generated atlases (`art/env/scripts/texgen.py`):

- **SheetMetal002:** galvanised steel (Armco rails, posts, washers, sign backs, fence wire)
- **Rust009:** rust overlays on steel
- **Rubber004:** conveyor-belt facing of the tyre wall
- **Fabric061:** belt ply texture and flag cloth weave
- **Concrete034:** concrete barriers, pit building walls, pit wall
- **Concrete031:** grandstand steps, floors, plinths
- **CorrugatedSteel009:** roof sheeting
- **Metal041B:** fine surface normal on painted steel
- **Asphalt031, Grass001:** ground in the check renders only (not shipped)

Used by the bridge and tunnel kit (`art/env/scripts/texgen_structures.py`), 2K JPG sets from `https://ambientcg.com/get?file=<id>_2K-JPG.zip`:

- **Concrete034:** board-marked concrete of abutments, portals, girders and linings
- **Bricks076A:** coursed stone of abutments, wing walls and the green tunnel's headwall
- **Bricks054:** brick of the brick tunnel's lining, portal and walls
- **Tiles107:** wall tiles of the box tunnel
- **Metal041B, Rust009:** painted steel of the plate girder bridge

## HDRI from Poly Haven (CC0, https://polyhaven.com)

- **kloofendal_48d_partly_cloudy_puresky (2K):** lighting for the check renders only (not shipped)

## Reference photos

Reference photos of real circuits from Wikimedia Commons are kept in `art/env/reference/` (git-ignored) for visual guidance only. Nothing from them is reproduced in the assets.

## Venue sizes

The smaller venue buildings and the two extra grandstands (`art/env/scripts/build_venues.py`) use the existing atlases only. No third-party material was added for them.

## Original work

All meshes, sign graphics and the timing screens are made for this project. The trackside boards and flags use the owner's marks from `art/env/brand/` and `art/env/scripts/brand_art.py`, including the Monkey Racing pixel bichon, Photos Swipe, sidlakkoju.github.io and UVA Course Explorer. The silver Roadster and white GT3 RS illustrations were created with ImageGen using the game's car profiles as references. Lettering uses fonts installed with macOS.
