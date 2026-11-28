"""Draws Riket's tab icon for Xnik's Dungeon Finder (Nerdelandslaget_Riket/media/lfg128.tga): the NL
badge's blue disc with Xnik's own role icons on it (sword behind shield, healer's cross in front).

    python3 tools/lfg_icon.py build/hans/Nerdelandslaget/Media Nerdelandslaget_Riket/media/lfg128.tga
"""
import sys
from PIL import Image, ImageDraw, ImageFilter

media, out = sys.argv[1], sys.argv[2]
S = 512
role = lambda n, size: Image.open(f"{media}/role_{n}.png").convert("RGBA").resize((size, size), Image.LANCZOS)

# disc: radial blue like the NL badge, a dark edge and a thin tan ring inside it
disc = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(disc)
c, r = S // 2, S // 2 - 4
for i in range(r, 0, -1):
    t = i / r
    col = tuple(int(a + (b - a) * t) for a, b in zip((22, 92, 132), (10, 50, 80)))
    d.ellipse((c - i, c - i, c + i, c + i), fill=col + (255,))
d.ellipse((c - r, c - r, c + r, c + r), outline=(8, 32, 50, 255), width=14)
d.ellipse((c - r + 22, c - r + 22, c + r - 22, c + r - 22), outline=(167, 162, 141, 255), width=8)

art = Image.new("RGBA", (S, S), (0, 0, 0, 0))
def put(im, cx, cy, shadow=True):
    if shadow:   # a soft drop shadow so the pieces stand apart at small sizes
        sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
        sh.putalpha(im.getchannel("A").point(lambda a: a * 0.55))
        sh = sh.filter(ImageFilter.GaussianBlur(8))
        art.alpha_composite(sh, (cx - im.width // 2 + 8, cy - im.height // 2 + 10))
    art.alpha_composite(im, (cx - im.width // 2, cy - im.height // 2))

put(role("damage", 380), 264, 244)
put(role("tank", 290), 224, 250)
put(role("healer", 180), 352, 352)

mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).ellipse((c - r + 26, c - r + 26, c + r - 26, c + r - 26), fill=255)
inside = Image.new("RGBA", (S, S), (0, 0, 0, 0))
inside.paste(art, (0, 0), Image.composite(art.getchannel("A"), Image.new("L", (S, S), 0), mask))
disc.alpha_composite(inside)

icon = disc.resize((128, 128), Image.LANCZOS)
icon.save(out)                      # TGA, 32-bit with alpha

