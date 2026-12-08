import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
BRAND = os.path.join(os.path.dirname(HERE), "brand")
FONTS = "/System/Library/Fonts/"
F_BLACK = (FONTS + "HelveticaNeue.ttc", 9)
F_BOLD = (FONTS + "HelveticaNeue.ttc", 1)
F_MONO = (FONTS + "Menlo.ttc", 1)

BOARDS = ["MONKEY RACING", "PHOTOS SWIPE", "SIDLAKKOJU.GITHUB.IO", "MONKEY RACEWAY", "UVA COURSE EXPLORER", "ROADSTER"]
FLAGS = ["CHEQUERED", "MONKEY RACEWAY", "MONKEY RACING", "ROADSTER", "GT3 RS", "UVA COURSE EXPLORER", "COURSE EXPLORER", "MONKEY RACEWAY NAME"]
FLAG_GRID = (4, 2)
FLAG_SIZE = (1024, 512)

LAVENDER = (184, 163, 227)
PLUM = (42, 36, 64)
INK = (27, 21, 48)
UVA_NAVY = (30, 43, 83)
UVA_ORANGE = (238, 108, 77)
UVA_CREAM = (255, 244, 230)

BICHON = [
    "................",
    "....WWWWWWWW....",
    "..WWWWWCWWWWWW..",
    ".WWWWWWWWWWCWWW.",
    ".CWWWWWWWWWWWWC.",
    "CCWWWWWWWWWWWWCC",
    "CCWWWWWWWWWWWWCC",
    "CCWWKKWWWWKKWWCC",
    "CCWWKKWWWWKKWWCC",
    "CCCWWWWWWWWWWCCC",
    ".CCWWWWKKWWWWCC.",
    ".CCWWWWWWWWWWCC.",
    "..CCWWWWWWWWCC..",
    "..VVVVVVVVVVVV..",
    ".VDVVVVVVVVVVDV.",
    "..VVVVVVVVVVVV..",
]
SEQUINS = [(5, 14), (10, 14), (7, 13)]


def font(spec, size):
    return ImageFont.truetype(spec[0], size, index=spec[1])


def fit(d, text, spec, size, max_w):
    f = font(spec, size)
    while d.textlength(text, font=f) > max_w and size > 8:
        size -= 4
        f = font(spec, size)
    return f


def bichon(px, sweater=(184, 163, 227), shade=(143, 124, 194)):
    pal = {"W": (255, 255, 255), "C": (227, 221, 210), "K": (23, 23, 28), "V": sweater, "D": shade, "s": (246, 242, 255)}
    im = Image.new("RGBA", (16 * px, 16 * px), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    rows = [list(r) for r in BICHON]
    for x, y in SEQUINS:
        rows[y][x] = "s"
    for y, row in enumerate(rows):
        for x, c in enumerate(row):
            if c != ".":
                d.rectangle([x * px, y * px, (x + 1) * px - 1, (y + 1) * px - 1], fill=pal[c])
    return im


def asset(name, height=None, width=None):
    im = Image.open(os.path.join(BRAND, name)).convert("RGBA")
    if height is not None:
        im = im.resize((round(im.width * height / im.height), height), Image.LANCZOS)
    elif width is not None:
        im = im.resize((width, round(im.height * width / im.width)), Image.LANCZOS)
    return im


def rounded(im, radius):
    m = Image.new("L", im.size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, im.width - 1, im.height - 1], radius, fill=255)
    a = Image.new("RGBA", im.size, (0, 0, 0, 0))
    a.paste(im, (0, 0), m)
    return a


def chequer(w, h, cell, a=(17, 17, 17), b=(240, 240, 236)):
    im = Image.new("RGB", (w, h), b)
    d = ImageDraw.Draw(im)
    for j in range((h + cell - 1) // cell):
        for i in range((w + cell - 1) // cell):
            if (i + j) % 2 == 0:
                d.rectangle([i * cell, j * cell, (i + 1) * cell - 1, (j + 1) * cell - 1], fill=a)
    return im


def hgrad(w, h, stops):
    im = Image.new("RGB", (w, h))
    px = im.load()
    for x in range(w):
        t = x / (w - 1)
        for k in range(len(stops) - 1):
            t0, c0 = stops[k]
            t1, c1 = stops[k + 1]
            if t0 <= t <= t1:
                f = (t - t0) / max(t1 - t0, 1e-6)
                col = tuple(int(c0[i] + (c1[i] - c0[i]) * f) for i in range(3))
                break
        for y in range(h):
            px[x, y] = col
    return im


def board(i, out=(2048, 256)):
    W, H = 2868, 512
    name = BOARDS[i]
    if name == "MONKEY RACING":
        im = Image.new("RGB", (W, H), LAVENDER)
        b = bichon(26, (143, 124, 194), (108, 90, 163))
        im.paste(b, (80, (H - b.height) // 2), b)
        d = ImageDraw.Draw(im)
        f = fit(d, "MONKEY RACING", F_BLACK, 330, W - 620 - 90)
        d.text((620, H // 2 + 6), "MONKEY RACING", font=f, fill=INK, anchor="lm")
    elif name == "PHOTOS SWIPE":
        im = hgrad(W, H, [(0.0, (13, 26, 110)), (0.6, (34, 70, 216)), (1.0, (70, 198, 230))])
        icon = rounded(asset("photos_swipe.png", height=400), 92)
        im.paste(icon, (80, (H - icon.height) // 2), icon)
        d = ImageDraw.Draw(im)
        f = fit(d, "Photos Swipe", F_BOLD, 270, W - 580 - 120)
        d.text((580, H // 2 + 4), "Photos Swipe", font=f, fill=(255, 255, 255), anchor="lm")
    elif name == "SIDLAKKOJU.GITHUB.IO":
        im = Image.new("RGB", (W, H), (244, 244, 242))
        d = ImageDraw.Draw(im)
        f = fit(d, "sidlakkoju.github.io", F_MONO, 230, W - 260)
        d.text((W // 2, H // 2 + 4), "sidlakkoju.github.io", font=f, fill=(17, 17, 17), anchor="mm")
    elif name == "MONKEY RACEWAY":
        im = Image.new("RGB", (W, H), (255, 255, 255))
        im.paste(chequer(H, H, 64), (0, 0))
        d = ImageDraw.Draw(im)
        f = fit(d, "MONKEY RACEWAY", F_BLACK, 290, W - H - 140)
        d.text((H + 70, H // 2 - 34), "MONKEY RACEWAY", font=f, fill=(17, 17, 17), anchor="lm")
        d.text((H + 76, H // 2 + 150), "H O M E   O F   M O N K E Y   R A C I N G", font=font(F_BOLD, 54), fill=(17, 17, 17), anchor="lm")
    elif name == "UVA COURSE EXPLORER":
        im = Image.new("RGB", (W, H), (0, 0, 0))
        logo = asset("uva_course_explorer.png", height=440)
        im.paste(logo, (70, (H - logo.height) // 2), logo)
        d = ImageDraw.Draw(im)
        x = 70 + logo.width + 90
        f = fit(d, "uvacourseexplorer.com", F_BOLD, 220, W - x - 100)
        d.text((x, H // 2 + 4), "uvacourseexplorer.com", font=f, fill=(255, 255, 255), anchor="lm")
    else:
        im = Image.new("RGB", (W, H), (0, 0, 0))
        car = asset("roadster_side.png", width=1640)
        im.paste(car, ((W - car.width) // 2, (H - car.height) // 2 + 10), car)
    return im.resize(out, Image.LANCZOS)


def flag(k, out=FLAG_SIZE):
    W, H = 2048, 1024
    name = FLAGS[k]
    if name == "CHEQUERED":
        im = chequer(W, H, 128, (22, 22, 24), (236, 236, 232))
    elif name == "MONKEY RACEWAY":
        im = Image.new("RGB", (W, H), PLUM)
        b = bichon(42)
        im.paste(b, ((W - b.width) // 2, (H - b.height) // 2), b)
    elif name == "MONKEY RACING":
        im = Image.new("RGB", (W, H), LAVENDER)
        b = bichon(34, (143, 124, 194), (108, 90, 163))
        im.paste(b, (150, (H - b.height) // 2), b)
        d = ImageDraw.Draw(im)
        f = font(F_BLACK, 300)
        d.text((800, H // 2 - 150), "MONKEY", font=f, fill=INK, anchor="lm")
        d.text((800, H // 2 + 150), "RACING", font=f, fill=INK, anchor="lm")
    elif name == "ROADSTER":
        im = Image.new("RGB", (W, H), (0, 0, 0))
        car = asset("roadster_side.png", width=1640)
        im.paste(car, ((W - car.width) // 2, (H - car.height) // 2), car)
    elif name == "GT3 RS":
        im = Image.new("RGB", (W, H), (242, 242, 240))
        car = asset("gt3rs_side.png", width=1640)
        im.paste(car, ((W - car.width) // 2, (H - car.height) // 2), car)
    elif name == "UVA COURSE EXPLORER":
        im = Image.new("RGB", (W, H), (0, 0, 0))
        logo = asset("uva_course_explorer.png", height=860)
        im.paste(logo, ((W - logo.width) // 2, (H - logo.height) // 2), logo)
    elif name == "COURSE EXPLORER":
        im = Image.new("RGB", (W, H), UVA_NAVY)
        d = ImageDraw.Draw(im)
        d.rectangle([0, H - 140, W, H], fill=UVA_ORANGE)
        logo = asset("uva_course_explorer.png", height=640)
        im.paste(logo, (130, 110), logo)
        f = font(F_BLACK, 230)
        x = 130 + logo.width + 90
        d.text((x, 430 - 125), "COURSE", font=f, fill=UVA_CREAM, anchor="lm")
        d.text((x, 430 + 125), "EXPLORER", font=f, fill=UVA_CREAM, anchor="lm")
    else:
        im = Image.new("RGB", (W, H), PLUM)
        b = bichon(26)
        im.paste(b, (150, (H - b.height) // 2), b)
        d = ImageDraw.Draw(im)
        f = font(F_BLACK, 290)
        d.text((720, H // 2 - 150), "MONKEY", font=f, fill=(255, 255, 255), anchor="lm")
        d.text((720, H // 2 + 150), "RACEWAY", font=f, fill=(255, 255, 255), anchor="lm")
    return im.resize(out, Image.LANCZOS)


def flag_sheet():
    cols, rows = FLAG_GRID
    w, h = FLAG_SIZE
    sheet = Image.new("RGB", (cols * w, rows * h))
    for k in range(cols * rows):
        sheet.paste(flag(k), ((k % cols) * w, (k // cols) * h))
    return sheet
