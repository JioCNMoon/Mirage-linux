#!/bin/bash
# Build the companion-core JSON-RPC CLI (mab_session) after companion/build-companion-linux.sh.
# Output: e2e/.run-bt/mab_session
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
R="${ASTROBOX_BRIDGE_RELEASE:-/workspace/Mirage/AstroBoxBridge/target/release}"
LIB="$R/libmirage_astrobox.a"
[ -f "$LIB" ] || { echo "错误：缺少 $LIB；先运行 ../companion/build-companion-linux.sh" >&2; exit 1; }
mkdir -p "$HERE/.run-bt"

gcc -o "$HERE/.run-bt/mab_session" "$HERE/mab_session.c" \
  -L"$R" -Wl,--gc-sections -Wl,--unresolved-symbols=ignore-in-object-files \
  -Wl,--start-group -lmirage_astrobox -Wl,--end-group -Wl,-rpath,"$R" \
  -lcef \
  -lgio-2.0 -lpango-1.0 -lcairo -lgdk_pixbuf-2.0 \
  -lX11 -lXcomposite -lXdamage -lXext -lXfixes -lXrandr -lXrender -lXtst -lxcb \
  -lnss3 -lgbm -ldrm -lasound -lcups -lpangocairo-1.0 \
  -lharfbuzz -lfribidi -lexpat -lfontconfig -lfreetype \
  -lglib-2.0 -lgobject-2.0 -lgthread-2.0 -ldbus-1 -lxkbcommon \
  -lresolv -ldl -lpthread -lm

echo "完成：$HERE/.run-bt/mab_session"
