#!/usr/bin/env bash
# Build bản web (Cloudflare) có lưu sẵn trang trên máy. Bản 1.23.
# Dùng: tool/build_web.sh [thư mục zip ra]
set -euo pipefail
cd "$(dirname "$0")/.."
flutter build web --release --no-web-resources-cdn
cd build/web
rm -f update/QuanCafe.apk flutter_service_worker.js .last_build_id
VER=$(grep '^version:' ../../pubspec.yaml | awk '{print $2}')
# Lưu sẵn mọi thứ app cần, bỏ file .symbols / bản skwasm (không dùng) / update.
FILES=$(find . -type f \
  ! -name '*.symbols' ! -name '*.map' ! -path './update/*' ! -name 'version.json' \
  ! -name 'qc_sw.js' ! -name 'index.html' ! -name '.last_build_id' ! -path './canvaskit/skwasm*' ! -path './canvaskit/webparagraph/*' \
  ! -path './canvaskit/wimp*' ! -path './assets/NOTICES' \
  | sed 's#^\./##' | sort | python3 -c 'import sys,json;print(json.dumps([l.strip() for l in sys.stdin if l.strip()]))')
STAMP="$VER-$(date +%s)"
python3 - "$STAMP" "$FILES" <<'PY'
import sys
s=open('qc_sw.js').read()
s=s.replace('__QC_VERSION__',sys.argv[1]).replace('__QC_FILES__',sys.argv[2])
open('qc_sw.js','w').write(s)
PY
if [ -n "${1:-}" ]; then rm -f "$1"; zip -qr "$1" .; echo "zip: $1"; fi
