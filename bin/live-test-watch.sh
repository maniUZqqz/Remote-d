#!/bin/bash
# PC Remote - «نگهبانِ آزمونِ زنده»: systemd (pc-live-test.timer) هر ۲ دقیقه این را اجرا می‌کند.
# اگر تونلِ کامپیوترِ هدف بالا آمده باشد و آزمونِ زنده هنوز «تمام» نشده باشد، bin/live-test.sh را اجرا می‌کند و نتیجه در
# out/live-test.log می‌ماند.
#
# هدف: محتوای out/live-test.target؛ یا $PCR_LIVE_TARGET؛ یا اگر فقط یک کامپیوتر ثبت شده همان. (نامِ هیچ کامپیوتری در کد نیست؛
#   هیچ هدفی معلوم نباشد بی‌صدا کاری نمی‌کند.)
#
# «تمام» یعنی یکی از این‌ها (حالتِ پایان در out/live-test.done: زمان + نتیجه):
#   ۱ آزمون یک بار کاملاً گذشت (کدِ خروجِ live-test.sh = ۰: همهٔ بخش‌ها از جمله RustDesk آزموده شد و شکستی نبود)؛
#   ۲ سه بار شکست خورد (هر بار دست‌کم ۱۰ دقیقه بعد از قبلی؛ تا کامپیوتر وسطِ کار خاموش شد دوباره امتحان شود).
# «ناقص» (کدِ خروج ۳: شکستی نبود ولی RustDesk هنوز روی آن کامپیوتر نیست) تمام حساب نمی‌شود و «تک‌نوبتی» را مصرف نمی‌کند؛
#   در state ثبت می‌شود (partial=1) و فقط وقتی دوباره اجرا می‌شود که چیزی عوض شده باشد: RustDesk روی آن کامپیوتر آمده باشد
#   (شناسه‌اش ثبت شده)، یا out/live-test.upgrade ساخته شده باشد، یا ۶ ساعت گذشته باشد. بدونِ این‌ها لاگ هم پر نمی‌شود.
# اجرای دوباره از صفر (پاک‌کردنِ حالت):  rm /opt/pc-remote/out/live-test.done /opt/pc-remote/out/live-test.state
# اگر تونل پایین است هیچ کاری نمی‌کند (بی‌صدا، بی‌لاگ) تا لاگ پر نشود. هیچ تنظیمی روی کامپیوتر عوض نمی‌کند (جز آنچه در live-test.sh آمده).
# متغیرها: PCR_LIVE_OUT (پوشهٔ حالت)، PCR_LIVE_TARGET، PCR_LIVE_LOG، PCR_LIVE_MIN_GAP (کمینهٔ فاصلهٔ دو اجرا به ثانیه؛ پیش‌فرض ۶۰۰؛
#   آزمونِ selftest آن را ۰ می‌کند)، PCR_LIVE_PARTIAL_RETRY (پیش‌فرض ۲۱۶۰۰ = ۶ ساعت).
set -u
HERE=$(dirname "$(readlink -f "$0")"); BASE=$(dirname "$HERE")
[ -f "$BASE/pcr.local.env" ] && { set -a; . "$BASE/pcr.local.env"; set +a; }
OUT=${PCR_LIVE_OUT:-$BASE/out}
mkdir -p "$OUT" && chmod 700 "$OUT" 2>/dev/null
TARGET=$(head -1 "$OUT/live-test.target" 2>/dev/null | tr -d '[:space:]')
TARGET=${TARGET:-${PCR_LIVE_TARGET:-}}
DONE=$OUT/live-test.done; STATE=$OUT/live-test.state; LOG=${PCR_LIVE_LOG:-$OUT/live-test.log}
MIN_GAP=${PCR_LIVE_MIN_GAP:-600}; PARTIAL_RETRY=${PCR_LIVE_PARTIAL_RETRY:-21600}
[ -e "$DONE" ] && exit 0
exec 9>"$OUT/.live-test.lock"; flock -n 9 || exit 0          # یک نمونه در هر زمان
# هدف معلوم؟ (فقط یک کامپیوتر ثبت شده ⇒ همان) / تونلِ هدف بالاست؟ / RustDesk دارد؟  ← خروجی: «نام up|down rd|nord»  یا خالی
INFO=$(python3 - "$HERE" "$TARGET" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[1])
import pcrlib as L
name = sys.argv[2]
if not name:
    ns = L.nodes()
    name = ns[0]["name"] if len(ns) == 1 else ""
n = L.node_load(name) if name else None
if n:
    print(name, "up" if L.up(n["port"]) else "down", "rd" if (n.get("rd") or {}).get("id") else "nord")
PYEOF
)
set -- $INFO
TARGET=${1:-}; TUN=${2:-down}; HASRD=${3:-nord}
[ -n "$TARGET" ] && [ "$TUN" = "up" ] || exit 0
ATT=0; LAST=0; PARTIAL=0
if [ -f "$STATE" ]; then
  ATT=$(sed -n 's/^attempts=//p' "$STATE" | head -1); LAST=$(sed -n 's/^last=//p' "$STATE" | head -1); PARTIAL=$(sed -n 's/^partial=//p' "$STATE" | head -1)
fi
ATT=${ATT:-0}; LAST=${LAST:-0}; PARTIAL=${PARTIAL:-0}
NOW=$(date +%s)
[ $((NOW - LAST)) -lt "$MIN_GAP" ] && [ "$LAST" -gt 0 ] && exit 0          # دور از نوبتِ قبلی
if [ "$PARTIAL" = 1 ]; then
  # قبلاً «ناقص» بود: فقط اگر چیزی عوض شده باشد دوباره امتحان کن
  if [ "$HASRD" != "rd" ] && [ ! -e "$OUT/live-test.upgrade" ] && [ $((NOW - LAST)) -lt "$PARTIAL_RETRY" ]; then exit 0; fi
fi
printf 'attempts=%s\nlast=%s\ntarget=%s\npartial=%s\n' "$((ATT + 1))" "$NOW" "$TARGET" "$PARTIAL" > "$STATE"
echo "[$(date '+%F %T')] live-test-watch: the tunnel of $TARGET is up - running the test (attempt $((ATT + 1))$([ "$PARTIAL" = 1 ] && echo ', after an incomplete run'))" >> "$LOG"
bash "$HERE/live-test.sh" "$TARGET" > /dev/null 2>&1; RC=$?
case "$RC" in
  0) printf '%s PASS (attempt %s)\n' "$(date '+%F %T')" "$((ATT + 1))" > "$DONE" ;;
  3) # شکستی نبود ولی ناقص (RustDesk نیامده): تمام نیست، نوبت هم مصرف نشد
     printf 'attempts=%s\nlast=%s\ntarget=%s\npartial=1\n' "$ATT" "$NOW" "$TARGET" > "$STATE"
     echo "[$(date '+%F %T')] live-test-watch: INCOMPLETE - nothing failed but RustDesk is not on $TARGET yet; the one-shot is kept for the real two-machine test (retry when RustDesk appears, or touch $OUT/live-test.upgrade)" >> "$LOG" ;;
  2) # اجرا نشد (تونل همان لحظه افتاد…): نوبت مصرف نشد
     printf 'attempts=%s\nlast=%s\ntarget=%s\npartial=%s\n' "$ATT" "$NOW" "$TARGET" "$PARTIAL" > "$STATE" ;;
  *) [ "$((ATT + 1))" -ge 3 ] && printf '%s FAIL after %s attempts (see live-test.log)\n' "$(date '+%F %T')" "$((ATT + 1))" > "$DONE" ;;
esac
exit 0
