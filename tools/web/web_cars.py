#!/usr/bin/env python3
"""Makes the web copy's cars name their models by path instead of loading them.

    web_cars.py <web game dir>

A car's definition (cars/<car>/<car>.tres) holds its model as a resource, so loading
the definition loads the model, and the menu's car list loads every definition. The
web build keeps the cars it doesn't start with in packs that come later
(tools/web/packs.json), so in the web copy of the project each definition's
`model = ExtResource(...)` becomes `model_file = "res://..."`, which
CarDefinition.model_scene() loads when the car is built. game/ and the native builds
keep loading the model with the definition.
"""
import glob
import os
import re
import sys


def rewrite(text):
    if 'script_class="CarDefinition"' not in text:
        return None
    use = re.search(r'^model = ExtResource\("([^"]+)"\)\n', text, re.M)
    if use is None:
        return None
    ext = re.search(r'^\[ext_resource [^\]]*\bid="%s"\]\n' % re.escape(use.group(1)), text, re.M)
    path = ext and re.search(r'\bpath="([^"]+)"', ext.group(0))
    if path is None:
        sys.exit("web_cars: no ext_resource %s" % use.group(1))
    text = text.replace(use.group(0), 'model_file = "%s"\n' % path.group(1), 1)
    text = text.replace(ext.group(0), "", 1)
    return re.sub(r"load_steps=(\d+)", lambda m: "load_steps=%d" % (int(m.group(1)) - 1), text, count=1)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    done = []
    for path in sorted(glob.glob(os.path.join(sys.argv[1], "cars", "*", "*.tres"))):
        with open(path) as f:
            new = rewrite(f.read())
        if new is not None:
            with open(path, "w") as f:
                f.write(new)
            done.append(os.path.basename(path))
    print("web cars: models by path in %s" % (", ".join(done) or "none"))


if __name__ == "__main__":
    main()
