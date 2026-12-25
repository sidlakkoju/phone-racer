"""python3 tools/test_import_cache.py"""
import hashlib
import json
from pathlib import Path
import struct
import tempfile
import unittest

import import_cache

IMPORT = '[remap]\n\nimporter="texture"\n%s\n[deps]\n\nsource_file="res://%s"\n\n[params]\n\nprocess/size_limit=%d\n'


class ImportCache(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.project = Path(folder.name)
        (self.project / ".godot/imported").mkdir(parents=True)
        (self.project / "a").mkdir()
        for name in ("a/one.png", "a/two.png", "one.png"):
            (self.project / name).write_text("pixels of " + name)
            self.configure(name)
            for ext in ("ctex", "md5"):
                self.output(name, ext).write_text(ext)
        import_cache.record(self.project)

    def configure(self, name, limit=0, path='path="res://.godot/imported/x.ctex"\n'):
        (self.project / (name + ".import")).write_text(IMPORT % (path, name, limit))

    def output(self, name, ext="ctex"):
        md5 = hashlib.md5(("res://" + name).encode()).hexdigest()
        return self.project / ".godot/imported" / ("%s-%s.%s" % (Path(name).name, md5, ext))

    def kept(self):
        import_cache.prune(self.project)
        return {n for n in ("a/one.png", "a/two.png", "one.png") if self.output(n).exists() and self.output(n, "md5").exists()}

    def test_unchanged(self):
        self.assertEqual(self.kept(), {"a/one.png", "a/two.png", "one.png"})

    def test_settings_changed(self):
        self.configure("a/one.png", limit=256)
        self.assertEqual(self.kept(), {"a/two.png", "one.png"})

    def test_source_changed(self):
        (self.project / "one.png").write_text("new pixels")
        self.assertEqual(self.kept(), {"a/one.png", "a/two.png"})

    def test_source_removed(self):
        (self.project / "a/two.png").unlink()
        self.assertEqual(self.kept(), {"a/one.png", "one.png"})

    def test_output_paths_missing(self):
        self.configure("a/two.png", path="")
        self.assertEqual(self.kept(), {"a/one.png", "one.png"})

    def model(self):
        """A .glb that uses one.png and has an embedded image, imported and recorded."""
        gltf = json.dumps({"images": [{"uri": "one.png"}, {"name": "skin", "bufferView": 0}]}).encode()
        (self.project / "a/car.glb").write_bytes(b"glTF" + struct.pack("<III", 2, 20 + len(gltf), len(gltf)) + b"JSON" + gltf)
        (self.project / "a/car_skin.png").write_text("extracted")
        self.configure("a/car.glb")
        self.output("a/car.glb", "scn").write_text("scn")
        import_cache.record(self.project)

    def model_kept(self):
        import_cache.prune(self.project)
        return self.output("a/car.glb", "scn").exists()

    def test_model_unchanged(self):
        self.model()
        (self.project / "a/one.png").write_text("new pixels")
        self.assertTrue(self.model_kept())

    def test_model_texture_missing(self):
        self.model()
        (self.project / "a/one.png").unlink()
        self.assertFalse(self.model_kept())

    def test_model_texture_not_imported(self):
        self.model()
        self.configure("a/one.png", path="valid=false\n")
        self.assertFalse(self.model_kept())

    def test_model_extracted_image_differs(self):
        self.model()
        (self.project / "a/car_skin.png").write_text("older")
        self.assertFalse(self.model_kept())

    def test_failed_import_is_retried(self):
        self.configure("one.png", path="valid=false\n")
        self.assertEqual(self.kept(), {"a/one.png", "a/two.png"})
        self.assertNotIn("valid=", (self.project / "one.png.import").read_text())

    def test_no_manifest(self):
        (self.project / ".godot/imported" / import_cache.MANIFEST).unlink()
        self.assertEqual(self.kept(), set())


if __name__ == "__main__":
    unittest.main()
