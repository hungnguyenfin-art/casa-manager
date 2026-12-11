#!/usr/bin/env bash
# Sinh lại số liệu chuẩn từ bản web cho unit test iOS. Chạy khi sửa logic trong claude-artifact/index.html.
set -euo pipefail
cd "$(dirname "$0")"
python3 extract_web.py
node gen.js
mv golden.json ../../ios-native/Packages/CasaCore/Tests/CasaCoreTests/Fixtures/golden.json
echo "Đã cập nhật ios-native/Packages/CasaCore/Tests/CasaCoreTests/Fixtures/golden.json — chạy lại swift test."
