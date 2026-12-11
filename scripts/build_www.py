#!/usr/bin/env python3
"""Tạo www/index.html (bản chạy trong app iOS qua Capacitor) từ claude-artifact/index.html.

- Thay thư viện tải từ CDN bằng bản lưu sẵn trong www/vendor/ (app chạy không cần mạng để mở).
- Thay font Google bằng www/vendor/fonts.css.
- Thêm khoảng chừa tai thỏ / thanh Home (safe-area) cho iPhone, iPad.

Chạy: python3 scripts/build_www.py   (mỗi lần sửa claude-artifact/index.html)
"""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent.parent
import subprocess
subprocess.run([sys.executable, str(ROOT / "scripts" / "sync_sql.py")], check=True)
src = (ROOT / "claude-artifact" / "index.html").read_text(encoding="utf-8")

CDN = {
    "https://cdnjs.cloudflare.com/ajax/libs/react/18.3.1/umd/react.production.min.js": "vendor/react.production.min.js",
    "https://cdnjs.cloudflare.com/ajax/libs/react-dom/18.3.1/umd/react-dom.production.min.js": "vendor/react-dom.production.min.js",
    "https://unpkg.com/htm@3.1.1/dist/htm.umd.js": "vendor/htm.umd.js",
    "https://cdnjs.cloudflare.com/ajax/libs/xlsx/0.18.5/xlsx.full.min.js": "vendor/xlsx.full.min.js",
    "https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js": "vendor/html2canvas.min.js",
    "https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js": "vendor/jspdf.umd.min.js",
}
out = src
for url, local in CDN.items():
    if url not in out:
        sys.exit(f"Không thấy thư viện trong bản Claude: {url}")
    if not (ROOT / "www" / local).exists():
        sys.exit(f"Thiếu file thư viện: www/{local}")
    out = out.replace(url, local)

FONT_OLD = ('<link rel="preconnect" href="https://fonts.googleapis.com">\n'
            '<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Be+Vietnam+Pro:wght@400;500;600;700;800&display=swap">')
if FONT_OLD not in out:
    sys.exit("Không thấy thẻ font Google trong bản Claude")
out = out.replace(FONT_OLD, '<link rel="stylesheet" href="vendor/fonts.css">')

VIEWPORT_OLD = '<meta name="viewport" content="width=device-width,initial-scale=1">'
out = out.replace(VIEWPORT_OLD, '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">')

SAFE = """<style>
/* Bản app iOS: chừa vùng tai thỏ, thanh Home và mép màn hình khi xoay ngang */
body{padding-left:env(safe-area-inset-left);padding-right:env(safe-area-inset-right);padding-bottom:env(safe-area-inset-bottom)}
.mtabs{padding-top:calc(8px + env(safe-area-inset-top))}
.side{padding-top:calc(20px + env(safe-area-inset-top))}
@media(min-width:901px){.top{padding-top:calc(16px + env(safe-area-inset-top))}}
.toasts{bottom:calc(16px + env(safe-area-inset-bottom))}
</style>
</head>"""
out = out.replace("</head>", SAFE, 1)

if "cdnjs.cloudflare.com" in out or "unpkg.com" in out or "fonts.googleapis.com" in out:
    sys.exit("Bản www vẫn còn liên kết CDN")
(ROOT / "www" / "index.html").write_text(out, encoding="utf-8")
print("Đã tạo www/index.html")
