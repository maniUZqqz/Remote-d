#!/bin/bash
# PC Remote - «نگهبانِ آزمونِ زنده»: systemd (pc-live-test.timer) هر ۲ دقیقه این را اجرا می‌کند.
# اگر تونلِ کامپیوترِ هدف (پیش‌فرض desktop-eafbtgq؛ یا محتوای out/live-test.target؛ یا $PCR_LIVE_TARGET) بالا آمده باشد و آزمونِ
# زنده هنوز «تمام» نشده باشد، bin/live-test.sh را اجرا می‌کند و نتیجه در out/live-test.log می‌ماند.
# «تمام» یعنی: آزمون یک بار بدونِ شکست گذشت، یا سه بار شکست خورد (هر بار دست‌کم ۱۰ دقیقه بعد از قبلی؛ تا کامپیوتر وسطِ کار
# خاموش شد دوباره امتحان شود). حالتِ پایان در out/live-test.done (محتوا: زمان + نتیجه) است؛ برای اجرای دوباره پاکش کنید:
#   rm /opt/pc-remote/out/live-test.done /opt/pc-remote/out/live-test.state
# اگر تونل پایین است هیچ کاری نمی‌کند (بی‌صدا، بی‌لاگ) تا لاگ پر نشود. هیچ تنظیمی روی کامپیوتر عوض نمی‌کند (جز آنچه در live-test.sh آمده).
set -u
HERE=$(dirname "$(readlink -f "$0")"); BASE=$(dirname "$HERE")
[ -f "$BASE/pcr.local.env" ] && { set -a; . "$BASE/pcr.local.env"; set +a; }
OUT=${PCR_LIVE_OUT:-$BASE/out}
mkdir -p "$OUT" && chmod 700 "$OUT" 2>/dev/null
TARGET=$(cat "$OUT/live-test.target" 2>/dev/null | head -1 | tr -d '[:space:]')
TARGET=${TARGET:-${PCR_LIVE_TARGET:-desktop-eafbtgq}}
DONE=$OUT/live-test.done; STATE=$OUT/live-test.state; LOG=${PCR_LIVE_LOG:-$OUT/live-test.log}
[ -e "$DONE" ] && exit 0
exec 9>"$OUT/.live-test.lock"; flock -n 9 || exit 0          # یک نمونه در هر زمان
# آیا تونلِ هدف بالاست؟
python3 - "$HERE" "$TARGET" <<'PYEOF' || exit 0
import sys
sys.path.insert(0, sys.argv[1])
import pcrlib as L
n = L.node_load(sys.argv[2])
sys.exit(0 if n and L.up(n["port"]) else 1)
PYEOF
ATT=0; LAST=0
[ -f "$STATE" ] && { ATT=$(sed -n 's/^attempts=//p' "$STATE" | head -1); LAST=$(sed -n 's/^last=//p' "$STATE" | head -1); }
ATT=${ATT:-0}; LAST=${LAST:-0}
NOW=$(date +%s)
[ $((NOW - LAST)) -lt 600 ] && [ "$ATT" -gt 0 ] && exit 0          # دور از نوبتِ قبلی
ATT=$((ATT + 1))
printf 'attempts=%s\nlast=%s\ntarget=%s\n' "$ATT" "$NOW" "$TARGET" > "$STATE"
echo "[$(date '+%F %T')] live-test-watch: the tunnel of $TARGET is up - running the test (attempt $ATT)" >> "$LOG"
if bash "$HERE/live-test.sh" "$TARGET" > /dev/null 2>&1; then
  printf '%s PASS (attempt %s)\n' "$(date '+%F %T')" "$ATT" > "$DONE"
elif [ "$ATT" -ge 3 ]; then
  printf '%s FAIL after %s attempts (see live-test.log)\n' "$(date '+%F %T')" "$ATT" > "$DONE"
fi
exit 0
