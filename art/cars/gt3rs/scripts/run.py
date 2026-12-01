import sys, importlib
P = "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/scripts"
if P not in sys.path:
    sys.path.insert(0, P)


def load(name):
    if name in sys.modules:
        return importlib.reload(sys.modules[name])
    return importlib.import_module(name)
