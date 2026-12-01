import re, design


def fmt(v):
    s = ("%.4f" % v).rstrip("0").rstrip(".")
    return s if s not in ("-0", "") else "0"


def bake():
    tab = design.table()
    lines = ["RIBS = ["]
    for n, pts in tab:
        if n == "r_low":
            continue
        lines.append('    ("%s", [%s]),' % (n, ", ".join("(%s, %s, %s)" % tuple(fmt(c) for c in p) for p in pts)))
    lines.append("]")
    src = open(design.__file__).read()
    i = src.index("RIBS = ["); j = src.index("]\n", src.index("]),\n]")) + 2 if False else src.index("\n]\n", i) + 3
    open(design.__file__, "w").write(src[:i] + "\n".join(lines) + "\n" + src[j:])
    open(design.__file__.replace("design.py", "edits.py"), "w").write("def apply(A):\n    pass\n")


if __name__ == "__main__":
    bake()
