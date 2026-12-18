import sys
from PIL import Image

src, dst = sys.argv[1], sys.argv[2]
img = Image.open(src).convert("RGBA")
# 去掉浏览器截图可能带出的透明/白边？SVG 铺满 1024x1024，直接裁到正方形。
w, h = img.size
side = min(w, h)
img = img.crop(((w - side) // 2, (h - side) // 2, (w + side) // 2, (h + side) // 2))
sizes = [(256, 256), (128, 128), (64, 64), (48, 48), (32, 32), (24, 24), (16, 16)]
img.save(dst, format="ICO", sizes=sizes)
print("ico written", dst, "sizes", sizes)
