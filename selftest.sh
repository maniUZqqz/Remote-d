#!/bin/bash
# PC Remote - آزمونِ سرتاسریِ سمتِ سرور (نسخهٔ ۲.۱). روی سرورِ واقعی: bash selftest.sh   — روی جعبهٔ آزمایش: bash tests/sandbox.sh test
# یک «کامپیوترِ ساختگی» (یک sshd ِ موقت روی 127.0.0.1:2299 با tests/fakeps.sh) و یک «کنترلرِ ساختگی» می‌سازد و می‌آزماید:
#   وضعیتِ سرورِ RustDesk ← دعوت ← ثبت ← تونل ← pc list/run ← RustDesk (ثبتِ شناسه، آنلاین بودن) ← حالتِ IP ثابت (مستقیم و بازگشت
#   به تونل) ← کنترلر (ثبت، list، پرش از سرور، محدودیت‌ها) ← «کانالِ کامپیوتر» (گزارشِ سلامت، لاگ، پروب، ping؛ بعد از ابطالِ دعوت هم)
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
PASS=0; FAIL=0; TUN=""; KA=""
LEFT0=$(ls /tmp/pcr-live-test-*.bin 2>/dev/null | wc -l)       # بقایای قدیمیِ آزمونِ زنده؛ این اجرا نباید چیزی به آن‌ها اضافه کند
ok()  { echo "PASS  $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $1  $2"; FAIL=$((FAIL+1)); }
has() { case "$2" in *"$3"*) ok "$1";; *) bad "$1" "(missing «$3»; got: ${2:0:240})";; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1" "(unexpected «$3»)";; *) ok "$1";; esac; }
pj() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }          # JSON ← یک عبارتِ پایتون
# پاک‌سازیِ پایانیِ آزمون (روی هر خروج): تونلِ ساختگی، sshd ِ ساختگی و حلقهٔ نبضِ RustDesk را می‌بندد.
# مهم: باید پیش از پاک‌کردنِ پوشهٔ $T اجرا شود (pid ِ sshd در $T/sshd.pid است)؛ وگرنه sshd ِ ساختگی روی ۲۲۹۹ می‌ماند و اجرای بعدی می‌شکند
cleanup() {
  [ -n "$KA" ] && kill "$KA" 2>/dev/null
  [ -n "$TUN" ] && kill "$TUN" 2>/dev/null
  [ -f "$T/sshd.pid" ] && kill "$(cat "$T/sshd.pid")" 2>/dev/null
  wait 2>/dev/null
}
trap cleanup EXIT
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
reply=$(python3 -c 'import json,sys; print(json.dumps({"computer": "PCR-SELFTEST", "user": "root", "windows": "test", "tunnel_pubkey": open(sys.argv[1]+"/tunnel_key.pub").read().strip(), "host_key": open(sys.argv[1]+"/hostkey.pub").read().strip()}))' "$T" \
  | ssh "${O[@]}" "$U_ENR@$HOST" enroll)
has "enroll ok" "$reply" '"ok": true'
PORT=$(echo "$reply" | pj 'd["port"]')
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
# پوشهٔ موقتِ خودِ آزمون (کلیدهای کامپیوترِ ساختگی) در پایانِ آزمونِ موفق پاک می‌شود (در شکست برای بررسی می‌ماند)؛ فقط دو مسیرِ شناخته‌شده پاک می‌شود
case "$T" in
  /tmp/pct|*/sbx/t) if [ "$FAIL" = 0 ]; then cleanup; rm -rf "$T"; [ ! -e "$T" ] && ok "the test's own scratch folder (the stand-in's keys) is removed" || bad "the test's scratch folder is still there" "($T)"; fi ;;
esac
echo "RESULT: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
