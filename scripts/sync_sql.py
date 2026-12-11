#!/usr/bin/env python3
"""Chép SQL đầy đủ (schema.sql + mọi file trong supabase/migrations theo thứ tự) vào khối
<script type="text/plain" id="sql"> của claude-artifact/index.html, để nút "Sao chép SQL" trên bản web
luôn khớp với cơ sở dữ liệu thật. build_www.py gọi script này trước khi tạo www/."""
from pathlib import Path
import re, sys

ROOT = Path(__file__).resolve().parent.parent
html_path = ROOT / "claude-artifact" / "index.html"
parts = [(ROOT / "supabase" / "schema.sql").read_text(encoding="utf-8").rstrip()]
for f in sorted((ROOT / "supabase" / "migrations").glob("*.sql")):
    parts.append(f"-- ===================== migrations/{f.name} =====================\n"
                 + f.read_text(encoding="utf-8").rstrip())
sql = "\n\n".join(parts)
if "</script" in sql.lower():
    sys.exit("SQL chứa '</script' – không nhúng được")
html = html_path.read_text(encoding="utf-8")
new, n = re.subn(r'(<script type="text/plain" id="sql">\n)(.*?)(\n</script>)',
                 lambda m: m.group(1) + sql + m.group(3), html, count=1, flags=re.S)
if n != 1:
    sys.exit("Không tìm thấy khối SQL trong index.html")
if new != html:
    html_path.write_text(new, encoding="utf-8")
    print("Đã cập nhật SQL nhúng trong claude-artifact/index.html")
else:
    print("SQL nhúng đã khớp")
