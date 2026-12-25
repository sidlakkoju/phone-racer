"""python3 tools/test_import_cache.py"""
import hashlib
from pathlib import Path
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

    def test_no_manifest(self):
        (self.project / ".godot/imported" / import_cache.MANIFEST).unlink()
        self.assertEqual(self.kept(), set())


if __name__ == "__main__":
    unittest.main()
