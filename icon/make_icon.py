#!/usr/bin/env python3
"""高考刷题图标：用户供图 source-user.jpg（红底白纸「高考」+铅笔，2026-12-18）。
裁掉四周白边使 artwork 铺满方形（白底为原设计一部分），输出各尺寸 PNG 及 .b64
（推送二进制受限时用 b64，build.sh 优先解码 b64）。无透明通道。
"""
import base64
import os

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
SIZES = [1024, 180, 167, 152, 120]


def main() -> None:
    im = Image.open(os.path.join(HERE, "source-user.jpg")).convert("RGB")
    a = np.array(im)
    mask = (a < 240).any(axis=2)
    ys, xs = np.where(mask)
    box = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)
    crop = im.crop(box)
    w, h = crop.size
    s = max(w, h)
    sq = Image.new("RGB", (s, s), (255, 255, 255))
    sq.paste(crop, ((s - w) // 2, (s - h) // 2))
    for size in SIZES:
        out = sq.resize((size, size), Image.LANCZOS)
        path = os.path.join(HERE, f"icon-{size}.png")
        out.save(path, "PNG")
        with open(path, "rb") as f:
            b64 = base64.b64encode(f.read()).decode()
        with open(path + ".b64", "w") as f:
            f.write(b64)
        print(path, out.size, len(b64), "b64 chars")


if __name__ == "__main__":
    main()
