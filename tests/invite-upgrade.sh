#!/bin/bash
# tests/invite-upgrade.sh - «ثبت‌نامِ خشکِ» یک دعوتِ قالب‌قدیمی (v2.2.1): ثابت می‌کند که `pc keys-upgrade` خطِ دعوتِ قدیمی (قالبِ ۱۱/۱۶: بدونِ IP ِ مبدأ) را به قالبِ فعلی می‌برد
# بی‌آنکه کلید، شناسه و اعتبارِ دعوت عوض شود، و دعوت بعد از آن هنوز وارد می‌شود (با همان کلیدِ خصوصی) و حالا client_ip را هم می‌گیرد (probe کار می‌کند).
# چطور: یک sshd ِ موقت روی 127.0.0.1:2297 (کاربرِ root با کلیدِ دعوتِ ساختگی؛ فرمانِ اجباریِ خطِ کلید = pc-enroll ِ یک چک‌اوتِ موقت) — همان ساز و کارِ خطِ واقعیِ pcenroll
# ولی روی پورتِ آزمایشی و فایلِ کلیدِ موقت؛ به sshd ِ زنده و فایل‌های زنده دست نمی‌زند. کلیدها همه ساختگی‌اند. به root نیاز دارد (sudo -n)؛ بدونِ root «SKIP».
# اجرا: bash tests/invite-upgrade.sh (از selftest.sh هم صدا زده می‌شود). خروجی: PASS/FAIL و «RESULT: n passed, m failed»؛ کدِ خروج ۰ = همه درست.
set -u
if [ "$(id -u)" != 0 ]; then echo "SKIP  needs root (the throw-away sshd logs in as root and runs pc-enroll through sudo)"; echo "RESULT: 0 passed, 0 failed"; exit 0; fi
HERE=$(dirname "$(dirname "$(readlink -f "$0")")")
T=$(mktemp -d /tmp/pcr-iu-XXXXXX)
PASS=0; FAIL=0; SSHD=""; LISTEN=""
# sshd ِ موقت و شنونده را می‌کشد و پوشهٔ موقتِ همین آزمون را پاک می‌کند (فقط مسیرِ mktemp ِ خودش)
cleanup() { [ -n "$SSHD" ] && kill "$SSHD" 2>/dev/null; [ -n "$LISTEN" ] && kill "$LISTEN" 2>/dev/null; wait 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT
# یک بررسیِ موفق/ناموفق را چاپ و می‌شمارد
ok()  { echo "PASS  $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $1  $2"; FAIL=$((FAIL+1)); }
PORT=2297
if ss -ltnH 2>/dev/null | grep -qE "127\.0\.0\.1:$PORT( |\$)"; then echo "FAIL  the test port 127.0.0.1:$PORT is already in use"; echo "RESULT: 0 passed, 1 failed"; exit 1; fi
# ---- یک چک‌اوتِ موقت (کدِ همین مخزن + وضعیتِ ساختگی: یک دعوتِ زنده)
mkdir -p "$T/base" "$T/keys"
(cd "$HERE" && tar --exclude=.git --exclude=nodes --exclude=invites --exclude=out --exclude=ctl --exclude=logs --exclude=rustdesk-server --exclude='*.zip' --exclude='*.exe' \
   --exclude=pcr.local.env --exclude=invites.json --exclude=check-public.deny --exclude=__pycache__ -cf - bin windows) | tar -C "$T/base" -xf -
mkdir -p "$T/base/nodes"
IID=$(python3 -c "import secrets; print(secrets.token_hex(6))")
EXPIRES=$(python3 -c "import time; print(time.time() + 86400)")
printf '{"%s": {"expires": %s, "created": %s}}\n' "$IID" "$EXPIRES" "$(python3 -c 'import time; print(time.time())')" > "$T/base/invites.json"
ssh-keygen -q -t ed25519 -N "" -f "$T/invkey" -C "pc-invite-$IID"; ssh-keygen -q -t ed25519 -N "" -f "$T/otherkey" -C other; ssh-keygen -q -t ed25519 -N "" -f "$T/hostkey"
BODY=$(cut -d' ' -f2 "$T/invkey.pub")
# ---- خطِ «قالبِ قدیمیِ ۱۱/۱۶» (دقیقاً همان شکلی که در فایلِ واقعی بود): بدونِ ${SSH_CLIENT%% *}
python3 - "$T" "$IID" "$BODY" <<'PYEOF'
import sys
T, iid, body = sys.argv[1:4]
line = 'restrict,command="sudo -n %s/base/bin/pc-enroll %s \\"${SSH_ORIGINAL_COMMAND:-none}\\"" ssh-ed25519 %s pc-invite:%s' % (T, iid, body, iid)
open(T + "/keys/authkeys", "w").write(line + "\n")
PYEOF
chmod 600 "$T/keys/authkeys"; cp "$T/keys/authkeys" "$T/keys/authkeys.orig"
cat > "$T/sshd_config" <<CFG
Port $PORT
ListenAddress 127.0.0.1
HostKey $T/hostkey
PidFile $T/sshd.pid
AuthorizedKeysFile $T/keys/authkeys
PasswordAuthentication no
PermitRootLogin yes
StrictModes no
UsePAM no
CFG
/usr/sbin/sshd -f "$T/sshd_config"; sleep 1; SSHD=$(cat "$T/sshd.pid" 2>/dev/null)
S=(-i "$T/invkey" -p $PORT -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -o ConnectTimeout=10 -o LogLevel=ERROR root@127.0.0.1)
E=(env -i PATH="$PATH" HOME="$T" PCR_ENROLL_KEYS="$T/keys/authkeys" PCR_TUNNEL_KEYS="$T/keys/t" PCR_CTL_KEYS="$T/keys/c" PCR_USER_ENROLL=root PCR_USER_TUNNEL=root PCR_USER_CTL=root PCR_RD_DIR="$T/rd")
# یک شنونده که nonce را می‌دهد (برای probe)
python3 - <<'PYEOF' &
import socket
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", 2296)); s.listen(5)
s.settimeout(60)
try:
    while True:
        c, _ = s.accept(); c.sendall(b"NONCE12345678"); c.close()
except OSError:
    pass
PYEOF
LISTEN=$!; sleep 0.5

echo "=== before: the old line (no client address)"
out=$(echo '{}' | ssh "${S[@]}" ping 2>&1)
case "$out" in *'"ok": true'*) ok "the old-format line authenticates (the key works)";; *) bad "old line does not authenticate" "$out";; esac
case "$out" in *'"client_ip": ""'*) ok "...but ping reports an EMPTY client_ip (the bug of the old format)";; *) bad "expected an empty client_ip with the old format" "$out";; esac
out=$(echo '{"port":2296,"nonce":"NONCE12345678"}' | ssh "${S[@]}" probe 2>&1)
case "$out" in *"bad probe request"*) ok "...and probe is refused (bad probe request)";; *) bad "old format: probe" "$out";; esac
out=$(ssh -i "$T/otherkey" -p $PORT -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -o ConnectTimeout=10 -o LogLevel=ERROR root@127.0.0.1 ping 2>&1 </dev/null)
case "$out" in *"Permission denied"*) ok "another key is refused (the test sshd really uses only this key line)";; *) bad "another key was accepted" "$out";; esac

echo "=== the upgrade"
out=$("${E[@]}" "$T/base/bin/pc" keys-upgrade 2>&1)
case "$out" in *"rewrote invite $IID"*) ok "pc keys-upgrade: rewrote exactly this invitation line";; *) bad "keys-upgrade output" "$out";; esac
NEW=$(cat "$T/keys/authkeys")
[ "$(grep -c . "$T/keys/authkeys")" = 1 ] && ok "still exactly one line" || bad "line count" "$(cat "$T/keys/authkeys")"
[ "$(echo "$NEW" | grep -o 'ssh-ed25519 [A-Za-z0-9+/=]*')" = "ssh-ed25519 $BODY" ] && ok "the key is the same one (byte for byte)" || bad "the key changed" ""
case "$NEW" in *"pc-invite:$IID") ok "the invitation id is the same";; *) bad "id changed" "$NEW";; esac
case "$NEW" in *'${SSH_CLIENT%% *}'*) ok "the line now passes \${SSH_CLIENT%% *} (the client address) to pc-enroll";; *) bad "no client address in the new line" "$NEW";; esac
python3 -c "
import json, sys
d = json.load(open('$T/base/invites.json'))
assert list(d) == ['$IID'] and d['$IID']['expires'] == $EXPIRES, d
" && ok "the validity (invites.json) is untouched: same id, same expiry" || bad "validity changed" ""
[ "$(sha256sum < "$T/keys/authkeys.bak")" = "$(sha256sum < "$T/keys/authkeys.orig")" ] && ok "the file before the upgrade is kept as .bak (byte-identical)" || bad ".bak" ""
[ "$(stat -c %a "$T/keys/authkeys")" = 600 ] && ok "the key file stays mode 600" || bad "mode" ""

echo "=== after: the same private key, the same invitation"
out=$(echo '{}' | ssh "${S[@]}" ping 2>&1)
case "$out" in *'"ok": true'*'"client_ip": "127.0.0.1"'*) ok "the SAME private key still authenticates and ping now reports the client address (127.0.0.1)";; *) bad "ping after the upgrade" "$out";; esac
out=$(echo '{"port":2296,"nonce":"NONCE12345678"}' | ssh "${S[@]}" probe 2>&1)
case "$out" in *'"ok": true'*'"reachable": true'*) ok "probe works now (the fixed-IP detection can run): the server reached the test listener and saw the nonce";; *) bad "probe after the upgrade" "$out";; esac
out=$(ssh "${S[@]}" 'id; cat /etc/shadow' 2>&1 </dev/null)
case "$out" in *"uid="*) bad "the forced command was bypassed" "$out";; *) ok "the key still can do nothing but pc-enroll (a shell command is not executed)";; esac
out=$(echo '{}' | ssh "${S[@]}" ping 2>&1; "${E[@]}" "$T/base/bin/pc" keys-upgrade 2>&1)
case "$out" in *"already in the current format"*) ok "running the upgrade again is a no-op";; *) bad "second upgrade" "$out";; esac

echo "RESULT: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
