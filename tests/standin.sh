#!/bin/bash
# tests/standin.sh - داخلِ «جعبهٔ آزمایش» (tests/sandbox.sh up) یک کامپیوترِ ساختگی («demo-pc») را آنلاین نگه می‌دارد و فایلِ کنترلر می‌سازد،
# تا برنامهٔ ویندوزیِ PC-Remote-Controller را از رایانهٔ دفتر بیازماییم (با ssh -L 2290:127.0.0.1:2290 به این سرور).
#   bash tests/standin.sh up     ← می‌سازد؛ مسیرِ فایلِ کنترلر را چاپ می‌کند (/root/stage/sbx/controller.bat)
#   bash tests/standin.sh down   ← فرایندها را می‌کشد و رکوردها را پاک می‌کند
# هیچ‌چیز روی سرورِ زنده را عوض نمی‌کند (فقط نمونهٔ آزمایشی در /var/lib/pcrt-base).
# پورتِ sshd ِ ساختگی: PCR_STANDIN_PORT (پیش‌فرض 2298). اگر آن پورت جای دیگری (مثلاً stand-in ِ نشستِ دیگر) گرفته باشد، sshd ِ این‌جا بالا نمی‌آید
# و تونل بی‌صدا به sshd ِ آن یکی می‌رسد (کلیدِ میزبانِ ناهمخوان) — برای همین بالا آمدنِ sshd سنجیده می‌شود و پورتِ دیگر می‌شود داد.
set -u
BASE=/var/lib/pcrt-base
SBX=/root/stage/sbx
D=$SBX/demo
set -a; . "$BASE/pcr.local.env"; set +a
PC=$BASE/bin/pc
SPORT=${PCR_STANDIN_PORT:-2298}
case "${1:-}" in
up)
  mkdir -p "$D"; chmod 700 "$D"
  rm -f "$D"/hostkey "$D"/hostkey.pub "$D"/tunnel_key "$D"/tunnel_key.pub        # بقایای اجرای قبلی (وگرنه ssh-keygen منتظرِ «Overwrite?» می‌ماند)
  F=$($PC invite 2 | head -1)
  python3 - "$F" "$D" <<'PYEOF'
import re, sys, base64
s = open(sys.argv[1], "rb").read().decode("utf-8")
open(sys.argv[2] + "/enroll_key", "wb").write(base64.b64decode(re.search(r"\$EnrollKeyB64 = '([^']+)'", s).group(1)))
open(sys.argv[2] + "/known_hosts", "w").write(re.search(r"\$KnownHosts = '([^']+)'", s).group(1) + "\n")
PYEOF
  chmod 600 "$D/enroll_key"
  ssh-keygen -q -t ed25519 -N "" -f "$D/hostkey"; ssh-keygen -q -t ed25519 -N "" -f "$D/tunnel_key"
  cp "$PCR_ADMIN.pub" "$D/authkeys"; chmod 600 "$D/authkeys"
  cat > "$D/sshd_config" <<CFG
Port $SPORT
ListenAddress 127.0.0.1
HostKey $D/hostkey
PidFile $D/sshd.pid
AuthorizedKeysFile $D/authkeys
PasswordAuthentication no
PermitRootLogin prohibit-password
StrictModes no
UsePAM no
Subsystem sftp /usr/lib/openssh/sftp-server
ForceCommand $BASE/tests/fakeps.sh $D/authkeys
CFG
  if ss -ltn "sport = :$SPORT" | grep -q LISTEN; then echo "port $SPORT is already taken by another sshd; use PCR_STANDIN_PORT=<free port>" >&2; exit 1; fi
  /usr/sbin/sshd -f "$D/sshd_config"
  O=(-i "$D/enroll_key" -p "$PCR_SSH_PORT" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$D/known_hosts")
  python3 -c 'import json,sys; d=sys.argv[1]; print(json.dumps({"computer":"DEMO-PC","user":"root","windows":"Windows 10 Pro (demo)","tunnel_pubkey":open(d+"/tunnel_key.pub").read().strip(),"host_key":open(d+"/hostkey.pub").read().strip()}))' "$D" \
    | ssh "${O[@]}" "$PCR_USER_ENROLL@$PCR_PUBLIC_HOST" enroll > "$D/reply.json"
  PORT=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["port"])' "$D/reply.json")
  nohup ssh -i "$D/tunnel_key" -p "$PCR_SSH_PORT" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$D/known_hosts" -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 \
      -N -R "127.0.0.1:$PORT:127.0.0.1:$SPORT" "$PCR_USER_TUNNEL@$PCR_PUBLIC_HOST" > "$D/tunnel.log" 2>&1 &
  echo $! > "$D/tunnel.pid"
  RID=$(python3 $BASE/bin/rdproto.py register "$PCR_RD_HOST:$PCR_RD_PORT" | awk '{print $2}')
  echo "$RID" > "$D/rid"                                                        # v2.2.1: `down` برمی‌دارد‌اش از پایگاهِ hbbs (شناسهٔ ساختگیِ pcrt… برای همیشه نماند)
  HK=$(cut -d' ' -f1,2 "$D/hostkey.pub")
  printf '{"name":"demo-pc","host_key":"%s","rd_id":"%s","rd_password":"DemoPass12345","rd_version":"1.5.3"}' "$HK" "$RID" | ssh "${O[@]}" "$PCR_USER_ENROLL@$PCR_PUBLIC_HOST" gui > /dev/null
  nohup bash -c "while true; do python3 $BASE/bin/rdproto.py register $PCR_RD_HOST:$PCR_RD_PORT $RID >/dev/null 2>&1; sleep 15; done" > /dev/null 2>&1 &
  echo $! > "$D/rdloop.pid"
  $PC invite-ctl 2 | head -1 | xargs -I{} cp {} "$SBX/controller.bat"
  sleep 3
  $PC list --gui
  echo "controller file: $SBX/controller.bat   (demo RustDesk id $RID)"
  ;;
down)
  for f in tunnel rdloop sshd; do [ -f "$D/$f.pid" ] && kill "$(cat "$D/$f.pid")" 2>/dev/null; done
  $PC remove demo-pc 2>/dev/null; rm -f "$SBX/controller.bat"
  if [ -s "$D/rid" ]; then                                                       # v2.2.1: شناسهٔ ساختگیِ RustDesk ِ این stand-in را از پایگاهِ hbbs بردار (بعد از remove: دیگر شناسهٔ هیچ کامپیوتری نیست)
    python3 -c "import sys; sys.path.insert(0, '$BASE/bin'); import pcrlib as L; L.rd_forget_test_ids([open('$D/rid').read().strip()])" 2>/dev/null
  fi
  for c in $(ls "$BASE/ctl" 2>/dev/null | sed 's/\.json$//'); do $PC ctl-remove "$c" --no-push >/dev/null 2>&1; done
  rm -rf "$D"                                                                  # پوشهٔ ساختگیِ خودِ این اسکریپت (کلیدها، کانفیگ‌ها)
  echo "stand-in removed"
  ;;
*) sed -n 2,7p "$0" ;;
esac
