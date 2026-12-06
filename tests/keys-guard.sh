#!/bin/bash
# tests/keys-guard.sh - آزمونِ «چک‌اوتِ دوم» (v2.2.1): ثابت می‌کند که اجرای `pc` از هر نسخهٔ دیگر، هیچ خطِ زنده‌ای را از فایل‌های authorized_keys پاک نمی‌کند.
# درسِ حادثهٔ ۱۲/۰۶ (۸ دقیقه قطعی): `pc list` از پوشهٔ stage فایلِ زندهٔ pcenroll را بر اساسِ invites.json/nodes/ ِ خالیِ همان پوشه بازنوشت.
# این آزمون هیچ فایلِ زنده‌ای را نمی‌خواند و نمی‌نویسد: دو «چک‌اوتِ» ساختگی (live و second) + فایل‌های کلیدِ موقت (PCR_ENROLL_KEYS/PCR_TUNNEL_KEYS/PCR_CTL_KEYS)
# در یک پوشهٔ موقتِ /tmp ساخته می‌شود و در پایان پاک می‌شود. با کلیدهای ساختگیِ تازه (هیچ کلیدِ واقعی در کار نیست).
# اجرا: bash tests/keys-guard.sh   (از selftest.sh هم صدا زده می‌شود؛ خروجی PASS/FAIL ِ هر بررسی و «RESULT: n passed, m failed»؛ کدِ خروج ۰ = همه درست)
set -u
HERE=$(dirname "$(dirname "$(readlink -f "$0")")")
T=$(mktemp -d /tmp/pcr-kg-XXXXXX)
PASS=0; FAIL=0
trap 'rm -rf "$T" /tmp/pcr-wau-kgtest-fresh /tmp/pcr-wau-kgtest-old' EXIT
# یک بررسیِ موفق/ناموفق را چاپ و می‌شمارد
ok()  { echo "PASS  $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $1  $2"; FAIL=$((FAIL+1)); }
# یک کپیِ «چک‌اوت» از کدِ همین مخزن (بدونِ هیچ وضعیتِ زنده: nodes/ invites/ ctl/ out/ logs/ و فایل‌های بزرگ)
mkcheckout() {
  mkdir -p "$1"
  (cd "$HERE" && tar --exclude=.git --exclude=nodes --exclude=invites --exclude=out --exclude=ctl --exclude=logs --exclude=rustdesk-server \
      --exclude='*.zip' --exclude='*.exe' --exclude=pcr.local.env --exclude=invites.json --exclude=check-public.deny --exclude=__pycache__ -cf - bin windows) | tar -C "$1" -xf -
}
# «env -i»: هیچ PCR_* ِ جعبهٔ آزمایش یا سرورِ زنده به این آزمون نشت نمی‌کند؛ فقط مسیرهای موقتِ همین آزمون
ME=$(id -un)        # فایل‌های کلید به همین کاربر chown می‌شوند (کاربرانِ pcenroll/pcremote/pcctl لازم نیستند)
E=(env -i PATH="$PATH" HOME="$T" PCR_USER_ENROLL="$ME" PCR_USER_TUNNEL="$ME" PCR_USER_CTL="$ME" PCR_ENROLL_KEYS="$T/keys/enroll" PCR_TUNNEL_KEYS="$T/keys/tunnel" PCR_CTL_KEYS="$T/keys/ctl" PCR_RD_DIR="$T/rd"
   PCR_PUBLIC_HOST=203.0.113.9 PCR_HOST_KEY="$T/hostkey.pub" PCR_ADMIN="$T/admin" PCR_KNOWN="$T/known")
mkdir -p "$T/keys" "$T/rd"; chmod 700 "$T/keys"
ssh-keygen -q -t ed25519 -N "" -f "$T/hostkey" -C kg-host
for i in 1 2 3 4 5 6 7 8; do ssh-keygen -q -t ed25519 -N "" -f "$T/k$i" -C "kg-$i"; done
mkcheckout "$T/live"; mkcheckout "$T/second"
mkdir -p "$T/live/nodes" "$T/live/invites" "$T/live/out" "$T/live/ctl"
# وضعیتِ «زندهٔ» ساختگی: دعوتِ زنده A و O، دعوتِ منقضیِ X، کامپیوترِ pc1 (pcgone ثبت نشده)
python3 - "$T" <<'PYEOF'
import json, sys, time
T = sys.argv[1]
now = time.time()
json.dump({"aaaaaaaaaaaa": {"expires": now + 86400, "created": now, "kind": "pc"},
           "oooooooooooo": {"expires": now + 86400, "created": now, "kind": "pc"},
           "xxxxxxxxxxxx": {"expires": now - 10, "created": now - 90000, "kind": "pc"}}, open(T + "/live/invites.json", "w"))
json.dump({"name": "pc1", "port": 22999, "user": "u", "enrolled_at": "2026-01-01 00:00:00", "host_key": "ssh-ed25519 AAAA", "windows": "Windows 11"},
          open(T + "/live/nodes/pc1.json", "w"))
for i in ("aaaaaaaaaaaa", "oooooooooooo", "xxxxxxxxxxxx"):
    open(T + "/live/invites/" + i, "w").write("fake private key placeholder (never a real key)")
    open(T + "/live/out/PC-Remote-Setup-%s.bat" % i, "w").write("x")
PYEOF
# بخشِ base64 ِ کلیدِ عمومیِ ساختگیِ شمارهٔ $1
body() { cut -d' ' -f2 "$T/k$1.pub"; }
# ---- فایلِ «زندهٔ» pcenroll: ۷ خط (۵ زنده + ۲ مرده) — کلیدها ساختگی؛ قالبِ قدیمیِ ۱۱/۱۶ (O) بدونِ IP ِ مبدأ
LIVEBASE="$T/live"
python3 - "$T" "$LIVEBASE" <<'PYEOF'
import subprocess, sys
T, base = sys.argv[1], sys.argv[2]
def body(i):
    return open("%s/k%d.pub" % (T, i)).read().split()[1]
cur = 'restrict,command="sudo -n {b}/bin/pc-enroll {i} \\"${{SSH_ORIGINAL_COMMAND:-none}}\\" \\"${{SSH_CLIENT%% *}}\\"" ssh-ed25519 {k} {t}'
old = 'restrict,command="sudo -n {b}/bin/pc-enroll {i} \\"${{SSH_ORIGINAL_COMMAND:-none}}\\"" ssh-ed25519 {k} {t}'
lines = [
    cur.format(b=base, i="aaaaaaaaaaaa", k=body(1), t="pc-invite:aaaaaaaaaaaa"),            # 1 زنده، قالبِ فعلی
    cur.format(b=base, i="xxxxxxxxxxxx", k=body(2), t="pc-invite:xxxxxxxxxxxx"),            # 2 دعوتِ منقضی (با وضعیتِ خودش مرده)
    cur.format(b=base, i="node:pc1", k=body(3), t="pc-node:pc1"),                            # 3 کانالِ کامپیوترِ ثبت‌شده
    cur.format(b=base, i="node:pcgone", k=body(4), t="pc-node:pcgone"),                      # 4 کانالِ کامپیوترِ حذف‌شده (مرده)
    old.format(b=base, i="oooooooooooo", k=body(5), t="pc-invite:oooooooooooo"),             # 5 زنده، قالبِ قدیمی
    "ssh-ed25519 %s owner-laptop-by-hand" % body(6),                                          # 6 خطِ دستی (ناشناخته)
    cur.format(b="/nonexistent/other-checkout", i="bbbbbbbbbbbb", k=body(7), t="pc-invite:bbbbbbbbbbbb"),   # 7 چک‌اوتِ دیگر که وضعیتش خوانده نمی‌شود
]
open(T + "/keys/enroll.orig", "w").write("\n".join(lines) + "\n")
PYEOF
# فایلِ «زندهٔ» pcenroll را به محتوای اولیه برمی‌گرداند (و پشتیبان‌های قبلی را پاک می‌کند)
reset_keys() { cp "$T/keys/enroll.orig" "$T/keys/enroll"; chmod 600 "$T/keys/enroll"; rm -f "$T/keys/enroll.bak" "$T/keys/enroll.bak."*; }
# آیا این خط (کاملاً) در فایلِ pcenroll هست؟
has_line() { grep -qF -- "$1" "$T/keys/enroll"; }
reset_keys; ORIG=$(sha256sum < "$T/keys/enroll.orig")

echo "=== 1. the headline: pc list from ANOTHER checkout (no PCR_BASE) must not lose a live line"
out=$("${E[@]}" "$T/second/bin/pc" list 2>&1)
case "$out" in *Traceback*) bad "pc list from the second checkout runs" "$out";; *) ok "pc list from the second checkout runs without an error";; esac
for n in 1 3 5 6 7; do
  ln=$(sed -n "${n}p" "$T/keys/enroll.orig")
  has_line "$ln" && ok "live line $n survives (pc list from the second checkout)" || bad "live line $n was lost" "${ln:0:80}"
done
[ "$(grep -c . "$T/keys/enroll")" = 5 ] && ok "only the two lines that their OWN checkout calls dead went (expired invitation, removed computer)" || bad "line count" "$(grep -c . "$T/keys/enroll")"
[ -f "$T/keys/enroll.bak" ] && [ "$(sha256sum < "$T/keys/enroll.bak")" = "$ORIG" ] && ok "the previous file is kept as .bak (byte-identical)" || bad ".bak" ""
[ "$(stat -c %a "$T/keys/enroll")" = 600 ] && ok "the key file keeps mode 600" || bad "mode" "$(stat -c %a "$T/keys/enroll")"
[ -z "$(ls -A "$T/keys" | grep '^\.tmp-')" ] && ok "no .tmp-* leftovers next to the key file" || bad "tmp leftovers" "$(ls -A "$T/keys")"
SUM1=$(sha256sum < "$T/keys/enroll")
"${E[@]}" "$T/second/bin/pc" list >/dev/null 2>&1; "${E[@]}" "$T/second/bin/pc" list >/dev/null 2>&1
[ "$(sha256sum < "$T/keys/enroll")" = "$SUM1" ] && ok "repeating it changes nothing (idempotent, no new backup churn)" || bad "not idempotent" ""
ls "$T/live/invites/" | grep -q aaaaaaaaaaaa && ok "the second checkout never touches the live checkout's invites/ files" || bad "live invites/ touched" ""

echo "=== 2. a state that cannot be read is never read as «nothing is alive»"
reset_keys
echo '{"broken json' > "$T/live/invites.json.bad"; mv "$T/live/invites.json" "$T/live/invites.json.good"; mv "$T/live/invites.json.bad" "$T/live/invites.json"
for who in second live; do
  "${E[@]}" "$T/$who/bin/pc" list >/dev/null 2>&1
  [ "$(sha256sum < "$T/keys/enroll")" = "$ORIG" ] && ok "invites.json unreadable: pc list from $who changes no key line" || bad "key file changed with an unreadable invites.json ($who)" ""
done
[ "$(grep -c . "$T/keys/enroll")" = 7 ] && ok "...not even the dead node line: a checkout whose state is only partly readable is not judged at all" || bad "a line went although the state was unreadable" ""
for f in aaaaaaaaaaaa oooooooooooo xxxxxxxxxxxx; do [ -f "$T/live/invites/$f" ] || bad "invite file $f deleted although invites.json was unreadable" ""; done
ls "$T/live/invites" | wc -l | grep -q 3 && ok "invites/ and out/ files of the live checkout stay when invites.json is unreadable" || bad "invites/ files removed" ""
mv "$T/live/invites.json.good" "$T/live/invites.json"

echo "=== 3. the live checkout itself prunes correctly (and keeps what it cannot account for)"
reset_keys
"${E[@]}" "$T/live/bin/pc" list >/dev/null 2>&1
for n in 1 3 5 6 7; do has_line "$(sed -n "${n}p" "$T/keys/enroll.orig")" && ok "live checkout: line $n kept" || bad "live checkout lost line $n" ""; done
for n in 2 4; do has_line "$(sed -n "${n}p" "$T/keys/enroll.orig")" && bad "live checkout kept the dead line $n" "" || ok "live checkout: dead line $n removed"; done
[ ! -f "$T/live/invites/xxxxxxxxxxxx" ] && [ -f "$T/live/invites/aaaaaaaaaaaa" ] && ok "live checkout: the expired invitation's key file is gone, the live one's is not" || bad "invites/ pruning" ""

echo "=== 4. edit_keys refuses to drop an unaccounted line (the guard under every write)"
reset_keys
out=$("${E[@]}" python3 - "$T/second/bin" "$T/keys/enroll" <<'PYEOF' 2>&1
import os, sys
sys.path.insert(0, sys.argv[1])
import pcrlib as L
try:
    L.edit_keys(sys.argv[2], lambda lines: (lines[1:], []))
    print("WROTE")
except L.KeyGuardError as e:
    print("REFUSED", str(e)[:60])
PYEOF
)
case "$out" in REFUSED*) ok "edit_keys: dropping a line without a reason raises KeyGuardError";; *) bad "edit_keys wrote" "$out";; esac
[ "$(sha256sum < "$T/keys/enroll")" = "$ORIG" ] && ok "...and the file is untouched" || bad "file changed" ""
chmod 000 "$T/keys/enroll"
if [ "$(id -u)" = 0 ]; then chmod 600 "$T/keys/enroll"; else
  out=$("${E[@]}" python3 -c "
import sys; sys.path.insert(0, '$T/second/bin')
import pcrlib as L
try:
    L.edit_keys('$T/keys/enroll', lambda l: ([], l)); print('WROTE')
except L.KeyGuardError as e: print('REFUSED')" 2>&1); chmod 600 "$T/keys/enroll"; case "$out" in REFUSED*) ok "an unreadable key file is never overwritten";; *) bad "unreadable file overwritten" "$out";; esac
fi

echo "=== 5. pc keys: what belongs to whom"
reset_keys
out=$("${E[@]}" "$T/second/bin/pc" keys 2>&1)
case "$out" in *"another checkout ($T/live): 5"*) ok "pc keys (second checkout): 5 lines belong to the live checkout";; *) bad "pc keys counts" "$out";; esac
case "$out" in *"unknown shape (hand-made): 1"*) ok "pc keys: the hand-made line is reported and left alone";; *) bad "pc keys unknown" "$out";; esac
out=$("${E[@]}" "$T/live/bin/pc" keys 2>&1)
case "$out" in *"old command format: 1"*) ok "pc keys (live checkout): exactly one line has the old command format";; *) bad "pc keys old format" "$out";; esac
out=$("${E[@]}" "$T/second/bin/pc" list 2>&1 >/dev/null | head -3)
case "$out" in *"belong to another checkout"*) ok "pc list from a different checkout says so on stderr (it owns none of the lines)";; *) bad "no note from a foreign checkout" "$out";; esac

echo "=== 6. the controller keys (pcctl) and the tunnel keys are guarded the same way"
python3 - "$T" <<'PYEOF'
import json, sys
T = sys.argv[1]
body = open(T + "/k8.pub").read().split()[1]
open(T + "/live/ctl/c1.json", "w").write(json.dumps({"id": "cccccccccccc", "label": "owner-pc", "pubkey": "ssh-ed25519 " + body, "enrolled_at": "2026-01-01"}))
PYEOF
"${E[@]}" python3 -c "
import sys; sys.path.insert(0, '$T/live/bin')
import pcrlib as L
L.sync_ctl_keys()"
LIVECTL=$(sha256sum < "$T/keys/ctl")
[ "$(grep -c pc-ctl:cccccccccccc "$T/keys/ctl")" = 1 ] && ok "live checkout: controller key line written" || bad "ctl line" "$(cat "$T/keys/ctl")"
"${E[@]}" python3 -c "
import sys; sys.path.insert(0, '$T/second/bin')
import pcrlib as L
L.sync_ctl_keys()"
[ "$(sha256sum < "$T/keys/ctl")" = "$LIVECTL" ] && ok "second checkout (no controllers of its own): sync_ctl_keys leaves the live controller line alone" || bad "ctl wiped by the second checkout" "$(cat "$T/keys/ctl")"
echo 'ssh-ed25519 AAAA-by-hand-ctl owner-by-hand' >> "$T/keys/ctl"
"${E[@]}" python3 -c "
import sys; sys.path.insert(0, '$T/live/bin')
import pcrlib as L
L.sync_ctl_keys()"
grep -q owner-by-hand "$T/keys/ctl" && grep -q pc-ctl:cccccccccccc "$T/keys/ctl" && ok "live checkout: a hand-made line in the controller key file survives the rebuild" || bad "hand-made ctl line lost" ""
printf 'restrict,port-forwarding,permitlisten="127.0.0.1:22301" ssh-ed25519 AAAA-fake pc:other\n' > "$T/keys/tunnel"
out=$("${E[@]}" python3 - "$T/second/bin" <<'PYEOF' 2>&1
import sys
sys.path.insert(0, sys.argv[1])
import pcrlib as L
try:
    L.edit_keys(L.TUNNEL_KEYS, lambda lines: ([], []))
    print("WROTE")
except L.KeyGuardError:
    print("REFUSED")
PYEOF
)
[ "$out" = REFUSED ] && ok "tunnel key file: emptying it is refused too" || bad "tunnel key file emptied" "$out"

echo "=== 7. pc keys-upgrade: the old command format becomes the current one; key, id and validity do not change"
reset_keys
before_key=$(sed -n 5p "$T/keys/enroll" | grep -o 'ssh-ed25519 [A-Za-z0-9+/=]*')
out=$("${E[@]}" "$T/second/bin/pc" keys-upgrade 2>&1)
[ "$(sha256sum < "$T/keys/enroll")" = "$ORIG" ] && ok "keys-upgrade from the second checkout touches nothing of the live checkout's lines" || bad "second checkout upgraded foreign lines" "$out"
out=$("${E[@]}" "$T/live/bin/pc" keys-upgrade --dry-run 2>&1)
case "$out" in *"would rewrite invite oooooooooooo"*) ok "keys-upgrade --dry-run names the old line and writes nothing";; *) bad "dry-run" "$out";; esac
[ "$(sha256sum < "$T/keys/enroll")" = "$ORIG" ] && ok "...the file is byte-identical after --dry-run" || bad "dry-run wrote" ""
out=$("${E[@]}" "$T/live/bin/pc" keys-upgrade 2>&1)
case "$out" in *"rewrote invite oooooooooooo"*) ok "keys-upgrade rewrites the old line";; *) bad "keys-upgrade" "$out";; esac
l5=$(grep -F "pc-invite:oooooooooooo" "$T/keys/enroll")
case "$l5" in *'${SSH_CLIENT%% *}'*) ok "the upgraded line passes the client address (\${SSH_CLIENT%% *}) to pc-enroll";; *) bad "client address missing" "$l5";; esac
[ "$(echo "$l5" | grep -o 'ssh-ed25519 [A-Za-z0-9+/=]*')" = "$before_key" ] && ok "the key is unchanged" || bad "key changed" ""
[ "$(sed -n 5p "$T/keys/enroll" | grep -c oooooooooooo)" = 1 ] && ok "the line keeps its position and its invitation id" || bad "position/id" ""
python3 -c "
import json
d = json.load(open('$T/live/invites.json'))
assert 'oooooooooooo' in d and d['oooooooooooo']['expires'] > 0
" && ok "invites.json (the validity) is not touched by the upgrade" || bad "validity" ""
[ -f "$T/keys/enroll.bak" ] && [ "$(sha256sum < "$T/keys/enroll.bak")" = "$ORIG" ] && ok "the file before the upgrade is kept as .bak" || bad "no .bak before the upgrade" ""
for n in 1 2 3 4 6 7; do has_line "$(sed -n "${n}p" "$T/keys/enroll.orig")" && ok "line $n is byte-identical after the upgrade" || bad "line $n changed" ""; done
out=$("${E[@]}" "$T/live/bin/pc" keys-upgrade 2>&1)
case "$out" in *"already in the current format"*) ok "running it again is a no-op";; *) bad "second keys-upgrade" "$out";; esac

echo "=== 8. pc tidy: the test leftovers (synthetic RustDesk ids, /tmp/pcr-wau-* folders)"
python3 - "$T/rd" <<'PYEOF'
import sqlite3, sys, os
con = sqlite3.connect(os.path.join(sys.argv[1], "db_v2.sqlite3"))
con.execute("CREATE TABLE peer (guid blob primary key not null, id varchar(100) not null, uuid blob not null, pk blob not null, created_at datetime not null default(current_timestamp), user blob, status tinyint, note varchar(300), info text not null) without rowid")
for i, rid in enumerate(["pcrt0123abcd", "pcrt89ef4567", "pcrdoctor", "123456789", "pcrtZZZZZZZZ", "pcrt0123abcdef"]):
    con.execute("INSERT INTO peer (guid, id, uuid, pk, info) VALUES (?,?,?,?,?)", (bytes([i]) * 4, rid, b"u", b"p", "{}"))
con.commit()
PYEOF
mkdir -p /tmp/pcr-wau-kgtest-old /tmp/pcr-wau-kgtest-fresh; touch -d '3 hours ago' /tmp/pcr-wau-kgtest-old
out=$("${E[@]}" "$T/live/bin/pc" tidy --dry-run 2>&1)
case "$out" in *"would remove 2 synthetic RustDesk id(s)"*) ok "pc tidy --dry-run: counts exactly the 2 synthetic ids (pcrt + 8 hex)";; *) bad "tidy dry-run" "$out";; esac
[ "$(python3 -c "import sqlite3; print(sqlite3.connect('$T/rd/db_v2.sqlite3').execute('select count(*) from peer').fetchone()[0])")" = 6 ] && [ -d /tmp/pcr-wau-kgtest-old ] && ok "...and removes nothing" || bad "dry-run deleted" ""
out=$("${E[@]}" "$T/live/bin/pc" tidy 2>&1)
case "$out" in *"removed 2 synthetic RustDesk id(s)"*) ok "pc tidy removes the 2 synthetic ids";; *) bad "tidy" "$out";; esac
[ ! -d /tmp/pcr-wau-kgtest-old ] && [ -d /tmp/pcr-wau-kgtest-fresh ] && ok "pc tidy removes a /tmp/pcr-wau-* folder older than an hour and leaves a fresh one (a test may still be running)" || bad "wau folder rules" ""
left=$(python3 -c "import sqlite3; print(','.join(sorted(r[0] for r in sqlite3.connect('$T/rd/db_v2.sqlite3').execute('select id from peer'))))")
[ "$left" = "123456789,pcrdoctor,pcrt0123abcdef,pcrtZZZZZZZZ" ] && ok "...a real-looking id, the fixed pcrdoctor id and look-alikes stay" || bad "wrong rows left" "$left"
"${E[@]}" python3 -c "
import sys; sys.path.insert(0, '$T/live/bin')
import pcrlib as L
n = L.rd_forget_test_ids(['123456789', 'pcrdoctor'])
print(n)" | grep -qx 0 && ok "rd_forget_test_ids never deletes an id that is not of the synthetic shape, even when asked" || bad "deleted a real-looking id" ""

echo "RESULT: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
