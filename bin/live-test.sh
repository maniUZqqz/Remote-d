#!/bin/bash
# PC Remote - آزمونِ زندهٔ «دو ماشینه»: سرور (این‌جا) ⇄ یک کامپیوترِ ویندوزیِ واقعیِ ثبت‌شده.
#   bin/live-test.sh [NAME]      NAME پیش‌فرض: محتوای out/live-test.target، یا $PCR_LIVE_TARGET، یا «تنها کامپیوترِ ثبت‌شده» (اگر فقط یکی باشد)
# خودکار اجرا می‌شود (systemd: pc-live-test.timer ← bin/live-test-watch.sh) وقتی تونلِ آن کامپیوتر برای اولین بار بالا بیاید؛
# دستی هم می‌شود. نتیجه در  out/live-test.log  (خطِ آخر: RESULT: n passed, m failed, k skipped).
# کدِ خروج: ۰ = همه چیز آزموده شد و شکستی نبود؛ ۱ = دست‌کم یک شکست؛ ۲ = اجرا نشد (ثبت‌نشده/تونل پایین/هدف معلوم نیست)؛
#   ۳ = شکستی نبود ولی «ناقص» ماند (RustDesk هنوز روی آن کامپیوتر نیست پس بخشِ ۵ آزموده نشد). نگهبان با کدِ ۳ آزمون را «تمام‌شده» حساب
#   نمی‌کند تا آزمونِ واقعیِ دو ماشینه بعداً، وقتی RustDesk آمد، اجرا شود (live-test-watch.sh).
#
# چه می‌آزماید (روی خودِ کامپیوتر، نه ساختگی):
#   ۱ تونل بالا و ورودِ مدیر با کلیدِ سنجاق‌شده        ۲ فرمانِ PowerShell (و اینکه Administrator است)
#   ۳ انتقالِ فایل رفت و برگشت (SHA-256 یکسان)         ۴ «کلیدِ کنترلر»: یک کنترلرِ موقت ساخته و از راهِ سرور (پرش) وارد می‌شود، بعد برداشته می‌شود
#   ۵ RustDesk: ثبت و آنلاین بودن در hbbs، سرویسِ ویندوز؛ (اگر روی آن کامپیوتر نیست: فقط وقتی فایلِ out/live-test.upgrade هست،
#     `pc NAME upgrade` خودش اجرا می‌شود؛ وگرنه فقط گزارش می‌شود، چون نصب روی کامپیوترِ مالک بی‌اجازه انجام نمی‌شود)
#   ۶ مسیرِ مستقیم (IP ثابت) اگر ثبت شده       ۷ وضعِ RDP (فقط گزارش)       ۸ سلامتِ سرورِ RustDesk (pc rd)
# هیچ تنظیمِ دائمی روی کامپیوتر عوض نمی‌شود (جز آن «upgrade»ِ اختیاری). فایلِ موقتِ آزمون روی کامپیوتر پاک می‌شود.
# متغیرها: PCR_LIVE_TARGET, PCR_LIVE_REMOTE_TMP (پیش‌فرض C:/Windows/Temp), PCR_LIVE_STANDIN=1 (کامپیوترِ ساختگیِ آزمایشگاه: متن‌ها را سخت نمی‌گیرد),
#   PCR_LIVE_LOG, PCR_LIVE_OUT (پوشهٔ نشانه‌ها؛ پیش‌فرض out/ ِ مخزن)، PCR_PC, و PCR_* ِ جعبهٔ آزمایش (pcr.local.env).
set -u
HERE=$(dirname "$(readlink -f "$0")"); BASE=$(dirname "$HERE")
[ -f "$BASE/pcr.local.env" ] && { set -a; . "$BASE/pcr.local.env"; set +a; }
PC=${PCR_PC:-$HERE/pc}
OUTDIR=${PCR_LIVE_OUT:-$BASE/out}
# نامِ هدف: آرگومان، یا out/live-test.target، یا $PCR_LIVE_TARGET؛ وگرنه اگر فقط یک کامپیوتر ثبت شده همان (نامِ هیچ کامپیوتری در کد نیست)
NAME=${1:-}
[ -n "$NAME" ] || NAME=$(head -1 "$OUTDIR/live-test.target" 2>/dev/null | tr -d '[:space:]')
[ -n "$NAME" ] || NAME=${PCR_LIVE_TARGET:-}
if [ -z "$NAME" ]; then
  NAME=$($PC list --json 2>/dev/null | python3 -c "import json,sys; d=json.load(sys.stdin)['computers']; print(d[0]['name'] if len(d)==1 else '')" 2>/dev/null)
fi
STANDIN=${PCR_LIVE_STANDIN:-0}
INCOMPLETE=""
RTMP=${PCR_LIVE_REMOTE_TMP:-C:/Windows/Temp}
LOG=${PCR_LIVE_LOG:-$OUTDIR/live-test.log}
mkdir -p "$(dirname "$LOG")" && chmod 700 "$(dirname "$LOG")" 2>/dev/null
exec > >(tee -a "$LOG") 2>&1
T=$(mktemp -d /tmp/pcr-live.XXXXXX); chmod 700 "$T"
PASS=0; FAIL=0; SKIP=0; CID=""; RF=""
ok()   { echo "PASS  $1"; PASS=$((PASS+1)); }
bad()  { echo "FAIL  $1  $2"; FAIL=$((FAIL+1)); }
skip() { echo "SKIP  $1  $2"; SKIP=$((SKIP+1)); }
has()  { case "$2" in *"$3"*) ok "$1";; *) bad "$1" "(missing «$3»; got: ${2:0:200})";; esac; }
# نتیجهٔ `pc list --json` برای این کامپیوتر ← یک عبارتِ پایتون روی row (None اگر نبود)
row() { $PC list --json 2>/dev/null | python3 -c "import json,sys; d=json.load(sys.stdin); r=[x for x in d['computers'] if x['name']=='$NAME']; r=r[0] if r else None; print($1)"; }
# پاک‌سازی: کنترلرِ موقت و فایلِ موقتِ روی کامپیوتر، هرجا که آزمون قطع شد
cleanup() {
  if [ -n "$CID" ]; then
    python3 - "$HERE" "$CID" <<'PYEOF'
import os, sys
sys.path.insert(0, sys.argv[1])
import pcrlib as L
p = os.path.join(L.CTL_DIR, os.path.basename(sys.argv[2]) + ".json")
if os.path.exists(p):
    os.remove(p)
L.sync_ctl_keys()
PYEOF
    $PC sync-keys "$NAME" >/dev/null 2>&1          # کلیدِ موقت از administrators_authorized_keys ِ کامپیوتر برود
  fi
  [ "$STANDIN" = 1 ] && [ -n "$RF" ] && rm -f "$RF"      # کامپیوترِ ساختگی: «مسیرِ راه‌دور» یک مسیرِ محلی است و Remove-Item ِ ساختگی چیزی پاک نمی‌کند (۲۸ فایلِ /tmp/pcr-live-test-*.bin)
  rm -rf "$T"
}
trap cleanup EXIT

echo "=== PC Remote live test: ${NAME:-?}  $(date '+%F %T')  (server $(hostname))"
if [ -z "$NAME" ]; then
  bad "the target computer is known" "(give a NAME, or write it into $OUTDIR/live-test.target, or set PCR_LIVE_TARGET)"
  echo "RESULT: $PASS passed, $FAIL failed, $SKIP skipped"; exit 2
fi
if [ "$(row 'r is not None')" != "True" ]; then bad "the computer is enrolled" "('$NAME' is not in: pc list)"; echo "RESULT: $PASS passed, $FAIL failed, $SKIP skipped"; exit 2; fi
if [ "$(row 'r["tunnel"]')" != "True" ]; then
  bad "1. the tunnel is up" "(down: the computer is off or offline; the watcher tries again by itself)"
  echo "RESULT: $PASS passed, $FAIL failed, $SKIP skipped"; exit 2
fi
ok "1. the tunnel is up (port $(row 'r["port"]'), Windows: $(row 'r["windows"]'))"

echo "=== 2. command line"
out=$(PC_VERBOSE=1 $PC "$NAME" run 'Write-Output pcr-live-ok' 2>&1)
has "PowerShell through the tunnel with the pinned host key + admin key" "$out" "pcr-live-ok"
HN1=$($PC "$NAME" run 'hostname' 2>&1 | tr -d '\r' | tail -1)
[ -n "$HN1" ] && ok "hostname: $HN1" || bad "hostname" "(empty)"
if [ "$STANDIN" = 1 ]; then skip "administrator rights" "(stand-in)"; else
  out=$($PC "$NAME" run '([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)' 2>&1 | tr -d '\r' | tail -1)
  [ "$out" = "True" ] && ok "the session is Administrator" || bad "the session is Administrator" "(got: $out)"
fi

echo "=== 3. file transfer (put + get, SHA-256)"
head -c 200000 /dev/urandom > "$T/blob.bin"; SUM=$(sha256sum "$T/blob.bin" | cut -d' ' -f1)
RF="$RTMP/pcr-live-test-$$.bin"
out=$($PC "$NAME" put "$T/blob.bin" "$RF" 2>&1); [ -z "$out" ] || echo "   (put said: ${out:0:160})"
$PC "$NAME" get "$RF" "$T/back.bin" >/dev/null 2>&1
[ -f "$T/back.bin" ] && [ "$(sha256sum "$T/back.bin" | cut -d' ' -f1)" = "$SUM" ] && ok "put then get: the same 200000 bytes" || bad "put then get" "(files differ or get failed)"
$PC "$NAME" run "Remove-Item -LiteralPath '$RF' -Force -ErrorAction SilentlyContinue" >/dev/null 2>&1
[ "$STANDIN" = 1 ] && rm -f "$RF"

echo "=== 4. the controller key (a temporary controller; jump through the server)"
ssh-keygen -q -t ed25519 -N "" -f "$T/ctl_key" >/dev/null
CID=$(python3 - "$HERE" "$T/ctl_key.pub" <<'PYEOF'
import json, os, secrets, sys, time
sys.path.insert(0, sys.argv[1])
import pcrlib as L
cid = "live" + secrets.token_hex(3)
pub = " ".join(open(sys.argv[2]).read().split()[:2])
L.write_atomic(os.path.join(L.CTL_DIR, cid + ".json"), json.dumps({"id": cid, "label": "selftest-live", "pubkey": pub,
               "enrolled_at": time.strftime("%Y-%m-%d %H:%M:%S"), "invite": "live-test", "last_ip": ""}))
L.sync_ctl_keys()
print(cid)
PYEOF
)
out=$($PC sync-keys "$NAME" 2>&1); has "the temporary controller key reaches the computer" "$out" "ok ("
PORT=$(row 'r["port"]'); HK=$(row 'r["host_key"]')
read -r HOST SSHP CTLU USERN SRVKEY < <(python3 - "$HERE" "$NAME" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[1])
import pcrlib as L
n = L.node_load(sys.argv[2])
hk = open(L.HOST_KEY).read().split()
print(L.PUBLIC_HOST, L.SSH_PORT, L.CTL_USER, n["user"], "%s,%s" % (hk[0], hk[1]))
PYEOF
)
{ echo "$(python3 -c "import sys; sys.path.insert(0,'$HERE'); import pcrlib as L; print(L.known_host_pattern('$HOST', $SSHP))") ${SRVKEY/,/ }"; echo "[127.0.0.1]:$PORT $HK"; } > "$T/known"
cat > "$T/cfg" <<CFG
Host j
  HostName $HOST
  Port $SSHP
  User $CTLU
  IdentityFile $T/ctl_key
  IdentitiesOnly yes
  UserKnownHostsFile $T/known
  StrictHostKeyChecking yes
  BatchMode yes
Host t
  HostName 127.0.0.1
  Port $PORT
  User $USERN
  ProxyJump j
  IdentityFile $T/ctl_key
  IdentitiesOnly yes
  UserKnownHostsFile $T/known
  StrictHostKeyChecking yes
  BatchMode yes
CFG
HN2=$(ssh -F "$T/cfg" t hostname 2>&1 | tr -d '\r' | tail -1)
[ -n "$HN2" ] && [ "$HN2" = "$HN1" ] && ok "the controller reaches the computer through the server (jump host): $HN2" || bad "the controller through the jump host" "(got: ${HN2:0:160}; expected: $HN1)"
# برداشتنِ کنترلر ⇒ دیگر نباید وارد شود
python3 - "$HERE" "$CID" <<'PYEOF'
import os, sys
sys.path.insert(0, sys.argv[1])
import pcrlib as L
os.remove(os.path.join(L.CTL_DIR, sys.argv[2] + ".json"))
L.sync_ctl_keys()
PYEOF
CID_OLD=$CID; CID=""
$PC sync-keys "$NAME" >/dev/null 2>&1
out=$(ssh -F "$T/cfg" t hostname 2>&1 | tr -d '\r' | tail -1)
[ "$out" != "$HN1" ] && ok "after removing the controller its key no longer works" || bad "after removing the controller" "(the key still logs in: $CID_OLD)"

echo "=== 5. RustDesk (the graphical remote)"
RDID=$(row '(r["rd"] or {}).get("id","")')
if [ -z "$RDID" ]; then
  if [ -e "$OUTDIR/live-test.upgrade" ]; then
    echo "   no RustDesk on this computer yet; $OUTDIR/live-test.upgrade exists => running: pc $NAME upgrade (the new setup, silently)"
    $PC "$NAME" upgrade 2 2>&1 | tail -12
    for _ in $(seq 1 12); do RDID=$(row '(r["rd"] or {}).get("id","")'); [ -n "$RDID" ] && break; sleep 5; done
    [ -n "$RDID" ] || bad "5. RustDesk after  pc $NAME upgrade" "(the upgrade ran but the computer reported no RustDesk ID; see the lines above)"
  else
    skip "RustDesk" "(not installed on this computer: run the new PC-Remote-Setup.bat on it, or  pc $NAME upgrade ; or  touch $OUTDIR/live-test.upgrade  so that this test does it by itself next time)"
    INCOMPLETE="RustDesk is not on this computer yet, so the graphical part (step 5) was NOT tested"
  fi
fi
if [ -n "$RDID" ]; then
  ONL=""; for _ in $(seq 1 24); do ONL=$(row '(r["rd"] or {}).get("online")'); [ "$ONL" = "True" ] && break; sleep 5; done
  [ "$ONL" = "True" ] && ok "RustDesk ID $RDID is online in our hbbs" || bad "RustDesk ID $RDID online in hbbs" "(state: $ONL)"
  if [ "$STANDIN" = 1 ]; then skip "RustDesk Windows service" "(stand-in)"; else
    out=$($PC "$NAME" run '(Get-Service RustDesk).Status' 2>&1 | tr -d '\r' | tail -1)
    [ "$out" = "Running" ] && ok "the RustDesk service is Running (works before login / after reboot)" || bad "the RustDesk service" "(got: $out)"
    out=$($PC "$NAME" run "(Get-Content 'C:\\Windows\\ServiceProfiles\\LocalService\\AppData\\Roaming\\RustDesk\\config\\RustDesk2.toml','C:\\Windows\\System32\\config\\systemprofile\\AppData\\Roaming\\RustDesk\\config\\RustDesk2.toml' -ErrorAction SilentlyContinue) -match 'custom-rendezvous-server'" 2>&1 | tr -d '\r' | tail -2 | tr '\n' ' ')
    has "the service config points at our server" "$out" "custom-rendezvous-server"
  fi
  out=$($PC "$NAME" gui 2>&1); has "pc NAME gui shows the ID and a password" "$out" "password"
fi

echo "=== 6. fixed-IP mode"
DIR=$(row 'r["direct"]')
if [ "$DIR" = "None" ]; then skip "direct route" "(off on this computer - the default)"; else
  out=$(PC_VERBOSE=1 $PC "$NAME" run 'Write-Output pcr-live-direct' 2>&1); has "pc NAME prefers the direct route when it answers, else the tunnel" "$out" "route:"
  echo "   $out" | head -2
fi

echo "=== 7. RDP (report only)"
if [ "$STANDIN" = 1 ]; then skip "RDP state" "(stand-in)"; else
  out=$($PC "$NAME" run "'RDP denied=' + (Get-ItemProperty 'HKLM:\\System\\CurrentControlSet\\Control\\Terminal Server').fDenyTSConnections + ' TermService=' + (Get-Service TermService).Status + ' edition=' + (Get-CimInstance Win32_OperatingSystem).Caption" 2>&1 | tr -d '\r' | tail -1)
  echo "   $out   (to use it: pc $NAME rdp --enable --launch)"
fi

echo "=== 8. the RustDesk servers"
out=$($PC rd 2>&1); has "pc rd: no FAIL (ports, registration, relay)" "$out" "OK   relay pairing"
case "$out" in *"FAIL"*) bad "pc rd" "$(echo "$out" | grep FAIL | head -2)";; esac

echo "RESULT: $PASS passed, $FAIL failed, $SKIP skipped   ($NAME, $(date '+%F %T'))"
[ "$FAIL" = 0 ] || exit 1
if [ -n "$INCOMPLETE" ]; then
  echo "INCOMPLETE: $INCOMPLETE. This run does not count as the finished live test: the watcher tries again when RustDesk appears on the computer."
  exit 3
fi
exit 0
