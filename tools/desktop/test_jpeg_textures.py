"""Exercise the desktop pack rewrite without an editor. The build runs the real decoder checks."""
from hashlib import md5
from pathlib import Path
import struct
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from desktop import jpeg_textures as textures

SOURCE = "res://env/hd/textures/stone.jpg"
STEM = "res://.godot/imported/stone.jpg-" + md5(SOURCE.encode()).hexdigest()
CTEX = STEM + ".ctex"
REMAP = f'''[remap]

importer="texture"
type="CompressedTexture2D"
uid="uid://example"
path="{CTEX}"
metadata={{
"vram_texture": false
}}
\0'''
# Stub payloads. Only the release player can decide whether pixels match.
JPEG = b"\xff\xd8\xff" + bytes(20)
WEBP = b"RIFF" + bytes(4) + b"WEBPVP8L" + bytes(textures.MIN_SAVING)
LEVEL = struct.pack("<I", len(WEBP)) + WEBP
HEADER = struct.pack("<4s9IHHII", b"GST2", 1, 2, 2, 1 << 23, 0xffffffff, 0, 0, 0, 2, 2, 2, 1, 4)


class Textures(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.path = self.root / "game.pck"
        self.source = self.root / SOURCE[6:]
        self.source.parent.mkdir(parents=True)
        self.source.write_bytes(JPEG)

    def export(self, remap=REMAP, texture=HEADER + LEVEL * 2, extra=()):
        entries = [textures.file(SOURCE + ".import", remap.encode()), textures.file(CTEX, texture),
                   dict(textures.file("other", b"unchanged"), flags=2), *extra]
        pack = SimpleNamespace(version=4, major=4, minor=8, patch=0, flags=2)
        textures.Pack.write(pack, str(self.path), entries)
        return self.path.read_bytes()

    def test_replace_only_verified_images(self):
        original = self.export()
        with patch.object(textures, "verify", return_value=[]) as check:
            textures.repack(self.path, self.root, None)
            check.assert_called_once()
            self.assertEqual(self.path.read_bytes(), original)
        with patch.object(textures, "verify", return_value=[SOURCE]):
            textures.repack(self.path, self.root, None)
        pack = textures.Pack(self.path)
        self.assertLess(len(pack.data), len(original))
        self.assertNotIn(CTEX, pack.by_path)
        remap = REMAP.replace(".ctex", ".tres").replace("CompressedTexture2D", "ImageTexture")
        self.assertEqual(pack.text(SOURCE + ".import"), remap)
        self.assertIn("generate_mips = true", pack.text(STEM + ".tres"))
        self.assertIn(textures.SCRIPT, pack.by_path)
        self.assertEqual(pack.by_path[STEM + ".jpg"]["md5"], md5(JPEG).digest())
        self.assertEqual(pack.by_path["res://other"]["flags"], 2)
        for entry in pack.entries:
            self.assertEqual(entry["ofs"] % 16, 0)
            self.assertEqual(entry["md5"], md5(pack.data[entry["ofs"]:entry["ofs"] + entry["size"]]).digest())

    def assert_skipped(self, **options):
        original = self.export(**options)
        with patch.object(textures, "verify") as check:
            textures.repack(self.path, self.root, None)
            check.assert_not_called()
            self.assertEqual(self.path.read_bytes(), original)

    def test_keep_unusable_or_ambiguous_assets(self):
        for options in [
            dict(remap=REMAP.replace("path=", "path.s3tc=")),
            dict(extra=[textures.file("other.jpg.import", REMAP.encode())]),
            dict(extra=[textures.file(STEM + ".jpg", b"collision")]),
            dict(texture=HEADER + LEVEL),
            dict(texture=HEADER[:-4] + struct.pack("<I", 5) + LEVEL * 2),
            dict(texture=HEADER + LEVEL + LEVEL.replace(b"VP8L", b"VP8 ")),
            dict(texture=HEADER + LEVEL + LEVEL[:-3]),
        ]:
            self.assert_skipped(**options)
        self.source.write_bytes(JPEG + bytes(2 * len(LEVEL)))
        self.assert_skipped()
        self.source.unlink()
        self.assert_skipped()


if __name__ == "__main__":
    unittest.main()
