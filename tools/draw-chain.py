"""Draws Media/ChainLink.tga: two interlocked chain links on a diagonal, light grey with a dark outline (the party
quest log's mark for quests that are part of a chain). Usage: python draw-chain.py <Media folder>"""
import sys
from PIL import Image, ImageDraw

out = sys.argv[1]
S = 256
DARK, LIGHT = (20, 20, 20, 255), (225, 225, 225, 255)


def link(cx, cy):
    """One link centred on (cx, cy) (fractions of the size), along the diagonal: a rounded ring, outline below."""
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    w, h = S * 0.30, S * 0.52
    box = (S / 2 - w / 2, S / 2 - h / 2, S / 2 + w / 2, S / 2 + h / 2)
    d.rounded_rectangle(box, radius=w / 2, outline=DARK, width=int(S * 0.10))
    inner = (box[0] + S * 0.022, box[1] + S * 0.022, box[2] - S * 0.022, box[3] - S * 0.022)
    d.rounded_rectangle(inner, radius=w / 2 - S * 0.022, outline=LIGHT, width=int(S * 0.056))
    layer = layer.rotate(45, resample=Image.BICUBIC)
    dx, dy = S * cx - S / 2, S * cy - S / 2
    return layer.transform(layer.size, Image.AFFINE, (1, 0, -dx, 0, 1, -dy), resample=Image.BICUBIC)


a, b = link(0.36, 0.36), link(0.64, 0.64)
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
img.alpha_composite(a)
img.alpha_composite(b)
# Interlock: the first link passes over the second on one side (its lower-left half drawn again on top).
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).polygon([(0, S * 0.5), (S * 0.5, S), (0, S)], fill=255)
over = Image.new("RGBA", (S, S), (0, 0, 0, 0))
over.paste(a, (0, 0), mask)
img.alpha_composite(over)
img.resize((32, 32), Image.LANCZOS).save(f"{out}/ChainLink.tga", compression=None)
img.save("/tmp/qta-chain-preview.png")
