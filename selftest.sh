#!/bin/bash
# PC Remote - آزمونِ سرتاسریِ سمتِ سرور (نسخهٔ ۲.۲.۲). روی سرورِ واقعی: bash selftest.sh   — روی جعبهٔ آزمایش: bash tests/sandbox.sh test
# یک «کامپیوترِ ساختگی» (یک sshd ِ موقت روی 127.0.0.1:2299 با tests/fakeps.sh) و یک «کنترلرِ ساختگی» می‌سازد و می‌آزماید:
#   وضعیتِ سرورِ RustDesk ← دعوت ← ثبت ← تونل ← pc list/run ← RustDesk (ثبتِ شناسه، آنلاین بودن) ← حالتِ IP ثابت (مستقیم و بازگشت
#   به تونل) ← کنترلر (ثبت، list، پرش از سرور، محدودیت‌ها) ← «کانالِ کامپیوتر» (گزارشِ سلامت، لاگ، پروب، ping؛ بعد از ابطالِ دعوت هم)
#   ← بخشِ ۷c (v2.2): ثبتِ دوباره، فایل‌های عامل، تونلِ گیرکرده، به‌روزرسانیِ خودکارِ عامل، «از کی آفلاین»، نوشتنِ اتمی
#   ← بخشِ ۷e (v2.2.2): `pc rd` برای همتای ساختگیِ doctor مکث و ثبتِ دوباره دارد (tests/rd-settle.py؛ hbbs/hbbr ِ ساختگی + hbbs ِ واقعیِ آزمایشی)
#   ← بخشِ ۷d (v2.2.1): کلیدها از «چک‌اوتِ دوم» (هیچ خطِ زنده‌ای نمی‌رود)، تکرارِ بنرِ `check`، ارتقای دعوتِ قالب‌قدیمی؛ و در پایان پاک‌سازیِ پوشه‌های pcr-wau-* و شناسهٔ ساختگیِ RustDesk
#   ← تشخیصِ فارسی (pc doctor)، pc-watch، فهرستِ خطاها ← ردِّ درخواست‌های نابجا (کلیدهای دعوت/تونل، کلیدِ میزبانِ جعلی) ← پاک‌سازی.
# با متغیرهای PCR_* همان کد روی جعبهٔ آزمایش می‌دود (کاربران/پورت‌ها/پوشه‌های دیگر). کدِ خروج ۰ = همه درست.
# نکتهٔ مهم دربارهٔ «ثبتِ شناسهٔ RustDesk»: hbbs هر شناسه را فقط حدودِ ۳۰ ثانیه «آنلاین» می‌داند (کلاینتِ واقعی هر چند ثانیه دوباره ثبت می‌کند).
# پس شناسهٔ ساختگی با یک حلقهٔ «نبض» (rd_keepalive) تا پایانِ آزمون زنده نگه داشته می‌شود؛ وگرنه بخشِ ۷ب (نگهبانِ آزمونِ زنده)
# که چند دقیقه بعد از ثبتِ بخشِ ۵ می‌رسد، شناسه را «آفلاین» می‌دید و بسته به سرعتِ سرور گاهی می‌شکست.
set -u
PC=${PCR_PC:-pc}
HOST=${PCR_PUBLIC_HOST:-87.107.160.17}; SSHP=${PCR_SSH_PORT:-22}
U_ENR=${PCR_USER_ENROLL:-pcenroll}; U_TUN=${PCR_USER_TUNNEL:-pcremote}; U_CTL=${PCR_USER_CTL:-pcctl}
ADMIN=${PCR_ADMIN:-/root/.ssh/pc_admin}
RDH=${PCR_RD_HOST:-$HOST}; RDP=${PCR_RD_PORT:-21116}
PCBIN=$(readlink -f "$(command -v "$PC")")
HERE=$(dirname "$(dirname "$PCBIN")")
RDPROTO=$(dirname "$PCBIN")/rdproto.py
T=${PCR_TEST_DIR:-/tmp/pct}; rm -rf "$T"; mkdir -p "$T"; chmod 700 "$T"
PASS=0; FAIL=0; TUN=""; KA=""; SILENT=""; STK=""
export PCR_WATCH_ONLY=pcr-selftest   # v2.2: every pc-watch run of this test looks at the stand-in only (never at a real computer of the live server)
export PCR_WATCH_NO_UPDATE=1       # v2.2: no test run of pc-watch may push an agent to a computer (the dedicated tests in 7c switch it on for the stand-in only)
LEFT0=$(ls /tmp/pcr-live-test-*.bin 2>/dev/null | wc -l)       # بقایای قدیمیِ آزمونِ زنده؛ این اجرا نباید چیزی به آن‌ها اضافه کند
WAU0=$(ls -d /tmp/pcr-wau-* 2>/dev/null | wc -l)               # v2.2.1: پوشه‌های /tmp/pcr-wau-* ِ بازمانده؛ این اجرا نباید چیزی به آن‌ها اضافه کند (پوشه‌های خودش زیرِ $T/wau می‌روند)
export PCR_WAU_DIR="$T/wau"; mkdir -p "$PCR_WAU_DIR"
ok()  { echo "PASS  $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $1  $2"; FAIL=$((FAIL+1)); }
has() { case "$2" in *"$3"*) ok "$1";; *) bad "$1" "(missing «$3»; got: ${2:0:240})";; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1" "(unexpected «$3»)";; *) ok "$1";; esac; }
pj() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }          # JSON ← یک عبارتِ پایتون
# پاک‌سازیِ پایانیِ آزمون (روی هر خروج): تونلِ ساختگی، sshd ِ ساختگی و حلقهٔ نبضِ RustDesk را می‌بندد.
# مهم: باید پیش از پاک‌کردنِ پوشهٔ $T اجرا شود (pid ِ sshd در $T/sshd.pid است)؛ وگرنه sshd ِ ساختگی روی ۲۲۹۹ می‌ماند و اجرای بعدی می‌شکند
cleanup() {
  foreign_drop
  [ -n "$SILENT" ] && kill "$SILENT" 2>/dev/null
  [ -n "$STK" ] && kill "$STK" 2>/dev/null
  if [ -n "$KA" ]; then pkill -P "$KA" 2>/dev/null; kill "$KA" 2>/dev/null; KA=""; sleep 1; fi         # حلقهٔ نبض را اول بکش: وگرنه شناسه را دوباره ثبت می‌کند
  [ -n "$TUN" ] && kill "$TUN" 2>/dev/null
  [ -f "$T/sshd.pid" ] && kill "$(cat "$T/sshd.pid")" 2>/dev/null
  wait 2>/dev/null
  rid_forget
  [ -n "${PCR_WAU_DIR:-}" ] && case "$PCR_WAU_DIR" in */wau) rm -rf "$PCR_WAU_DIR" ;; esac               # پوشه‌های موقتِ آزمونِ want_agent_update (v2.2.1: هر اجرا پاک می‌کند)
}
trap cleanup EXIT
# v2.2.1: شناسهٔ ساختگیِ RustDesk ِ این اجرا ($RID) را از پایگاهِ hbbs برمی‌دارد (پیش‌تر برای همیشه می‌ماند): فقط همان یک شناسه، فقط اگر شکلِ ساختگی (pcrt + ۸ هگز) داشته باشد
rid_forget() {
  [ -n "${RID:-}" ] || return 0
  python3 - "$PCBIN" "$RID" <<'PYEOF' 2>/dev/null
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
L.rd_forget_test_ids([sys.argv[2]])
PYEOF
}
# خطِ آزمایشیِ «کلیدِ بیگانه» در کلیدهای کاربرِ تونل (بخشِ ۴) را برمی‌دارد — فقط همان خط (برچسبِ selftest-foreign:keep)؛ در هر خروجی از cleanup صدا زده می‌شود
foreign_drop() {
  python3 - "$PCBIN" <<'PYEOF' 2>/dev/null
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
lines = L.read_lines(L.TUNNEL_KEYS)
keep = [ln for ln in lines if not ln.rstrip().endswith("selftest-foreign:keep")]
if len(keep) != len(lines):
    L.write_lines(L.TUNNEL_KEYS, keep, owner=L.TUNNEL_USER)
PYEOF
}
# حلقهٔ نبض: شناسهٔ ساختگیِ $RID را هر ۸ ثانیه در hbbs دوباره ثبت می‌کند (مثلِ کلاینتِ واقعی) تا «آنلاین» بماند
rd_keepalive() { while :; do python3 "$RDPROTO" register "$RDH:$RDP" "$RID" >/dev/null 2>&1; sleep 8; done; }
tunnel_up() {                                                                       # تونلِ ساختگی: -R روی پورتِ کامپیوتر
  ssh -i "$T/tunnel_key" -p "$SSHP" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$T/known_hosts" \
      -o ExitOnForwardFailure=yes -N -R "127.0.0.1:$PORT:127.0.0.1:2299" "$U_TUN@$HOST" &
  TUN=$!; sleep 4
}

echo "=== 1. the server side"
if [ -z "${PCR_SANDBOX:-}" ]; then
  id "$U_CTL" >/dev/null 2>&1 && ok "user $U_CTL exists" || bad "user $U_CTL exists" "(run install.sh)"
  sudo -l -U "$U_CTL" 2>/dev/null | grep -q "pc-ctl" && ok "sudo rule for $U_CTL" || bad "sudo rule for $U_CTL" ""
fi
out=$($PC rd 2>&1)
# hbbs needs a few seconds after a (re)start before it counts a freshly registered ID as online (install.sh restarts it): look again for up to ~40 s before calling it a failure
for _ in 1 2 3 4 5 6 7 8; do case "$out" in *FAIL*) sleep 5; out=$($PC rd 2>&1) ;; *) break ;; esac; done
has "RustDesk: ports, UDP registration, online query, relay (pc rd)" "$out" "OK   relay pairing"
hasnt "pc rd: nothing failed" "$out" "FAIL"
echo "$out" | grep -Eq "hbbs +active" && echo "$out" | grep -Eq "hbbr +active" && ok "pc rd: hbbs and hbbr services active" || bad "pc rd: hbbs and hbbr services active" ""

echo "=== 2. invitation files"
SETUP=$($PC invite 1 | head -1); IID=$(basename "$SETUP" .bat | sed 's/PC-Remote-Setup-//')
CTLF=$($PC invite-ctl 1 | head -1); CID=$(basename "$CTLF" .bat | sed 's/PC-Remote-Controller-//')
check_file() {
  python3 - "$1" <<'PYEOF' && ok "file $(basename "$1"): CRLF, every install-time placeholder filled" || bad "file $(basename "$1")" ""
import sys
s = open(sys.argv[1], "rb").read().decode("utf-8")
assert "\r\n" in s, "CRLF"
for ph in ("@@HOST@@", "@@SSH_PORT@@", "@@KNOWN_HOSTS@@", "@@ENROLL_KEY_B64@@", "@@ZIP_SHA256@@", "@@RD_HOST@@", "@@RD_PORT@@",
           "@@RD_RELAY@@", "@@RD_KEY@@", "@@RD_EXE@@", "@@RD_SHA256@@", "@@RD_VERSION@@", "@@EXPIRES@@", "@@ENROLL_USER@@", "@@CTL_USER@@",
           "@@AGENT_VERSION@@", "@@OPENSSH_ZIP_URL@@", "@@COMMON_PS@@", "@@ERRORS_JSON@@"):
    assert ph not in s, "install-time placeholder left: " + ph
assert "function Report-Error" in s and "PCR-E005" in s, "the shared code and the error catalogue are inside the file"
lines = s.split("\r\n")
assert sum(1 for l in lines if l.endswith("@'")) == sum(1 for l in lines if l == "'@"), "every PowerShell here-string is closed"
assert "\n#<PS1>" in s.replace("\r\n", "\n")
PYEOF
}
check_file "$SETUP"; check_file "$CTLF"
extract() {                                                                         # فایلِ .bat ← کلیدِ دعوت + known_hosts
  python3 - "$1" "$2" "$3" <<'PYEOF'
import re, sys, base64
s = open(sys.argv[1], "rb").read().decode("utf-8")
open(sys.argv[2], "wb").write(base64.b64decode(re.search(r"\$EnrollKeyB64 = '([^']+)'", s).group(1)))
open(sys.argv[3], "w").write(re.search(r"\$KnownHosts = '([^']+)'", s).group(1) + "\n")
PYEOF
  chmod 600 "$2"
}
extract "$SETUP" "$T/enroll_key" "$T/known_hosts"; extract "$CTLF" "$T/ctlinv_key" "$T/ctlinv_known"
O=(-i "$T/enroll_key" -p "$SSHP" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$T/known_hosts" -o ConnectTimeout=15)
OC=(-i "$T/ctlinv_key" -p "$SSHP" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$T/ctlinv_known" -o ConnectTimeout=15)

echo "=== 3. the stand-in computer (a temporary sshd on 127.0.0.1:2299; fakeps plays PowerShell)"
ssh-keygen -q -t ed25519 -N "" -f "$T/hostkey"; ssh-keygen -q -t ed25519 -N "" -f "$T/tunnel_key"
cp "$ADMIN.pub" "$T/authkeys"; chmod 600 "$T/authkeys"; chmod 755 "$HERE/tests/fakeps.sh"
cat > "$T/sshd_config" <<CFG
Port 2299
ListenAddress 127.0.0.1
HostKey $T/hostkey
PidFile $T/sshd.pid
AuthorizedKeysFile $T/authkeys
PasswordAuthentication no
PermitRootLogin prohibit-password
StrictModes no
UsePAM no
Subsystem sftp /usr/lib/openssh/sftp-server
ForceCommand $HERE/tests/fakeps.sh $T/authkeys
CFG
# اگر پورتِ ۲۲۹۹ از اجرای قبلیِ آزمون (یا جعبهٔ آزمایش) هنوز اشغال است، sshd ِ ساختگیِ این اجرا بالا نمی‌آید و همهٔ بررسی‌های تونل بی‌دلیل می‌شکنند؛ همین‌جا و روشن بگو
if ss -ltnH 2>/dev/null | grep -qE '127\.0\.0\.1:2299( |$)'; then
  echo "FAIL  the stand-in port 127.0.0.1:2299 is already in use (a leftover stand-in sshd of an earlier test run): $(ss -ltnpH | grep ':2299 ' | head -1)"
  echo "      stop that process (kill the pid shown above; it is a test leftover) and run the selftest again."
  echo "RESULT: 0 passed, 1 failed"; exit 1
fi
/usr/sbin/sshd -f "$T/sshd_config"; sleep 1
HKLINE="$(cut -d' ' -f1,2 "$T/hostkey.pub")"

echo "=== 4. enrol + tunnel"
# v2.2 (found on the first live integration): a tunnel key line that belongs to NO registered computer (the owner's own fallback tunnel, label «gpu-fallback:…»)
# holds a port. Enrolment must neither hand that port to the new computer nor drop that line. A throw-away foreign line holds the port the allocator would pick next.
ssh-keygen -q -t ed25519 -N "" -f "$T/foreign_key" -C selftest-foreign
FPORT=$(cd "$(dirname "$PCBIN")" && python3 -c "import pcrlib as L; print(L.alloc_tunnel_port(L.read_lines(L.TUNNEL_KEYS), {n.get('port') for n in L.nodes()}))")
python3 - "$PCBIN" "$FPORT" "$(cut -d' ' -f1,2 "$T/foreign_key.pub")" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
lines = L.read_lines(L.TUNNEL_KEYS)
lines.append('restrict,port-forwarding,permitlisten="127.0.0.1:%s" %s selftest-foreign:keep' % (sys.argv[2], sys.argv[3]))
L.write_lines(L.TUNNEL_KEYS, lines, owner=L.TUNNEL_USER)
PYEOF
reply=$(python3 -c 'import json,sys; print(json.dumps({"computer": "PCR-SELFTEST", "user": "root", "windows": "test", "tunnel_pubkey": open(sys.argv[1]+"/tunnel_key.pub").read().strip(), "host_key": open(sys.argv[1]+"/hostkey.pub").read().strip()}))' "$T" \
  | ssh "${O[@]}" "$U_ENR@$HOST" enroll)
has "enroll ok" "$reply" '"ok": true'
PORT=$(echo "$reply" | pj 'd["port"]')
[ -n "$FPORT" ] && [ "$PORT" != "$FPORT" ] && ok "enroll: the port held by a foreign tunnel key line ($FPORT) is never handed to a new computer (got $PORT)" || bad "enroll took the port of a foreign key line" "(foreign $FPORT, got $PORT)"
grep -q 'selftest-foreign:keep$' "/var/lib/$U_TUN/.ssh/authorized_keys" && ok "enroll: a tunnel key line that belongs to no registered computer (the owner's own fallback tunnel) is not dropped" || bad "enroll dropped a foreign tunnel key line" ""
foreign_drop
has "the reply carries the RustDesk server key" "$reply" '"rd_key": "'
has "the reply carries the pinned client name" "$reply" "$(sed -n 's/^RD_CLIENT_EXE=//p' "$HERE/bin/pins.env")"
has "the reply carries the controller key list" "$reply" '"ctl_pubkeys": ['
tunnel_up
out=$(echo '{"name": "pcr-selftest"}' | ssh "${O[@]}" "$U_ENR@$HOST" check); has "check: the admin logs in through the tunnel (host key pinned)" "$out" '"ok": true'
out=$($PC | grep pcr-selftest); has "pc list: the computer, tunnel UP" "$out" "tunnel UP"
out=$($PC pcr-selftest run 'anything'); has "pc NAME run" "$out" "fake-ps: anything"
out=$(PC_VERBOSE=1 $PC pcr-selftest run 'x' 2>&1); has "the route is the tunnel" "$out" "route: tunnel"
out=$($PC pcr-selftest rdp 2>&1); has "pc NAME rdp: the ssh -L command for RDP through the tunnel" "$out" "3389"

echo "=== 4c. the computer's own channel (its tunnel key, after the install): ping, health report, diagnostics, reachability probe"
N=(-i "$T/tunnel_key" -p "$SSHP" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$T/known_hosts" -o ConnectTimeout=15)
out=$(echo '{}' | ssh "${N[@]}" "$U_ENR@$HOST" ping); has "node channel: ping returns the server time and our address" "$out" '"server_time"'
out=$(echo '{"name":"pcr-selftest"}' | ssh "${N[@]}" "$U_ENR@$HOST" check); has "node channel: check works without an invitation" "$out" '"ok": true'
out=$(printf '{"computer":"x","user":"root","tunnel_pubkey":"x","host_key":"x"}' | ssh "${N[@]}" "$U_ENR@$HOST" enroll); has "node channel: it can NOT enrol (unknown request)" "$out" '"ok": false'
out=$(ssh "${N[@]}" "$U_ENR@$HOST" 'id; cat /etc/shadow' </dev/null); has "node channel: any other command is refused" "$out" '"ok": false'
BODY='{"version":"2.0.0","ok":false,"windows":"test","checks":{"tunnel":{"ok":false,"code":"PCR-E024","detail":"stale session"},"sshd":{"ok":true,"code":"","detail":"fine"}},"last_error":{"code":"PCR-E024","message":"remote port forwarding failed","step":"agent: tunnel","at":"2026-12-03T08:00:00"},"repairs":["tunnel task started"],"local_ips":["192.168.1.5"],"clock_skew_s":900,"disk_free_mb":1234,"behind_nat":true,"rd_id":"","uptime_h":3}'
out=$(echo "$BODY" | ssh "${N[@]}" "$U_ENR@$HOST" health); has "health report accepted" "$out" '"ok": true'
has "health reply: the server saw the tunnel up" "$out" '"tunnel_up": true'
has "health reply: carries the controller key list and the RustDesk server settings" "$out" '"ctl_pubkeys"'
out=$($PC list); has "pc list: shows the reported problem and its code" "$out" "PROBLEM PCR-E024"
out=$($PC doctor pcr-selftest); has "pc doctor: Persian diagnosis of the reported error (PCR-E024)" "$out" "پورتِ تونل هنوز در دستِ نشستِ قدیمی است"
has "pc doctor: says what to do" "$out" "چه کنید"
has "pc doctor: the clock problem (PCR-E205)" "$out" "PCR-E205"
out=$($PC doctor pcr-selftest --json); has "pc doctor --json: findings with codes" "$out" '"code": "PCR-E205"'
rm -f "$T/authkeys.fixes"
out=$($PC doctor pcr-selftest --fix); has "pc doctor --fix: the safe remote fix «resync-time» (clock, PCR-E205) ran on the computer and reported success" "$out" "تعمیر resync-time: انجام شد"
has "pc doctor --fix: the safe remote fix «agent-health» (tunnel, PCR-E024) ran on the computer and reported success" "$out" "تعمیر agent-health: انجام شد"
has "pc doctor --fix: the computer (stand-in) really received both scripts" "$(sort "$T/authkeys.fixes" 2>/dev/null | tr '\n' ' ')" "agent-health resync-time"
python3 - "$PCBIN" <<'PYEOF' && ok "pcrlib.run_remote_fix: an unknown fix id and a fix on a computer with no route are refused, not run" || bad "pcrlib.run_remote_fix refusals" ""
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
n = L.node_load("pcr-selftest")
assert L.run_remote_fix(n, "rm-rf") == (False, "unknown fix")
assert set(L.REMOTE_FIXES) == {"agent-health", "restart-rustdesk", "resync-time"}
n2 = dict(n); n2["port"] = 1                                    # no tunnel on port 1 and no direct address: nothing to run on
n2.pop("direct", None)
ok, text = L.run_remote_fix(n2, "resync-time")
assert ok is False, text
PYEOF
python3 - "$PCBIN" <<'PYEOF' && ok "pcrlib: address validation for the firewall list and the jump permission (IPv4/IPv6/host names only, nothing else)" || bad "pcrlib address validation" ""
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
assert L.valid_ip("1.2.3.4") and L.valid_ip("2001:db8::1") and L.valid_ip("::1")
for bad in ("999.1.1.1", "1.2.3.4;id", "", "1", "1.2.3", "a b", "1.2.3.4,5.6.7.8", "$(id)"):
    assert not L.valid_ip(bad), bad
assert L.permitopen_for("1.2.3.4", 2222) == 'permitopen="1.2.3.4:2222"'
assert L.permitopen_for("2001:db8::1", 2222) == 'permitopen="[2001:db8::1]:2222"'
assert L.permitopen_for("pc.example.org", 22) == 'permitopen="pc.example.org:22"'
assert L.permitopen_for("a;b", 22) == "" and L.permitopen_for("1.2.3.4", 0) == "" and L.permitopen_for("1.2.3.4", 70000) == ""
PYEOF
out=$(printf '{"kind":"agent","computer":"PCR-SELFTEST","log":"line-one\\nline-two-tail","diagnostics":{"os":"Windows test"},"last_error":{"code":"PCR-E024","message":"m"}}' | ssh "${N[@]}" "$U_ENR@$HOST" diag); has "diag stored through the computer's channel" "$out" '"stored"'
out=$($PC doctor pcr-selftest --log); has "pc doctor --log: the log the computer sent" "$out" "line-two-tail"
out=$(printf '{"kind":"setup","computer":"UNENROLLED-PC","log":"enroll failed here","last_error":{"code":"PCR-E021","message":"expired"}}' | ssh "${O[@]}" "$U_ENR@$HOST" diag); has "diag through the invitation (a computer that never enrolled)" "$out" '"stored"'
out=$($PC doctor); has "pc doctor (no name): lists the failed install of a computer that never enrolled" "$out" "UNENROLLED-PC"
# «ما» برای سرور همان نشانیِ $HOST است (روی جعبهٔ آزمایش 127.0.0.1، روی سرورِ واقعی نشانیِ عمومی)؛ پس شنونده روی همان نشانی گوش می‌دهد (فقط ≤۲۰ ثانیه، فقط یک رشتهٔ ساختگی)
python3 - 2301 abcdefgh12345678 "$HOST" <<'PYEOF' &
import socket, sys
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind((sys.argv[3], int(sys.argv[1]))); s.listen(2); s.settimeout(20)
for _ in range(2):
    try:
        c, _a = s.accept(); c.sendall(("SSH-2.0-PCR-PROBE-" + sys.argv[2] + "\r\n").encode()); c.close()
    except OSError:
        break
PYEOF
PROBE_PID=$!; sleep 1
out=$(echo '{"port":2301,"nonce":"abcdefgh12345678"}' | ssh "${N[@]}" "$U_ENR@$HOST" probe); has "probe: the server reaches our address and reads our nonce (reachable from outside)" "$out" '"reachable": true'
out=$(echo '{"port":2301,"nonce":"zzzzzzzz00000000"}' | ssh "${N[@]}" "$U_ENR@$HOST" probe); has "probe: a wrong nonce is not counted as us" "$out" '"reachable": false'
out=$(echo '{"port":2302,"nonce":"abcdefgh12345678"}' | ssh "${N[@]}" "$U_ENR@$HOST" probe); has "probe: a closed port = not reachable (behind NAT / firewall)" "$out" '"reachable": false'
kill "$PROBE_PID" 2>/dev/null; wait "$PROBE_PID" 2>/dev/null
out=$(echo '{"port":0,"nonce":"abc"}' | ssh "${N[@]}" "$U_ENR@$HOST" probe); has "probe: a bad request is refused" "$out" '"ok": false'
# IP ِ عوض‌شونده: مسیرِ مستقیمِ ثبت‌شده توسطِ خودِ کامپیوتر با IP ِ تازه همراه می‌شود
python3 - "$PCBIN" <<'PYEOF'
import os, sys, time
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
def put(n):
    now = time.strftime("%Y-%m-%d %H:%M:%S")
    n["last_ip"] = "10.9.8.7"; n["ip_history"] = [{"ip": "10.9.8.7", "first": now, "last": now}]
    n["direct"] = {"host": "10.9.8.7", "port": 2299, "set_by": "computer"}
L.pin_host("10.9.8.7", 2299, L.node_load("pcr-selftest")["host_key"]); L.node_patch("pcr-selftest", put)
PYEOF
echo '{"version":"2.0.0","ok":true,"checks":{}}' | ssh "${N[@]}" "$U_ENR@$HOST" health > /dev/null
out=$($PC list --json); has "changing IP: the computer's own direct route follows its new address" "$out" "\"host\": \"$HOST\""         # آدرسی که سرور از ما می‌بیند = $HOST
has "changing IP: the history keeps both addresses" "$out" '"ip_changes": 2'
$PC del-direct pcr-selftest > /dev/null
out=$(python3 "$(dirname "$PCBIN")/pc-watch"); has "pc-watch: records that the computer is up (and since when)" "$out" "pcr-selftest up since"
out=$($PC list); has "pc list: «since» line" "$out" "since "

echo "=== 4b. a live test BEFORE RustDesk exists on the computer: it must pass but count as INCOMPLETE, and must not use up the one-shot"
mkdir -p "$T/liveout"       # the watcher's state/marker folder for this test (never the live out/)
export PCR_LIVE_STANDIN=1 PCR_LIVE_REMOTE_TMP=/tmp PCR_PC=$PCBIN PCR_LIVE_LOG=$T/live.log PCR_LIVE_OUT=$T/liveout PCR_LIVE_TARGET=pcr-selftest
out=$(bash "$HERE/bin/live-test.sh" pcr-selftest 2>&1); lrc=$?
[ "$lrc" = 3 ] && ok "live-test.sh: nothing failed but RustDesk is missing => exit code 3 (incomplete), not 0" || bad "live-test.sh incomplete exit code" "($lrc; expected 3)"
has "live-test.sh: says it is incomplete and how to finish it" "$out" "INCOMPLETE"
bash "$HERE/bin/live-test-watch.sh"
[ ! -e "$T/liveout/live-test.done" ] && ok "live-test-watch.sh: an incomplete test does NOT write live-test.done (the real test is still to come)" || bad "live-test-watch.sh wrote live-test.done after an incomplete test" "$(cat "$T/liveout/live-test.done")"
has "live-test-watch.sh: the state remembers it was partial" "$(cat "$T/liveout/live-test.state" 2>/dev/null)" "partial=1"
before=$(wc -l < "$T/live.log")
PCR_LIVE_MIN_GAP=0 bash "$HERE/bin/live-test-watch.sh"
[ "$(wc -l < "$T/live.log")" = "$before" ] && ok "live-test-watch.sh: nothing changed on the computer => it does not run again every 2 minutes" || bad "live-test-watch.sh re-ran an incomplete test without a reason" ""

echo "=== 5. RustDesk (a synthetic ID registered with hbbs the way a real client does)"
RID=$(python3 "$RDPROTO" register "$RDH:$RDP" | awk '{print $2}')
rd_keepalive & KA=$!
PW=$(python3 -c 'import secrets,string; print("".join(secrets.choice(string.ascii_letters+string.digits) for _ in range(14)))')
out=$(printf '{"name":"pcr-selftest","host_key":"%s","rd_id":"%s","rd_password":"%s","rd_version":"1.5.3"}' "$HKLINE" "$RID" "$PW" | ssh "${O[@]}" "$U_ENR@$HOST" gui)
has "gui request accepted and hbbs sees the ID online" "$out" '"online": true'
out=$($PC list --gui); has "pc list --gui: ID, online, password" "$out" "ID $RID online  password $PW"
out=$($PC list); hasnt "pc list without --gui hides the password" "$out" "$PW"
out=$($PC pcr-selftest gui); has "pc NAME gui prints the password" "$out" "$PW"
out=$(printf '{"name":"pcr-selftest","host_key":"ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKE","rd_id":"%s","rd_password":"%s"}' "$RID" "xxxxxxxx12" | ssh "${O[@]}" "$U_ENR@$HOST" gui)
has "gui with a wrong host key is refused" "$out" '"ok": false'
out=$(printf '{"name":"pcr-selftest","host_key":"%s","rd_id":"1; rm -rf /","rd_password":"%s"}' "$HKLINE" "$PW" | ssh "${O[@]}" "$U_ENR@$HOST" gui)
has "gui with a bad ID is refused" "$out" '"ok": false'
out=$(python3 "$RDPROTO" online "$RDH:$RDP" "$RID" "nobody$RID"); has "rdproto online: registered ID online" "$out" "$RID online"
has "rdproto online: unknown ID offline" "$out" "nobody$RID offline"

echo "=== 6. fixed-IP mode (direct) and the fallback to the tunnel"
out=$(printf '{"name":"pcr-selftest","host_key":"%s","ssh_port":2299,"rd_port":21118}' "$HKLINE" | ssh "${O[@]}" "$U_ENR@$HOST" direct)
has "direct request accepted (address = the one the server saw)" "$out" '"ok": true'
out=$($PC add-direct pcr-selftest 127.0.0.1 2299 21118); has "pc add-direct: the key login works" "$out" "the key login works"
out=$(PC_VERBOSE=1 $PC pcr-selftest run 'x' 2>&1); has "pc NAME goes direct when it answers" "$out" "route: direct 127.0.0.1:2299"
$PC add-direct pcr-selftest 127.0.0.1 2297 >/dev/null
out=$(PC_VERBOSE=1 $PC pcr-selftest run 'x' 2>&1); has "falls back to the tunnel when the direct address is dead" "$out" "route: tunnel"
$PC add-direct pcr-selftest 127.0.0.1 2299 >/dev/null
kill "$TUN"; wait "$TUN" 2>/dev/null; TUN=""; sleep 3
out=$($PC list); has "tunnel down, direct UP" "$out" "tunnel down"
out=$($PC doctor pcr-selftest); hasnt "pc doctor: tunnel down but reachable directly => no «offline» finding" "$out" "PCR-E201"
out=$(PC_VERBOSE=1 $PC pcr-selftest run 'y' 2>&1); has "tunnel down: reachable directly" "$out" "route: direct"
$PC del-direct pcr-selftest >/dev/null
out=$($PC pcr-selftest run z 2>&1); has "no tunnel and no direct: a clear message" "$out" "not reachable"
out=$(python3 "$(dirname "$PCBIN")/pc-watch"); has "pc-watch: records that the computer went offline" "$out" "pcr-selftest DOWN"
out=$($PC list); has "pc list: OFFLINE since ..." "$out" "OFFLINE"
out=$($PC doctor pcr-selftest); has "pc doctor: no route but the computer reported a minute ago => the tunnel is the problem (PCR-E202)" "$out" "PCR-E202"
has "pc doctor: Persian title + what to do" "$out" "کامپیوتر گزارش می‌دهد ولی تونلش پایین است"
out=$($PC doctor pcr-selftest --json); has "pc doctor --json while offline: the finding with its code" "$out" '"code": "PCR-E202"'
tunnel_up
out=$($PC pcr-selftest run back); has "tunnel back" "$out" "fake-ps: back"

echo "=== 7. the owner's controller"
ssh-keygen -q -t ed25519 -N "" -f "$T/ctl_key"
out=$(printf '{"label":"selftest-controller","pubkey":"%s"}' "$(cat "$T/ctl_key.pub")" | ssh "${OC[@]}" "$U_ENR@$HOST" enroll-ctl)
has "the controller enrols with its own invitation" "$out" '"ok": true'
CTLID=$(echo "$out" | pj 'd["id"]')
out=$(printf '{"label":"x","pubkey":"%s"}' "$(cat "$T/ctl_key.pub")" | ssh "${O[@]}" "$U_ENR@$HOST" enroll-ctl); has "a computer invitation cannot enrol a controller" "$out" '"ok": false'
out=$(printf '{"computer":"evil","user":"root","tunnel_pubkey":"x","host_key":"x"}' | ssh "${OC[@]}" "$U_ENR@$HOST" enroll); has "a controller invitation cannot enrol a computer" "$out" '"ok": false'
out=$($PC ctl); has "pc ctl lists the controller" "$out" "$CTLID"
out=$(echo '{"version":"2.0.0","ok":true,"checks":{}}' | ssh "${N[@]}" "$U_ENR@$HOST" health); has "a controller enrolled later reaches the computer by itself: the next health reply carries its key (no manual sync-keys)" "$out" "pc-remote-ctl:$CTLID"
out=$($PC sync-keys pcr-selftest); has "sync-keys: the controller key reaches the (stand-in) computer" "$out" "controller key(s))"
has "the stand-in authorizes the controller key" "$(cat "$T/authkeys")" "pc-remote-ctl:$CTLID"
C=(-i "$T/ctl_key" -p "$SSHP" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$T/ctlinv_known" -o ConnectTimeout=15)
out=$(ssh "${C[@]}" "$U_CTL@$HOST" list); has "ctl list: the computer" "$out" '"name": "pcr-selftest"'
o2=$($PC ctl); has "ctl list records the controller's address (the fixed-IP computers' firewalls use it for the owner's PC)" "$o2" "from $HOST"
o2=$(echo '{"version":"2.1.0","ok":true,"checks":{}}' | ssh "${N[@]}" "$U_ENR@$HOST" health); has "health reply: direct_allow carries the controller's address (the agent adds it to its fixed-IP firewall rule)" "$o2" "\"direct_allow\": [\"$HOST\"]"
has "ctl list: the RustDesk password (for the owner)" "$out" "$PW"
has "ctl list: the client pin" "$out" '"rd_client_exe"'
out=$(ssh "${C[@]}" "$U_CTL@$HOST" ping); has "ctl ping" "$out" '"ok": true'
out=$(ssh "${C[@]}" "$U_CTL@$HOST" "doctor pcr-selftest"); has "ctl doctor: the Persian diagnosis as JSON (for the controller's Diagnose button)" "$out" '"findings"'
echo '{"version":"2.1.0","ok":true,"checks":{},"clock_skew_s":900}' | ssh "${N[@]}" "$U_ENR@$HOST" health >/dev/null          # a clock problem to be fixed from the controller
rm -f "$T/authkeys.fixes"
out=$(ssh "${C[@]}" "$U_CTL@$HOST" "doctor pcr-selftest --fix"); has "ctl doctor --fix: the controller's «تعمیر از راهِ دور» runs the safe fixes and gets the JSON result" "$out" '"id": "resync-time", "ok": true'
has "ctl doctor --fix: the stand-in received the fix script through the server" "$(cat "$T/authkeys.fixes" 2>/dev/null | tr '\n' ' ')" "resync-time"
has "ctl list: health and since-when for the controller" "$(ssh "${C[@]}" "$U_CTL@$HOST" list)" '"health"'
out=$(ssh "${C[@]}" "$U_CTL@$HOST" 'doctor x; id' 2>&1); has "ctl doctor: injection is refused" "$out" "usage"
out=$(ssh "${C[@]}" "$U_CTL@$HOST" 'doctor nobody-here' 2>&1); has "ctl doctor: unknown computer" "$out" "unknown computer"
out=$(ssh "${C[@]}" "$U_CTL@$HOST" 'id; cat /etc/shadow' 2>&1); has "ctl: other commands are refused" "$out" "command not allowed"
out=$(ssh "${C[@]}" "$U_CTL@$HOST" 'list; id' 2>&1); has "ctl: command injection is refused" "$out" "command not allowed"
# «پرش»: گزینه‌های خطِ فرمان فقط برای مقصد اند نه برای هاپِ اول؛ پس مثلِ خودِ کنترلر یک ssh_config می‌نویسیم و با -F می‌رویم
cp "$T/ctlinv_known" "$T/ctl_known"; echo "[127.0.0.1]:$PORT $HKLINE" >> "$T/ctl_known"
cat > "$T/ctl_ssh_config" <<CFG
Host pcr-jump
  HostName $HOST
  Port $SSHP
  User $U_CTL
  IdentityFile $T/ctl_key
  IdentitiesOnly yes
  UserKnownHostsFile $T/ctl_known
  StrictHostKeyChecking yes
  BatchMode yes
Host pcr-target
  HostName 127.0.0.1
  Port $PORT
  User root
  ProxyJump pcr-jump
  IdentityFile $T/ctl_key
  IdentitiesOnly yes
  UserKnownHostsFile $T/ctl_known
  StrictHostKeyChecking yes
  BatchMode yes
Host pcr-wrong
  HostName 127.0.0.1
  Port 22
  User root
  ProxyJump pcr-jump
  IdentityFile $T/ctl_key
  UserKnownHostsFile $T/ctl_known
  BatchMode yes
Host pcr-self
  HostName 127.0.0.1
  Port $SSHP
  User root
  ProxyJump pcr-jump
  IdentityFile $T/ctl_key
  UserKnownHostsFile $T/ctl_known
  BatchMode yes
CFG
out=$(ssh -F "$T/ctl_ssh_config" pcr-target hostname 2>&1); has "the controller reaches the computer through the server as jump host" "$out" "fake-ps: hostname"
echo "pcr-selftest-file-$$" > "$T/up.txt"
out=$(scp -F "$T/ctl_ssh_config" -q "$T/up.txt" "pcr-target:/tmp/pcr-selftest-up.txt" 2>&1 && scp -F "$T/ctl_ssh_config" -q "pcr-target:/tmp/pcr-selftest-up.txt" "$T/down.txt" 2>&1; cmp -s "$T/up.txt" "$T/down.txt" && echo SAME)
has "file transfer through the jump host: scp up and down, same bytes" "$out" "SAME"; rm -f /tmp/pcr-selftest-up.txt
out=$(ssh -F "$T/ctl_ssh_config" pcr-wrong hostname 2>&1); hasnt "a jump to any other port (22) is refused" "$out" "fake-ps"
out=$(ssh -F "$T/ctl_ssh_config" pcr-self hostname 2>&1); hasnt "a jump to the server's own sshd port is refused" "$out" "fake-ps"
# fixed-IP computer whose firewall lets only the SERVER in: the owner's PC reaches its direct address through the server (alias pcr-NAME-via = ProxyJump to the direct address)
$PC add-direct pcr-selftest 127.0.0.1 2299 21118 >/dev/null
echo "[127.0.0.1]:2299 $HKLINE" >> "$T/ctl_known"
cat >> "$T/ctl_ssh_config" <<CFG
Host pcr-via
  HostName 127.0.0.1
  Port 2299
  User root
  ProxyJump pcr-jump
  IdentityFile $T/ctl_key
  IdentitiesOnly yes
  UserKnownHostsFile $T/ctl_known
  StrictHostKeyChecking yes
  BatchMode yes
CFG
has "the controller's key line allows the fixed-IP computer's direct address (host:port) for the jump" "$(cat /var/lib/$U_CTL/.ssh/authorized_keys)" 'permitopen="127.0.0.1:2299"'
has "the controller's key line passes the client address to pc-ctl" "$(cat /var/lib/$U_CTL/.ssh/authorized_keys)" 'SSH_CLIENT'
out=$(ssh -F "$T/ctl_ssh_config" pcr-via hostname 2>&1); has "tunnel not needed: the controller reaches the direct address through the server as jump host (alias pcr-NAME-via)" "$out" "fake-ps: hostname"
$PC del-direct pcr-selftest >/dev/null
out=$(ssh -F "$T/ctl_ssh_config" pcr-via hostname 2>&1); hasnt "after del-direct the jump to that address is refused again (permitopen follows the record)" "$out" "fake-ps"
out=$(ssh "${C[@]}" -o ExitOnForwardFailure=yes -N -R 127.0.0.1:24999:127.0.0.1:22 "$U_CTL@$HOST" 2>&1 | tail -1); has "the controller cannot open a reverse forward" "$out" "orward"

echo "=== 7b. the live test (bin/live-test.sh) and its watcher, against the stand-in (now with RustDesk registered)"
export PCR_LIVE_MIN_GAP=0
for _ in $(seq 1 20); do out=$(python3 "$RDPROTO" online "$RDH:$RDP" "$RID"); case "$out" in *"$RID online"*) break;; esac; sleep 3; done
has "the keep-alive holds the synthetic RustDesk ID online (a real client re-registers every few seconds)" "$out" "$RID online"
out=$(bash "$HERE/bin/live-test.sh" pcr-selftest 2>&1); lrc=$?
has "live-test.sh: every step passes on the stand-in" "$out" "0 failed"
[ "$lrc" = 0 ] && ok "live-test.sh exit code 0 (complete: RustDesk was tested too)" || bad "live-test.sh exit code" "($lrc)"
has "live-test.sh: the controller jump and the file transfer ran" "$out" "put then get: the same 200000 bytes"
has "live-test.sh: the RustDesk step ran (not skipped)" "$out" "is online in our hbbs"
hasnt "live-test.sh: no temporary controller is left behind" "$($PC ctl)" "selftest-live"
bash "$HERE/bin/live-test-watch.sh"
has "live-test-watch.sh: RustDesk appeared since the partial run => it ran the test again and recorded PASS" "$(cat "$T/liveout/live-test.done" 2>/dev/null)" "PASS"
before=$(wc -l < "$T/live.log"); bash "$HERE/bin/live-test-watch.sh"
[ "$(wc -l < "$T/live.log")" = "$before" ] && ok "live-test-watch.sh: once done it does nothing more" || bad "live-test-watch.sh runs only once" ""
unset PCR_LIVE_STANDIN PCR_LIVE_REMOTE_TMP PCR_PC PCR_LIVE_LOG PCR_LIVE_OUT PCR_LIVE_TARGET PCR_LIVE_MIN_GAP

echo "=== 7c. v2.2: re-enrolment over an existing registration, the agent update path, the stuck tunnel, offline wording, atomic writes"
has "enroll reply: a first registration says replaced=false" "$reply" '"replaced": false'
PYDIR=$(dirname "$PCBIN")
# ---- the agent files over the computer's own channel (pull path: the agent asks, checks SHA-256, runs selfcheck, swaps)
out=$(echo '{}' | ssh "${N[@]}" "$U_ENR@$HOST" agent-info); has "node channel: agent-info (version, SHA-256, size)" "$out" '"sha256"'
AV=$(echo "$out" | pj 'd["version"]'); ASHA=$(echo "$out" | pj 'd["sha256"]')
ssh "${N[@]}" "$U_ENR@$HOST" agent-ps1 </dev/null > "$T/agent.ps1"
[ "$(sha256sum "$T/agent.ps1" | cut -d' ' -f1 | tr a-f A-F)" = "$ASHA" ] && ok "node channel: agent-ps1 arrives byte for byte (SHA-256 = agent-info)" || bad "node channel: agent-ps1 SHA-256" "(announced $ASHA)"
python3 - "$T/agent.ps1" "$AV" "$(sed -n 's/^AGENT_VERSION=//p' "$HERE/bin/pins.env")" <<'PYEOF' && ok "agent.ps1: UTF-8 BOM + CRLF, no invitation key, the announced version, selfcheck/self-update/tunnel-plan code inside" || bad "agent.ps1 content" ""
import sys
b = open(sys.argv[1], "rb").read(); ver = sys.argv[2]
assert b[:3] == b"\xef\xbb\xbf", "BOM"
t = b.decode("utf-8-sig")
assert "\r\n" in t and "\n" not in t.replace("\r\n", ""), "CRLF only"
assert "$EnrollKeyB64 = ''" in t, "the invitation key must be blank"
assert "$AgentVersion = '%s'" % ver in t and ver == sys.argv[3], "version"
for needle in ("function Update-Agent", "PCR-SELFCHECK-OK", "function Tunnel-Plan", "function Get-TunnelProcs", "function Test-TunnelCmdline"):
    assert needle in t, needle
for ph in ("@@HOST@@", "@@ENROLL_KEY_B64@@", "@@COMMON_PS@@", "@@ERRORS_JSON@@", "@@AGENT_VERSION@@", "@@RD_KEY@@"):
    assert ph not in t, ph
PYEOF
ssh "${N[@]}" "$U_ENR@$HOST" setup-bat </dev/null > "$T/setup-copy.bat"
python3 - "$T/setup-copy.bat" <<'PYEOF' && ok "setup-bat: the setup file for the desktop copy (starts as a .bat, holds #<PS1>, no invitation key)" || bad "setup-bat content" ""
import sys
t = open(sys.argv[1], "rb").read().decode("utf-8")
assert t.startswith("@echo off") and "\n#<PS1>" in t.replace("\r\n", "\n") and "$EnrollKeyB64 = ''" in t and "@@HOST@@" not in t
PYEOF
out=$(ssh "${O[@]}" "$U_ENR@$HOST" agent-ps1 </dev/null); has "an invitation key cannot fetch the agent file (only the computer's own channel can)" "$out" '"ok": false'
out=$(echo '{"version":"2.1.0","ok":true,"checks":{}}' | ssh "${N[@]}" "$U_ENR@$HOST" health); has "health reply: agent_sha256 is agent-info's" "$out" "$ASHA"

# ---- re-enrolment: the same name + the same host key replaces the old tunnel key line (also a hand-made line without our marker), says so, closes the old session
KEYB="$T/tunnel_key_b"; ssh-keygen -q -t ed25519 -N "" -f "$KEYB"
# درخواستِ «enroll» (JSON) برای کامپیوترِ ساختگی با کلیدِ تونلِ $1 و کلیدِ میزبانِ $2 (نامِ کامپیوتر: PCR-SELFTEST)
enrol_json() { python3 -c 'import json,sys; print(json.dumps({"computer": "PCR-SELFTEST", "user": "root", "windows": "test", "tunnel_pubkey": open(sys.argv[1]).read().strip(), "host_key": open(sys.argv[2]).read().strip()}))' "$1" "$2"; }
TKEYS=/var/lib/$U_TUN/.ssh/authorized_keys
out=$(enrol_json "$T/tunnel_key.pub" "$T/hostkey.pub" | ssh "${O[@]}" "$U_ENR@$HOST" enroll)
has "re-enrolment (same name, same host key, same tunnel key): accepted, says replaced=true" "$out" '"replaced": true'
has "...the key is the same: replaced_key=false" "$out" '"replaced_key": false'
[ "$(grep -c "permitlisten=\"127.0.0.1:$PORT\"" "$TKEYS")" = 1 ] && ok "...exactly one tunnel line for the port (no duplicate)" || bad "re-enrolment left a duplicate tunnel line" "$(grep -c "127.0.0.1:$PORT" "$TKEYS")"
kill -0 "$TUN" 2>/dev/null && ok "...the live tunnel session of the same key is not touched" || bad "re-enrolment with the same key closed the live session" ""
python3 - "$PCBIN" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
marker = " pc:pcr-selftest"
L.write_lines(L.TUNNEL_KEYS, [ln.rstrip()[: -len(marker)] if ln.rstrip().endswith(marker) else ln for ln in L.read_lines(L.TUNNEL_KEYS)], owner=L.TUNNEL_USER)    # a registration made by hand: no marker, only the permitlisten of the port
PYEOF
out=$(enrol_json "$KEYB.pub" "$T/hostkey.pub" | ssh "${O[@]}" "$U_ENR@$HOST" enroll)
has "re-enrolment over a HAND registration (no marker) with a NEW tunnel key: replaced, replaced_key=true" "$out" '"replaced_key": true'
[ "$(grep -c "permitlisten=\"127.0.0.1:$PORT\"" "$TKEYS")" = 1 ] && ok "...the old line is gone, exactly one line for the port" || bad "the hand-made line was not replaced cleanly" ""
has "...and the line holds the NEW key" "$(cat "$TKEYS")" "$(cut -d' ' -f2 "$KEYB.pub")"
hasnt "...the OLD key is no longer accepted by the tunnel user" "$(cat "$TKEYS")" "$(cut -d' ' -f2 "$T/tunnel_key.pub")"
sleep 2
if kill -0 "$TUN" 2>/dev/null; then bad "the session of the OLD key is closed when its key is replaced (so the new key can take the port)" "(still running)"; else ok "the session of the OLD key is closed when its key is replaced (so the new key can take the port)"; fi; TUN=""
out=$(enrol_json "$T/tunnel_key.pub" "$T/hostkey.pub" | ssh "${O[@]}" "$U_ENR@$HOST" enroll); has "back to the first key: accepted" "$out" '"replaced_key": true'
ssh-keygen -q -t ed25519 -N "" -f "$T/hostkey3"
out=$(enrol_json "$T/tunnel_key.pub" "$T/hostkey3.pub" | ssh "${O[@]}" "$U_ENR@$HOST" enroll); has "another host key is still refused (a copied file does not replace the computer)" "$out" "another host key"
tunnel_up
out=$(echo '{}' | ssh "${N[@]}" "$U_ENR@$HOST" ping); has "the computer's own channel works again with its key" "$out" '"server_time"'
out=$($PC pcr-selftest run again); has "pc NAME run through the restored tunnel" "$out" "fake-ps: again"

# ---- the stuck tunnel: the server's -R listener exists but the SSH banner never comes back (forwarded connections reset)
out=$(PCR_STUCK_N=1 PCR_STUCK_GAP=0 python3 "$PYDIR/pc-watch"); hasnt "pc-watch: a HEALTHY tunnel is never closed (even with PCR_STUCK_N=1)" "$out" "stuck tunnel session closed"
kill -0 "$TUN" 2>/dev/null && ok "...its session is still running" || bad "pc-watch closed a healthy tunnel" ""
kill "$TUN"; wait "$TUN" 2>/dev/null; TUN=""; sleep 2
python3 - 2395 <<'PYEOF' &
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(8); s.settimeout(1)
keep = []; end = time.time() + 180
while time.time() < end:
    try:
        c, _a = s.accept(); keep.append(c)              # accepts and says nothing: no SSH banner, like a tunnel whose forwarded connections are reset
    except OSError:
        pass
PYEOF
SILENT=$!; sleep 1
ssh -i "$T/tunnel_key" -p "$SSHP" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$T/known_hosts" -o ExitOnForwardFailure=yes -N -R "127.0.0.1:$PORT:127.0.0.1:2395" "$U_TUN@$HOST" 2>/dev/null &
STK=$!; sleep 4
out=$($PC list); has "a stuck tunnel looks DOWN to pc list (no banner) although the server holds the port" "$out" "tunnel down"
out=$(PCR_STUCK_N=2 PCR_STUCK_GAP=0 python3 "$PYDIR/pc-watch"); hasnt "pc-watch: the first sighting of a stuck tunnel only counts" "$out" "stuck tunnel session closed"
kill -0 "$STK" 2>/dev/null && ok "...nothing was closed yet" || bad "the stuck session was closed at the first sighting" ""
out=$(PCR_STUCK_N=2 PCR_STUCK_GAP=0 python3 "$PYDIR/pc-watch"); has "pc-watch: the second sighting closes ONLY that stuck session" "$out" "stuck tunnel session closed: 1"
sleep 2
if kill -0 "$STK" 2>/dev/null; then bad "the stuck session is gone (the computer's ssh exits and reconnects by itself)" "(still running)"; else ok "the stuck session is gone (the computer's ssh exits and reconnects by itself)"; fi; STK=""
kill "$SILENT" 2>/dev/null; SILENT=""
has "pc list --json: status.stuck_cleared_at is recorded" "$($PC list --json)" '"stuck_cleared_at"'
out=$($PC doctor pcr-selftest); has "pc doctor: PCR-E210 (the server closed a stuck session) is reported" "$out" "PCR-E210"
python3 - "$PCBIN" <<'PYEOF' && ok "kill_tunnel: only sshd sessions of the tunnel user are ever closed (a plain process on a port is left alone)" || bad "kill_tunnel guard" ""
import os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
p = subprocess.Popen([sys.executable, "-c", "import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', 2396)); s.listen(1); time.sleep(20)"])
time.sleep(1)
try:
    assert L.tunnel_listener_pids(2396) == [], "a python listener is not a tunnel session"
    assert L.kill_tunnel(2396) == 0
    time.sleep(0.3)
    assert p.poll() is None, "the plain process must be alive"
finally:
    p.kill(); p.wait()
PYEOF
tunnel_up
out=$($PC pcr-selftest run restored); has "the tunnel is back for the next tests" "$out" "fake-ps: restored"

# ---- the agent update path, push side: pc-watch (and pc NAME update-agent) replace only agent.ps1 on an online computer whose agent is older
# رکوردِ «به‌روزرسانیِ عامل» ِ کامپیوترِ ساختگی را پاک می‌کند (هر آزمون از صفر شروع شود)
reset_au() { python3 - "$PCBIN" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
L.node_patch("pcr-selftest", lambda n: n.pop("agent_update", None))
PYEOF
}
# یک فیلد (attempts / confirmed_at / ...) از رکوردِ agent_update ِ کامپیوترِ ساختگی را چاپ می‌کند
au_field() { python3 - "$PCBIN" "$1" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
print((L.node_load("pcr-selftest").get("agent_update") or {}).get(sys.argv[2], ""))
PYEOF
}
# یک اجرای pc-watch که فقط برای کامپیوترِ ساختگی و همان‌جا (بدونِ یونیتِ systemd) به‌روزرسانیِ عامل را انجام می‌دهد
UPD() { PCR_WATCH_NO_UPDATE=0 PCR_WATCH_INLINE=1 PCR_UPDATE_ONLY=pcr-selftest python3 "$PYDIR/pc-watch" "$@"; }
reset_au; rm -f "$T/authkeys.fixes" "$T/authkeys.agent" "$T/authkeys.noscp" "$T/authkeys.failswap"
echo '{"version":"2.1.0","ok":true,"checks":{}}' | ssh "${N[@]}" "$U_ENR@$HOST" health >/dev/null
out=$(UPD); has "pc-watch: an ONLINE computer whose agent is older gets the new agent.ps1 (only that file)" "$out" "pcr-selftest agent update sent"
cmp -s "$T/authkeys.agent" "$T/agent.ps1" && ok "...the file that reached the computer is byte for byte the agent the server renders (SHA-256 checked there)" || bad "the pushed agent differs from the rendered one" ""
has "...the swap script ran on the computer (SHA-256, selfcheck, backup, swap)" "$(cat "$T/authkeys.fixes" 2>/dev/null)" "agent-update"
has "pc list: shows the agent update (sent)" "$($PC list)" "agent update to $AV"
n1=$(grep -c agent-update "$T/authkeys.fixes")
out=$(UPD); hasnt "pc-watch: no second push right after (the new agent has not reported yet)" "$out" "agent update sent"
[ "$(grep -c agent-update "$T/authkeys.fixes")" = "$n1" ] && ok "...the computer received it exactly once" || bad "the agent was pushed twice" ""
echo "{\"version\":\"$AV\",\"ok\":true,\"checks\":{}}" | ssh "${N[@]}" "$U_ENR@$HOST" health >/dev/null
[ -n "$(au_field confirmed_at)" ] && ok "...the new agent's first report (with the new version) confirms the update in the record" || bad "the update was not confirmed" ""
out=$(UPD); hasnt "pc-watch: an up-to-date agent is never pushed" "$out" "agent update"
# the way the systemd unit pc-agent-update.service runs it (pc-watch --update)
reset_au; rm -f "$T/authkeys.fixes"
echo '{"version":"2.1.0","ok":true,"checks":{}}' | ssh "${N[@]}" "$U_ENR@$HOST" health >/dev/null
out=$(PCR_WATCH_NO_UPDATE=0 python3 "$PYDIR/pc-watch" --update); has "pc-watch --update (what pc-agent-update.service runs): the old agent is replaced" "$out" "pcr-selftest agent update sent"
reset_au; echo '{"version":"2.1.0","ok":true,"checks":{}}' | ssh "${N[@]}" "$U_ENR@$HOST" health >/dev/null
out=$(PCR_WATCH_NO_UPDATE=0 PCR_UNIT_PREFIX=no-such- python3 "$PYDIR/pc-watch"); hasnt "pc-watch (status run): a slow update is never started inside the 2-minute status run when the unit is missing" "$out" "agent update sent"
has "pc-watch (status run): ...it says that the unit could not be started" "$out" "could not be started"
echo "{\"version\":\"$AV\",\"ok\":true,\"checks\":{}}" | ssh "${N[@]}" "$U_ENR@$HOST" health >/dev/null
# failure: recorded, a gap before the next try, doctor tells it; then the manual command works (the file goes in small pieces)
reset_au; rm -f "$T/authkeys.fixes"
echo '{"version":"2.1.0","ok":true,"checks":{}}' | ssh "${N[@]}" "$U_ENR@$HOST" health >/dev/null
touch "$T/authkeys.failswap"
out=$(UPD); has "a failing swap is reported by pc-watch" "$out" "pcr-selftest agent update FAILED"
[ "$(au_field attempts)" = 1 ] && ok "...and recorded (attempts=1)" || bad "failed attempt not recorded" "($(au_field attempts))"
out=$(UPD); hasnt "...and NOT retried at once (30 minute gap)" "$out" "agent update"
has "pc doctor: the old agent is explained, with the failed automatic attempt" "$($PC doctor pcr-selftest)" "last automatic update attempt"
rm -f "$T/authkeys.failswap" "$T/authkeys.noscp" "$T/authkeys.drop" "$T/authkeys.agent"
out=$($PC pcr-selftest update-agent); has "pc NAME update-agent: the file goes in small gzip pieces (no scp, no one big transfer); updated" "$out" "updated"
has "...the stand-in received pieces, then the swap" "$(cat "$T/authkeys.fixes")" "agent-part"
has "...the swap script ran" "$(cat "$T/authkeys.fixes")" "agent-update"
cmp -s "$T/authkeys.agent" "$T/agent.ps1" && ok "...same bytes (pieces joined, gunzipped, SHA-256 checked)" || bad "pieces push differs" ""
[ "$(au_field attempts)" = 0 ] && ok "...the manual run resets the attempt counter" || bad "attempt counter not reset" ""
[ -z "$(ls "$T"/sftp/C:/ProgramData/PCRemote/agent-part-* 2>/dev/null)" ] && ok "...no piece is left on the computer after the swap" || bad "pieces left behind" ""
# a lossy line: the first remote calls are dropped (exit 255); every piece is retried and the push still completes
rm -f "$T/authkeys.fixes" "$T/authkeys.agent"; echo 6 > "$T/authkeys.drop"
out=$(PCR_PUSH_PAUSE=0 $PC pcr-selftest update-agent); has "a lossy line (the first 6 remote calls are dropped): every call is retried and the push completes" "$out" "updated"
cmp -s "$T/authkeys.agent" "$T/agent.ps1" && ok "...same bytes after the retries" || bad "retried push differs" ""
[ "$(cat "$T/authkeys.drop")" = 0 ] && ok "...all six drops were really hit (the retries happened)" || bad "drops not consumed" "($(cat "$T/authkeys.drop"))"
# resume: pieces that an earlier attempt left on the computer (right size) are not sent again
rm -f "$T/authkeys.fixes" "$T/authkeys.agent" "$T/authkeys.drop"
NP=$(python3 - "$PCBIN" "$T/sftp/C:/ProgramData/PCRemote" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
tag, chunks = L.agent_chunks(L.agent_ps1_bytes())
os.makedirs(sys.argv[2], exist_ok=True)
for i in (0, 1):
    open(os.path.join(sys.argv[2], "agent-part-%s-%03d.txt" % (tag, i)), "w").write(chunks[i])
open(os.path.join(sys.argv[2], "agent-part-%s-%03d.txt" % (tag, 2)), "w").write(chunks[2][:100])     # a damaged (short) piece is sent again
print(len(chunks))
PYEOF
)
out=$($PC pcr-selftest update-agent); has "resume: with pieces 0-1 already there (and a short piece 2) the push completes" "$out" "updated"
[ "$(grep -c '^agent-part$' "$T/authkeys.fixes")" = "$((NP - 2))" ] && ok "...only the missing and the damaged pieces were sent ($((NP - 2)) of $NP)" || bad "resume sent the wrong pieces" "($(grep -c '^agent-part$' "$T/authkeys.fixes") of $NP)"
cmp -s "$T/authkeys.agent" "$T/agent.ps1" && ok "...same bytes after the resume" || bad "resumed push differs" ""
# a dead line: every call fails; the push gives up with a message that names the piece, nothing is swapped
rm -f "$T/authkeys.fixes" "$T/authkeys.agent"; echo 9999 > "$T/authkeys.drop"
out=$(PCR_PUSH_PAUSE=0 $PC pcr-selftest update-agent); has "a dead line: the push reports FAILED and names the piece it stopped at" "$out" "could not send the agent (piece 1 of"
hasnt "...nothing was swapped" "$(cat "$T/authkeys.fixes" 2>/dev/null)" "agent-update"
rm -f "$T/authkeys.drop"
reset_au; rm -f "$T/authkeys.fixes"
echo '{"version":"2.1.0","ok":true,"checks":{}}' | ssh "${N[@]}" "$U_ENR@$HOST" health >/dev/null
out=$(PCR_NO_AUTO_UPDATE=1 UPD); hasnt "the kill switch (PCR_NO_AUTO_UPDATE=1) stops automatic updates" "$out" "agent update"
[ ! -s "$T/authkeys.fixes" ] && ok "...nothing was sent" || bad "kill switch ignored" ""
echo "{\"version\":\"$AV\",\"ok\":true,\"checks\":{}}" | ssh "${N[@]}" "$U_ENR@$HOST" health >/dev/null
python3 - "$PCBIN" <<'PYEOF' && ok "pcrlib.want_agent_update: version, report age, the out/no-auto-update file, the 30 min/2 h/6 h/12 h/24 h gaps, the 6-failure stop, the 3-pushes stop" || bad "want_agent_update rules" ""
import os, sys, tempfile, time
b = tempfile.mkdtemp(prefix="pcr-wau-", dir=os.environ.get("PCR_WAU_DIR") or None)         # v2.2.1: زیرِ پوشهٔ آزمون ($T/wau) تا در پایان پاک شود
os.environ["PCR_BASE"] = b; os.makedirs(os.path.join(b, "out"))
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
V = L.AGENT_VERSION
def node(ver="2.0.0", age=60, au=None):
    n = {"name": "x", "health": {"version": ver, "at_epoch": time.time() - age}}
    if au is not None:
        n["agent_update"] = au
    return n
now = time.time()
assert L.want_agent_update(node())[0], "older agent, fresh report"
assert not L.want_agent_update(node(ver=V))[0], "current agent"
assert not L.want_agent_update(node(ver="9.9.9"))[0], "never a downgrade"
assert not L.want_agent_update(node(age=2000))[0], "stale report"
assert not L.want_agent_update({"name": "x"})[0], "no health report at all"
assert not L.want_agent_update(node(au={"to": V, "ok": False, "attempts": 1, "ts": now - 60}))[0], "gap after 1 failure"
assert L.want_agent_update(node(au={"to": V, "ok": False, "attempts": 1, "ts": now - 2000}))[0], "30 min passed"
assert not L.want_agent_update(node(au={"to": V, "ok": False, "attempts": 2, "ts": now - 2000}))[0], "2 h gap after 2 failures"
assert L.want_agent_update(node(au={"to": V, "ok": False, "attempts": 3, "ts": now - 30000}))[0], "6 h passed"
assert not L.want_agent_update(node(au={"to": V, "ok": False, "attempts": 4, "ts": now - 30000}))[0], "12 h gap after 4 failures"
assert L.want_agent_update(node(au={"to": V, "ok": False, "attempts": 4, "ts": now - 50000}))[0], "12 h passed"
assert not L.want_agent_update(node(au={"to": V, "ok": False, "attempts": 5, "ts": now - 50000}))[0], "24 h gap after 5 failures"
assert L.want_agent_update(node(au={"to": V, "ok": False, "attempts": 5, "ts": now - 90000}))[0], "24 h passed"
assert not L.want_agent_update(node(au={"to": V, "ok": False, "attempts": 6, "ts": now - 900000}))[0], "gave up after 6 failures"
assert not L.want_agent_update(node(au={"to": V, "ok": True, "pushes": 1, "ts": now - 60}))[0], "just pushed"
assert L.want_agent_update(node(au={"to": V, "ok": True, "pushes": 1, "ts": now - 2000}))[0], "pushed 30 min ago and still old: once more"
assert not L.want_agent_update(node(au={"to": V, "ok": True, "pushes": 3, "ts": now - 90000}))[0], "pushed 3 times, still old: stop"
assert L.want_agent_update(node(au={"to": "1.0.0", "ok": False, "attempts": 6, "ts": now}))[0], "an old record of another version does not block"
open(os.path.join(b, "out", "no-auto-update"), "w").close()
assert not L.want_agent_update(node())[0], "out/no-auto-update"
PYEOF

# ---- the pieces of the agent push (pure): gzip + base64 in small pieces that join back to the exact agent; the encoded scripts stay small (the command line limit of the remote shell)
python3 - "$PCBIN" <<'PYEOF' && ok "pcrlib.agent_chunks: the pieces join (base64, gunzip) to the exact agent, none is longer than AGENT_CHUNK; the encoded scripts are short" || bad "agent_chunks / script sizes" ""
import base64, gzip, os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
data = L.agent_ps1_bytes()
tag, ch = L.agent_chunks(data)
assert gzip.decompress(base64.b64decode("".join(ch))) == data, "pieces do not join to the agent"
assert len(ch) >= 2 and all(0 < len(c) <= L.AGENT_CHUNK for c in ch), [len(c) for c in ch]
assert tag == L.sha256_hex(data)[:12].lower()
assert (tag, ch) == L.agent_chunks(data), "gzip must be deterministic (resume compares sizes)"
sha = L.sha256_hex(data)
assert len(L.ps_encoded(L.agent_swap_script(sha, L.AGENT_VERSION, tag, len(ch)))) < 7600, "swap script too long for a remote command line"
assert len(L.ps_encoded(L.agent_part_script(tag, 0))) < 2000 and len(L.ps_encoded(L.agent_parts_script(tag))) < 2000
assert "agent-part-%s-{0:D3}.txt" % tag in L.agent_swap_script(sha, L.AGENT_VERSION, tag, len(ch))
assert "agent-part-" not in L.agent_swap_script(sha, L.AGENT_VERSION).replace("agent-part-*.txt", "")
PYEOF

# ---- the tunnel-port allocator (pure): skips the registered computers, every other key line's port and a port something listens on
python3 - "$PCBIN" <<'PYEOF' && ok "pcrlib.alloc_tunnel_port: skips registered computers' ports, ports of foreign key lines (the owner's fallback tunnel) and busy ports" || bad "alloc_tunnel_port" ""
import os, socket, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
b = L.PORT_BASE
lines = ['restrict,port-forwarding,permitlisten="127.0.0.1:%d" ssh-ed25519 AAAA gpu-fallback:x' % (b + 3), 'restrict,port-forwarding,permitlisten="127.0.0.1:%d" ssh-ed25519 BBBB pc:y' % (b + 1)]
assert L.tunnel_ports_taken(lines) == {b + 1, b + 3}, L.tunnel_ports_taken(lines)
assert L.tunnel_ports_taken(['permitlisten="%d" ssh-ed25519 C z' % (b + 9)]) == {b + 9}, "the short permitlisten form"
assert L.alloc_tunnel_port([], set(), busy=lambda p: False) == b + 1
assert L.alloc_tunnel_port(lines, {b + 2}, busy=lambda p: False) == b + 4, "registered computer b+2, foreign key lines b+1 b+3"
assert L.alloc_tunnel_port(lines, {b + 2}, busy=lambda p: p == b + 4) == b + 5, "a port something listens on"
s = socket.socket(); s.bind(("127.0.0.1", 0)); s.listen(1); p = s.getsockname()[1]
assert L.port_busy(p), "a listening port is busy"
s.close()
assert not L.port_busy(p), "a free port is not busy"
PYEOF

# ---- offline wording, atomic writes and the temp-file sweep
python3 - "$PCBIN" <<'PYEOF' && ok "pcrlib.offline_phrase: never-seen computers are not described as «offline since» a time; the others are" || bad "offline_phrase" ""
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
never = L.offline_phrase({"name": "x", "status": {"since": "2026-12-03 10:48:32", "tunnel_up": False}})
assert "never seen online" in never and "offline since" not in never, never
never2 = L.offline_phrase({"name": "x", "status": {"since": "2026-12-03 10:48:32", "tunnel_up": False}, "last_seen": "2026-11-13 09:00:00", "last_ip": "1.2.3.4"})
assert "never seen online by the watcher" in never2 and "2026-11-13 09:00:00" in never2, never2
seen = L.offline_phrase({"name": "x", "status": {"since": "2026-12-05 08:00:00", "last_up": "2026-12-05 07:52:54", "tunnel_up": False}, "last_seen": "2026-12-05 08:25:31", "last_ip": "1.2.3.4"})
assert seen.startswith("offline since 2026-12-05 08:00:00") and "2026-12-05 07:52:54" in seen, seen
PYEOF
python3 - "$PCBIN" <<'PYEOF' && ok "write_atomic leaves no .tmp-* file behind when it fails; sweep_tmp removes only old .tmp-* files" || bad "atomic write / sweep" ""
import os, sys, tempfile, time
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
d = tempfile.mkdtemp(prefix="pcr-atomic-")
try:
    L.write_atomic(os.path.join(d, "f"), "x", owner="no-such-user-xyz")
    raise SystemExit("must fail")
except KeyError:
    pass
assert [f for f in os.listdir(d) if f.startswith(".tmp-")] == [], "the failed write left a temp file"
L.write_atomic(os.path.join(d, "ok"), "fine"); assert open(os.path.join(d, "ok")).read() == "fine"
old, new, keep = os.path.join(d, ".tmp-old"), os.path.join(d, ".tmp-new"), os.path.join(d, "keep.txt")
for p in (old, new, keep):
    open(p, "w").write("x")
os.utime(old, (time.time() - 7200, time.time() - 7200)); os.utime(keep, (time.time() - 7200, time.time() - 7200))
assert L.sweep_tmp(d, 3600) == 1
assert not os.path.exists(old) and os.path.exists(new) and os.path.exists(keep)
for f in os.listdir(d):
    os.remove(os.path.join(d, f))
os.rmdir(d)
PYEOF
grep -q "ClientAliveCountMax 10" "$HERE/install.sh" && ! grep -q "ClientAliveCountMax 3" "$HERE/install.sh" && ok "install.sh writes ClientAliveCountMax 10 for the tunnel user (lossy lines), not 3" || bad "install.sh ClientAliveCountMax" ""
grep -q "ServerAliveInterval=20 -o ServerAliveCountMax=15" "$HERE/windows/PC-Remote-Setup.template.bat" && ok "tunnel.cmd tolerates a lossy line (ServerAliveInterval 20 x CountMax 15)" || bad "tunnel.cmd keep-alive" ""

echo "=== 7d. v2.2.1: key lines from another checkout (nothing live is lost), the check-banner retry, the old invitation format, test leftovers"
out=$(bash "$HERE/tests/keys-guard.sh" 2>&1)
echo "$out" | grep -E '^(FAIL|RESULT)' | head -20
n=$(echo "$out" | grep -c '^PASS'); f=$(echo "$out" | grep -c '^FAIL')
PASS=$((PASS+n)); FAIL=$((FAIL+f))
[ "$f" = 0 ] && [ "$n" -ge 40 ] && ok "tests/keys-guard.sh: $n checks passed (pc from a second checkout loses no live key line; .bak, atomic, guard, keys-upgrade, tidy)" || bad "tests/keys-guard.sh" "($n passed, $f failed)"
out=$(python3 "$HERE/tests/check-retry.py" 2>&1)
echo "$out" | grep -E '^(FAIL|RESULT)' | head -10
n=$(echo "$out" | grep -c '^PASS'); f=$(echo "$out" | grep -c '^FAIL')
PASS=$((PASS+n)); FAIL=$((FAIL+f))
[ "$f" = 0 ] && [ "$n" -ge 6 ] && ok "tests/check-retry.py: $n checks passed (pc-enroll check retries a late banner once with 8 s)" || bad "tests/check-retry.py" "($n passed, $f failed)"
if [ -x "$HERE/tests/invite-upgrade.sh" ]; then
  out=$(bash "$HERE/tests/invite-upgrade.sh" 2>&1)
  echo "$out" | grep -E '^(FAIL|RESULT)' | head -10
  n=$(echo "$out" | grep -c '^PASS'); f=$(echo "$out" | grep -c '^FAIL')
  PASS=$((PASS+n)); FAIL=$((FAIL+f))
  [ "$f" = 0 ] && [ "$n" -ge 6 ] && ok "tests/invite-upgrade.sh: $n checks passed (an old-format invitation line still authenticates after the upgrade and now reports the client address)" || bad "tests/invite-upgrade.sh" "($n passed, $f failed)"
fi

echo "=== 7e. v2.2.2: pc rd - the synthetic doctor peer gets a short settle/retry after an hbbs restart (no transient FAIL)"
out=$(python3 "$HERE/tests/rd-settle.py" "$RDH" 2>&1)
echo "$out" | grep -E '^(FAIL|RESULT|NOTE|SKIP)' | head -20
n=$(echo "$out" | grep -c '^PASS'); f=$(echo "$out" | grep -c '^FAIL')
PASS=$((PASS+n)); FAIL=$((FAIL+f))
[ "$f" = 0 ] && [ "$n" -ge 18 ] && ok "tests/rd-settle.py: $n checks passed (a just-restarted hbbs no longer gives a transient FAIL on the doctor peer: pause, register again, ask again)" || bad "tests/rd-settle.py" "($n passed, $f failed)"

echo "=== 8. refusals"
out=$(ssh "${O[@]}" "$U_ENR@$HOST" 'id; cat /etc/shadow'); has "invite key: any other request is refused" "$out" '"ok": false'
out=$(timeout 10 ssh "${O[@]}" -W 127.0.0.1:22 "$U_ENR@$HOST" 2>&1 </dev/null | tail -2); has "invite key: no port forwarding to the server's own sshd" "$out" "orward"
out=$(timeout 12 ssh -i "$T/tunnel_key" -p "$SSHP" -o BatchMode=yes -o UserKnownHostsFile="$T/known_hosts" -o ExitOnForwardFailure=yes -N -R 127.0.0.1:22999:127.0.0.1:2299 "$U_TUN@$HOST" 2>&1 | tail -1); has "tunnel key: only its own port" "$out" "orward"
out=$(timeout 12 ssh -i "$T/tunnel_key" -p "$SSHP" -o BatchMode=yes -o UserKnownHostsFile="$T/known_hosts" "$U_TUN@$HOST" id 2>&1 | tail -1); hasnt "tunnel key: no shell" "$out" "uid="
echo "--- a forged host key is refused by pc (pinning)"
kill "$(cat "$T/sshd.pid")"; sleep 1
ssh-keygen -q -t ed25519 -N "" -f "$T/hostkey2"; sed -i "s#HostKey $T/hostkey\$#HostKey $T/hostkey2#" "$T/sshd_config"; /usr/sbin/sshd -f "$T/sshd_config"; sleep 1
out=$($PC pcr-selftest run x 2>&1); has "pinned host key: a different key is refused" "$out" "HOST IDENTIFICATION"

echo "=== 8b. after the invitation is revoked the computer's own channel still works; the error catalogue"
$PC revoke "$IID" > /dev/null
out=$(echo '{}' | ssh "${O[@]}" "$U_ENR@$HOST" ping 2>&1); has "the revoked invitation no longer works (its key is gone from the server)" "$out" "Permission denied"
out=$(echo '{}' | ssh "${N[@]}" "$U_ENR@$HOST" ping); has "...but the computer's own channel (its tunnel key) still does: health/diag/ping keep working for as long as it is enrolled" "$out" '"server_time"'
out=$($PC errors); has "pc errors: the catalogue lists the codes" "$out" "PCR-E005"
$PC errors --md > "$T/errors.md"; cmp -s "$T/errors.md" "$HERE/docs/ERRORS-fa.md" && ok "docs/ERRORS-fa.md is exactly what pc errors --md prints (generated from windows/errors.json)" || bad "docs/ERRORS-fa.md is out of date" "(run: pc errors --md > docs/ERRORS-fa.md)"
python3 - "$HERE/windows/errors.json" <<'PYEOF' && ok "errors.json: every code has Persian what/cause/todo, codes are unique, patterns compile" || bad "errors.json" ""
import json, re, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))["errors"]
codes = [e["code"] for e in d]
assert len(codes) == len(set(codes))
for e in d:
    assert re.match(r"^PCR-E[0-9]{3}$", e["code"]), e["code"]
    for k in ("title", "what", "cause", "todo"):
        assert re.search("[\u0600-\u06FF]", e[k]), (e["code"], k)
    for p in e["patterns"]:
        re.compile(p)
    if e["fix"] and e["fix"] != "retry":
        assert e["fix_label"], e["code"]
PYEOF

echo "=== 9. clean-up"
kill "$KA" 2>/dev/null; KA=""
$PC ctl-remove "$CTLID" --no-push | head -1
$PC remove pcr-selftest
sleep 3
if kill -0 "$TUN" 2>/dev/null; then bad "pc remove closes the removed computer's tunnel" "(its ssh client is still running)"; else ok "pc remove closes the removed computer's tunnel"; fi
kill "$TUN" 2>/dev/null; TUN=""
$PC revoke "$CID" >/dev/null
rm -f "$(dirname "$PCBIN")"/../logs/_enroll/diag-unenrolled-pc-*.json 2>/dev/null          # فقط فایل‌های همین آزمون (نصب‌های ناقامِ واقعی می‌مانند)
out=$($PC); hasnt "no leftovers in pc list" "$out" "pcr-selftest"
LEFT1=$(ls /tmp/pcr-live-test-*.bin 2>/dev/null | wc -l)
[ "$LEFT1" -le "$LEFT0" ] && ok "no /tmp/pcr-live-test-*.bin file was left behind by the live test" || bad "the live test left temporary files in /tmp" "($LEFT0 before, $LEFT1 after)"
cleanup                                                                                     # v2.2.1: همان پاک‌سازیِ پایانیِ trap، همین‌جا تا بتوانیم نتیجه‌اش را بسنجیم (تکرارپذیر است)
WAU1=$(ls -d /tmp/pcr-wau-* 2>/dev/null | wc -l)
[ "$WAU1" -le "$WAU0" ] && [ ! -e "$PCR_WAU_DIR" ] && ok "no /tmp/pcr-wau-* folder was left behind (the want_agent_update test works under \$T/wau, which the clean-up removes)" || bad "the test left /tmp/pcr-wau-* folders" "($WAU0 before, $WAU1 after)"
left=$(python3 - "$PCBIN" "$RID" <<'PYEOF'
import os, sqlite3, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import pcrlib as L
db = os.path.join(L.RD_DIR, "db_v2.sqlite3")
print(len([r for r in sqlite3.connect(db, timeout=10).execute("SELECT id FROM peer WHERE id = ?", (sys.argv[2],))]) if os.path.isfile(db) else 0)
PYEOF
)
[ "$left" = 0 ] && ok "the stand-in's synthetic RustDesk id ($RID) is gone from the hbbs database after the run" || bad "the synthetic RustDesk id is still in the hbbs database" "($RID)"
# پوشهٔ موقتِ خودِ آزمون (کلیدهای کامپیوترِ ساختگی) در پایانِ آزمونِ موفق پاک می‌شود (در شکست برای بررسی می‌ماند)؛ فقط دو مسیرِ شناخته‌شده پاک می‌شود
case "$T" in
  /tmp/pct|*/sbx/t) if [ "$FAIL" = 0 ]; then cleanup; rm -rf "$T"; [ ! -e "$T" ] && ok "the test's own scratch folder (the stand-in's keys) is removed" || bad "the test's scratch folder is still there" "($T)"; fi ;;
esac
echo "RESULT: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
