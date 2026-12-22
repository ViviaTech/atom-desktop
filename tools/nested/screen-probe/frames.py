"""The frames screen-probe saves (probe.cpp), read and turned back into what an ordinary sRGB screen shows.

  load(file)          a frame as an array [y, x, rgb] of floats, as the screen stores it
  shown(frame, kind)  its colours in sRGB, 0..1 = black..white (kind: ATOM_PROBE_COLOR; above 1 = brighter than white)
  png(array, file)    saves one to look at
"""
import numpy as np
from PIL import Image

# RGB -> XYZ of the two sets of primaries
BT709 = np.array([[0.4123908, 0.3575843, 0.1804808], [0.2126390, 0.7151687, 0.0721923], [0.0193308, 0.1191948, 0.9505322]])
BT2020 = np.array([[0.6369580, 0.1446169, 0.1688810], [0.2627002, 0.6779981, 0.0593017], [0.0, 0.0280727, 1.0609851]])
# sRGB's white in each kind's gamma 2.2 (probe.cpp: reference over peak luminance, both from black)
WHITE = {"sdr": 1.0, "wide": 1.0, "hdr": (203 / 1000) ** (1 / 2.2), "hdr16": (203 / 1000) ** (1 / 2.2),
         "dim": ((83 - 0.01) / (200 - 0.01)) ** (1 / 2.2)}


def load(path):
    with open(path, "rb") as f:
        w, h = map(int, f.readline().split())
        return np.frombuffer(f.read(), np.float32).reshape(h, w, 4)[..., :3].astype(np.float64)


def shown(frame, kind):
    out = frame / WHITE[kind]
    if kind in ("wide", "hdr", "hdr16"):
        light = out ** 2.2 @ (np.linalg.inv(BT709) @ BT2020).T
        out = np.clip(light, 0, None) ** (1 / 2.2)
    return out


def png(frame, path):
    Image.fromarray((np.clip(frame, 0, 1) * 255 + 0.5).astype(np.uint8)).save(path)
