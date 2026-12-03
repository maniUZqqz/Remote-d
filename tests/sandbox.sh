#!/bin/bash
# tests/sandbox.sh - «جعبهٔ آزمایش»: یک نسخهٔ یک‌بارمصرف از کلِ سمتِ سرور (کاربرانِ pcrt-*، sshd روی 127.0.0.1:2290، hbbs/hbbr روی
# پورت‌های آزمایشی 39116/39117، پوشهٔ /var/lib/pcrt-base) بدونِ دست زدن به sshd ِ زنده، /opt/pc-remote، ufw یا کاربرانِ واقعی.
#   bash tests/sandbox.sh up     می‌سازد (install.sh با PCR_SANDBOX=1 + sshd ِ آزمایشی)
#   bash tests/sandbox.sh test   selftest.sh را روی آن اجرا می‌کند
#   bash tests/sandbox.sh down   همه‌چیز را برمی‌دارد (کاربران، sudoers، یونیت‌ها، پوشه‌ها، فرایندها)
#   bash tests/sandbox.sh all    up + test + down (حتی اگر test شکست بخورد، down اجرا می‌شود)
# پیش‌نیاز: یک hbbs/hbbr ِ آزمایشی دیگر روی ۳۹۱۱۶/۳۹۱۱۷ نباشد؛ UDP ِ 39116 در ufw برای آزمونِ ثبتِ شناسه باز باشد (موقت).
set -u
SRC=$(dirname "$(dirname "$(readlink -f "$0")")")
SBX=/root/stage/sbx            # فقط فایل‌های آزمایشی (کلیدِ مدیر، sshd)
BASE=/var/lib/pcrt-base        # نسخهٔ آزمایشیِ مخزن (بیرون از /root تا sudo و systemd ProtectHome مشکل نداشته باشند)
export PCR_SANDBOX=1 PCR_BASE=$BASE PCR_USER_TUNNEL=pcrt-tun PCR_USER_ENROLL=pcrt-enr PCR_USER_CTL=pcrt-ctl PCR_USER_RD=pcrt-rd
export PCR_ADMIN=$SBX/pc_admin PCR_KNOWN=$SBX/pc_known_hosts PCR_HOST_KEY=$SBX/hostkey.pub PCR_SSHD_CONF=$SBX/sshd.d/61-pc-remote.conf
export PCR_SUDOERS=/etc/sudoers.d/pcrt-stage-test PCR_PUBLIC_HOST=127.0.0.1 PCR_SSH_PORT=2290
export PCR_RD_HOST=${PCR_RD_HOST:-87.107.160.17} PCR_RD_PORT=39116 PCR_RD_RELAY_PORT=39117 PCR_RD_DIR=/var/lib/pcrt-rd PCR_UNIT_PREFIX=pcrt-
export PCR_CACHE=${PCR_CACHE:-/root/stage/remote-dl}     # the pinned downloads are already there (SHA-256 checked); otherwise install.sh downloads them
export PCR_RD_INSTALL=1 PCR_PORT_BASE=22800 PCR_PC=$BASE/bin/pc PCR_TEST_DIR=/root/stage/sbx/t

up() {
  mkdir -p "$SBX/sshd.d"; rm -rf "$BASE"; mkdir -p "$BASE"
  (cd "$SRC" && tar --exclude=.git --exclude=nodes --exclude=invites --exclude=out --exclude=ctl -cf - .) | tar -C "$BASE" -xf -
  [ -f "$SBX/hostkey" ] || ssh-keygen -q -t ed25519 -N "" -f "$SBX/hostkey"
  env | grep '^PCR_' > "$BASE/pcr.local.env"     # pc-enroll/pc-ctl run through sudo (clean environment): they read this file instead
  bash "$BASE/install.sh" || return 1
  cat > "$SBX/sshd_config" <<CFG
Port 2290
ListenAddress 127.0.0.1
HostKey $SBX/hostkey
PidFile $SBX/sshd.pid
UsePAM yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
LogLevel VERBOSE
Include $SBX/sshd.d/*.conf
CFG
  /usr/sbin/sshd -t -f "$SBX/sshd_config" || return 1
  /usr/sbin/sshd -f "$SBX/sshd_config"; sleep 1
  echo "sandbox up: sshd 127.0.0.1:2290, hbbs/hbbr on 39116/39117, base $BASE"
}

down() {
  [ -f "$SBX/sshd.pid" ] && kill "$(cat "$SBX/sshd.pid")" 2>/dev/null
  systemctl disable --now pcrt-hbbs.service pcrt-hbbr.service >/dev/null 2>&1
  rm -f /etc/systemd/system/pcrt-hbbs.service /etc/systemd/system/pcrt-hbbr.service /etc/sudoers.d/pcrt-stage-test
  systemctl daemon-reload
  for u in pcrt-tun pcrt-enr pcrt-ctl pcrt-rd; do id -u "$u" >/dev/null 2>&1 && userdel -r "$u" 2>/dev/null; done
  rm -rf "$BASE" /var/lib/pcrt-rd /var/lib/pcrt-sbx "$SBX"
  echo "sandbox removed"
}

case "${1:-}" in
  up) up ;;
  test) bash "$BASE/selftest.sh" ;;
  down) down ;;
  all) up && bash "$BASE/selftest.sh"; rc=$?; down; exit $rc ;;
  *) sed -n 2,11p "$0"; exit 2 ;;
esac
