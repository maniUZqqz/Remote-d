#!/bin/bash
# PC Remote - آزمونِ سرتاسریِ سمتِ سرور (نسخهٔ ۲). روی سرورِ واقعی: bash selftest.sh   — روی جعبهٔ آزمایش: bash tests/sandbox.sh test
# یک «کامپیوترِ ساختگی» (یک sshd ِ موقت روی 127.0.0.1:2299 با tests/fakeps.sh) و یک «کنترلرِ ساختگی» می‌سازد و می‌آزماید:
#   وضعیتِ سرورِ RustDesk ← دعوت ← ثبت ← تونل ← pc list/run ← RustDesk (ثبتِ شناسه، آنلاین بودن) ← حالتِ IP ثابت (مستقیم و بازگشت
#   به تونل) ← کنترلر (ثبت، list، پرش از سرور، محدودیت‌ها) ← ردِّ درخواست‌های نابجا (کلیدهای دعوت/تونل، کلیدِ میزبانِ جعلی) ← پاک‌سازی.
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
ok()  { echo "PASS  $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $1  $2"; FAIL=$((FAIL+1)); }
has() { case "$2" in *"$3"*) ok "$1";; *) bad "$1" "(missing «$3»; got: ${2:0:240})";; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1" "(unexpected «$3»)";; *) ok "$1";; esac; }
pj() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }          # JSON ← یک عبارتِ پایتون
# پاک‌سازیِ پایانیِ آزمون (روی هر خروج): تونلِ ساختگی، sshd ِ ساختگی و حلقهٔ نبضِ RustDesk را می‌بندد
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
           "@@RD_RELAY@@", "@@RD_KEY@@", "@@RD_EXE@@", "@@RD_SHA256@@", "@@RD_VERSION@@", "@@EXPIRES@@", "@@ENROLL_USER@@", "@@CTL_USER@@"):
    assert ph not in s, "install-time placeholder left: " + ph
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
out=$(PC_VERBOSE=1 $PC pcr-selftest run 'y' 2>&1); has "tunnel down: reachable directly" "$out" "route: direct"
$PC del-direct pcr-selftest >/dev/null
out=$($PC pcr-selftest run z 2>&1); has "no tunnel and no direct: a clear message" "$out" "not reachable"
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
out=$($PC sync-keys pcr-selftest); has "sync-keys: the controller key reaches the (stand-in) computer" "$out" "controller key(s))"
has "the stand-in authorizes the controller key" "$(cat "$T/authkeys")" "pc-remote-ctl:$CTLID"
C=(-i "$T/ctl_key" -p "$SSHP" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$T/ctlinv_known" -o ConnectTimeout=15)
out=$(ssh "${C[@]}" "$U_CTL@$HOST" list); has "ctl list: the computer" "$out" '"name": "pcr-selftest"'
has "ctl list: the RustDesk password (for the owner)" "$out" "$PW"
has "ctl list: the client pin" "$out" '"rd_client_exe"'
out=$(ssh "${C[@]}" "$U_CTL@$HOST" ping); has "ctl ping" "$out" '"ok": true'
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
out=$(ssh "${C[@]}" -o ExitOnForwardFailure=yes -N -R 127.0.0.1:24999:127.0.0.1:22 "$U_CTL@$HOST" 2>&1 | tail -1); has "the controller cannot open a reverse forward" "$out" "orward"

echo "=== 7b. the live test (bin/live-test.sh) and its watcher, against the stand-in (now with RustDesk registered)"
export PCR_LIVE_MIN_GAP=0
out=$(python3 "$RDPROTO" online "$RDH:$RDP" "$RID"); has "the keep-alive holds the synthetic RustDesk ID online (a real client re-registers every few seconds)" "$out" "$RID online"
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

echo "=== 9. clean-up"
kill "$KA" 2>/dev/null; KA=""
$PC ctl-remove "$CTLID" --no-push | head -1
$PC remove pcr-selftest
sleep 3
if kill -0 "$TUN" 2>/dev/null; then bad "pc remove closes the removed computer's tunnel" "(its ssh client is still running)"; else ok "pc remove closes the removed computer's tunnel"; fi
kill "$TUN" 2>/dev/null; TUN=""
$PC revoke "$IID" >/dev/null; $PC revoke "$CID" >/dev/null
out=$($PC); hasnt "no leftovers in pc list" "$out" "pcr-selftest"
echo "RESULT: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
