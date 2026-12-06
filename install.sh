#!/bin/bash
# PC Remote - سمتِ سرور (تکرارپذیر). نسخهٔ ۲: + سرورِ RustDesk (hbbs/hbbr)، + کاربرِ کنترلر (pcctl)، + آزمونِ زنده.
# Independent of NMarketing.
#   pcremote : tunnel user - no shell; each computer's key may only open ITS port on 127.0.0.1 (reverse tunnel)
#   pcenroll : the setup files' invitation keys - each may only run bin/pc-enroll (through one sudo rule)
#   pcctl    : the owner's controller keys - each may only run bin/pc-ctl (list/ping/rustdesk-exe) and jump to the tunnel ports
#   pcrd     : runs the RustDesk servers (pc-hbbs, pc-hbbr); data in /var/lib/pc-rustdesk (key + database, 700)
#   /root/.ssh/pc_admin : the key `pc` logs in to the computers with; their host keys are pinned in /root/.ssh/pc_known_hosts
# Undo: rm /etc/ssh/sshd_config.d/61-pc-remote.conf /etc/sudoers.d/pc-remote /usr/local/bin/pc; systemctl reload ssh;
#       systemctl disable --now pc-hbbs pc-hbbr pc-live-test.timer pc-watch.timer; rm /etc/systemd/system/pc-{hbbs,hbbr}.service \
#         /etc/systemd/system/pc-live-test.{service,timer} /etc/systemd/system/pc-watch.{service,timer} /etc/systemd/system/pc-agent-update.service;
#       ufw delete allow 21115:21117/tcp; ufw delete allow 21116/udp;
#       userdel -r pcremote; userdel -r pcenroll; userdel -r pcctl; userdel pcrd   (the RustDesk data: rm -r /var/lib/pc-rustdesk)
# Needs: root, openssh-server, python3, sudo, curl, unzip, systemd. The repository should be at /opt/pc-remote.
# Every path/name below can be overridden with PCR_* variables: that is how tests/sandbox.sh installs a throw-away copy
# (other users, a sandbox sshd, test ports) without touching the live system. PCR_SANDBOX=1 also skips ufw, the
# /usr/local/bin link, the sshd reload and the live-test timer.
set -euo pipefail
B=${PCR_BASE:-/opt/pc-remote}
SANDBOX=${PCR_SANDBOX:-0}
U_TUN=${PCR_USER_TUNNEL:-pcremote}; U_ENR=${PCR_USER_ENROLL:-pcenroll}; U_CTL=${PCR_USER_CTL:-pcctl}; U_RD=${PCR_USER_RD:-pcrd}
CONF=${PCR_SSHD_CONF:-/etc/ssh/sshd_config.d/61-pc-remote.conf}
SUDOERS=${PCR_SUDOERS:-/etc/sudoers.d/pc-remote}
ADMIN=${PCR_ADMIN:-/root/.ssh/pc_admin}
KNOWN=${PCR_KNOWN:-/root/.ssh/pc_known_hosts}
PUBLIC_HOST=${PCR_PUBLIC_HOST:-87.107.160.17}
RD_DIR=${PCR_RD_DIR:-/var/lib/pc-rustdesk}
RD_BIN=${PCR_RD_BIN:-$B/rustdesk-server}          # where hbbs/hbbr/rustdesk-utils are unpacked (outside /root: the units use ProtectHome)
RD_HOST=${PCR_RD_HOST:-$PUBLIC_HOST}
RD_PORT=${PCR_RD_PORT:-21116}
RD_RELAY=${PCR_RD_RELAY_PORT:-21117}
UNIT_PREFIX=${PCR_UNIT_PREFIX:-pc-}
UNIT_DIR=${PCR_UNIT_DIR:-/etc/systemd/system}
CACHE=${PCR_CACHE:-}                         # optional: a folder that may already hold the pinned downloads (checked by SHA-256)
# shellcheck disable=SC1091
. "$B/bin/pins.env"

# fetch NAME URL SHA256 DEST_DIR : DEST_DIR/NAME گذاشته و با SHA-256 ِ سنجاق‌شده سنجیده می‌شود (اول کاشه، بعد اینترنت)
fetch() {
  local name=$1 url=$2 sha=$3 dir=$4
  mkdir -p "$dir"
  if [ -f "$dir/$name" ] && echo "$sha  $dir/$name" | sha256sum -c --status; then return 0; fi
  if [ -n "$CACHE" ] && [ -f "$CACHE/$name" ] && echo "$sha  $CACHE/$name" | sha256sum -c --status; then
    install -m 644 "$CACHE/$name" "$dir/$name"; echo "$name: copied from $CACHE (SHA-256 verified)"; return 0
  fi
  if curl -fsSL --retry 3 --max-time 600 -o "$dir/$name.part" "$url" && echo "$sha  $dir/$name.part" | sha256sum -c --status; then
    mv "$dir/$name.part" "$dir/$name"; echo "$name: downloaded and verified"; return 0
  fi
  rm -f "$dir/$name.part"; echo "WARNING: could not fetch $name ($url)" >&2; return 1
}

id -u "$U_TUN" >/dev/null 2>&1 || useradd --system --create-home --home-dir "/var/lib/$U_TUN" --shell /usr/sbin/nologin "$U_TUN"
id -u "$U_ENR" >/dev/null 2>&1 || useradd --system --create-home --home-dir "/var/lib/$U_ENR" --shell /bin/sh "$U_ENR"
id -u "$U_CTL" >/dev/null 2>&1 || useradd --system --create-home --home-dir "/var/lib/$U_CTL" --shell /bin/sh "$U_CTL"
id -u "$U_RD"  >/dev/null 2>&1 || useradd --system --no-create-home --home-dir "$RD_DIR" --shell /usr/sbin/nologin "$U_RD"
for u in "$U_TUN" "$U_ENR" "$U_CTL"; do
  passwd -l "$u" >/dev/null 2>&1 || true
  install -d -m 700 -o "$u" -g "$u" "/var/lib/$u/.ssh"
  [ -f "/var/lib/$u/.ssh/authorized_keys" ] || install -m 600 -o "$u" -g "$u" /dev/null "/var/lib/$u/.ssh/authorized_keys"
done
passwd -l "$U_RD" >/dev/null 2>&1 || true

install -d -m 700 "$(dirname "$ADMIN")"
[ -f "$ADMIN" ] || ssh-keygen -q -t ed25519 -N "" -C "pc-remote-admin@$(hostname)" -f "$ADMIN"
touch "$KNOWN" && chmod 600 "$KNOWN"

# ---- sshd: users pcremote (tunnel), pcenroll (enrol), pcctl (controller: list + jump to the tunnel ports only)
# v2.2: the tunnel users are on a LOSSY home line (~35% packet loss seen on the first real install): ClientAliveInterval 30 x ClientAliveCountMax 10
# (5 minutes) so a few lost keep-alive packets do not drop a live session; the Windows tunnel (tunnel.cmd) uses ServerAliveInterval 20 x CountMax 15.
# The value was 3 before; this script now writes 10 and keeps it (the live server already had 10 set by hand, so nothing is rewritten there).
mkdir -p "$(dirname "$CONF")"
cat > "$CONF.new" <<EOF
# PC Remote (install.sh). Per-key options in the users' authorized_keys narrow it further.
Match User $U_TUN
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    AllowTcpForwarding remote
    AllowStreamLocalForwarding no
    AllowAgentForwarding no
    X11Forwarding no
    PermitTunnel no
    PermitUserRC no
    PermitTTY no
    GatewayPorts no
    ClientAliveInterval 30
    ClientAliveCountMax 10
    ForceCommand /bin/false
Match User $U_ENR
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    AllowTcpForwarding no
    AllowStreamLocalForwarding no
    AllowAgentForwarding no
    X11Forwarding no
    PermitTunnel no
    PermitUserRC no
    PermitTTY no
Match User $U_CTL
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    AllowTcpForwarding local
    AllowStreamLocalForwarding no
    AllowAgentForwarding no
    X11Forwarding no
    PermitTunnel no
    PermitUserRC no
    PermitTTY no
    GatewayPorts no
EOF
if ! cmp -s "$CONF.new" "$CONF" 2>/dev/null; then
  mv "$CONF.new" "$CONF"
  if [ "$SANDBOX" = 1 ]; then echo "sshd drop-in written: $CONF (sandbox: not reloaded)"; else sshd -t; systemctl reload ssh; echo "sshd: $CONF installed"; fi
else
  rm -f "$CONF.new"
fi

# ---- leftovers of interrupted atomic writes (".tmp-*" in the three .ssh folders, older than an hour; exact name pattern only) and of the old live tests
for u in "$U_TUN" "$U_ENR" "$U_CTL"; do find "/var/lib/$u/.ssh" -maxdepth 1 -type f -name '.tmp-*' -mmin +60 -delete 2>/dev/null || true; done
[ "$SANDBOX" = 1 ] || find /tmp -maxdepth 1 -type f -name 'pcr-live-test-*.bin' -mtime +1 -delete 2>/dev/null || true

# ---- sudo: pcenroll -> pc-enroll, pcctl -> pc-ctl (nothing else)
printf '%s ALL=(root) NOPASSWD: %s/bin/pc-enroll\n%s ALL=(root) NOPASSWD: %s/bin/pc-ctl\n' "$U_ENR" "$B" "$U_CTL" "$B" > "$SUDOERS.new"
chmod 440 "$SUDOERS.new"
visudo -cf "$SUDOERS.new" >/dev/null && mv "$SUDOERS.new" "$SUDOERS"

# ---- the packages the computers fetch over the SSH channel (not in git): OpenSSH for Windows + the RustDesk client
mkdir -p "$B/windows"
fetch "$OPENSSH_ZIP_NAME" "$OPENSSH_ZIP_URL" "$OPENSSH_ZIP_SHA256" "$B/windows" || echo "  (only computers whose Windows can add OpenSSH Server by itself will work)" >&2
fetch "$RD_CLIENT_EXE" "$RD_CLIENT_URL" "$RD_CLIENT_SHA256" "$B/windows" || echo "  (the graphical part cannot be installed on computers until this is fetched)" >&2

# ---- the RustDesk server (AGPL-3.0, official release binaries, unmodified): hbbs + hbbr under systemd, small memory limits
if [ "$SANDBOX" != 1 ] || [ "${PCR_RD_INSTALL:-0}" = 1 ]; then
  if fetch "$RD_SERVER_ZIP" "$RD_SERVER_URL" "$RD_SERVER_SHA256" "$B/windows"; then
    mkdir -p "$RD_BIN"
    unzip -oj -q "$B/windows/$RD_SERVER_ZIP" 'amd64/hbbs' 'amd64/hbbr' 'amd64/rustdesk-utils' -d "$RD_BIN"
    chmod 755 "$RD_BIN" "$RD_BIN"/*
    install -d -m 700 -o "$U_RD" -g "$U_RD" "$RD_DIR"
    for u in hbbs hbbr; do
      sed -e "s#@@RD_BIN@@#$RD_BIN#g" -e "s#@@RD_USER@@#$U_RD#g" -e "s#@@RD_DIR@@#$RD_DIR#g" -e "s#@@RD_HOST@@#$RD_HOST#g" \
          -e "s#@@RD_PORT@@#$RD_PORT#g" -e "s#@@RD_RELAY@@#$RD_RELAY#g" -e "s#@@UNIT_PREFIX@@#$UNIT_PREFIX#g" \
          "$B/systemd/pc-$u.service" > "$UNIT_DIR/${UNIT_PREFIX}$u.service"
    done
    systemctl daemon-reload
    systemctl enable "${UNIT_PREFIX}hbbs.service" "${UNIT_PREFIX}hbbr.service" >/dev/null 2>&1
    systemctl restart "${UNIT_PREFIX}hbbs.service" "${UNIT_PREFIX}hbbr.service"
    for _ in $(seq 1 30); do [ -s "$RD_DIR/id_ed25519.pub" ] && break; sleep 1; done
    chmod 600 "$RD_DIR/id_ed25519" 2>/dev/null || true       # hbbs writes the private key world-readable
    chown "$U_RD:$U_RD" "$RD_DIR"/* 2>/dev/null || true
    echo "RustDesk server up. Public key: $(cat "$RD_DIR/id_ed25519.pub" 2>/dev/null)"
  fi
fi

# ---- firewall: the RustDesk ports (the web-client ports 21118/21119 stay closed)
if [ "$SANDBOX" != 1 ] && command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  ufw allow "$((RD_PORT-1)):$RD_RELAY/tcp" comment 'PC Remote RustDesk (hbbs/hbbr)' >/dev/null
  ufw allow "$RD_PORT/udp" comment 'PC Remote RustDesk (hbbs)' >/dev/null
  echo "ufw: $((RD_PORT-1)):$RD_RELAY/tcp and $RD_PORT/udp allowed"
fi

# ---- the two-machine live test: a timer looks every 2 minutes whether the target computer is online and runs it once;
#      pc-watch: another timer records since when each computer is online/offline (pc list / pc doctor / the controller show it)
if [ "$SANDBOX" != 1 ]; then
  for u in pc-live-test.service pc-live-test.timer pc-watch.service pc-watch.timer pc-agent-update.service; do sed -e "s#@@BASE@@#$B#g" "$B/systemd/$u" > "$UNIT_DIR/$u"; done
  systemctl daemon-reload
  systemctl enable --now pc-live-test.timer pc-watch.timer >/dev/null 2>&1 || true
fi

# the repository is public: a pre-commit hook keeps keys and invitation files out of it
if [ -d "$B/.git" ]; then
  mkdir -p "$B/.git/hooks"
  printf '#!/bin/sh\nexec "$(git rev-parse --show-toplevel)/bin/check-public.sh"\n' > "$B/.git/hooks/pre-commit"
  chmod 755 "$B/.git/hooks/pre-commit"
fi

chown -R root:root "$B"
chmod 755 "$B" "$B/bin" "$B/windows"
chmod 755 "$B/bin/pc" "$B/bin/pc-enroll" "$B/bin/pc-ctl" "$B/bin/pc-watch" "$B/bin/check-public.sh" "$B/bin/rdproto.py" "$B/bin/live-test.sh" "$B/bin/live-test-watch.sh" 2>/dev/null || true
install -d -m 700 "$B/nodes" "$B/invites" "$B/out" "$B/ctl" "$B/logs"
[ "$SANDBOX" = 1 ] || ln -sf "$B/bin/pc" /usr/local/bin/pc
# the key lines of the owner's controllers (pcctl authorized_keys) are rebuilt from ctl/*.json: an install made before v2.2 has lines without the
# client address (the controller's last IP, used to open the fixed-IP firewall of the computers for the owner's PC) and without the fixed-IP permitopen
( cd "$B/bin" && python3 -c "import pcrlib; pcrlib.sync_ctl_keys()" ) || echo "WARNING: could not refresh the controller key lines" >&2
# v2.2.1: (۱) یک نسخهٔ تاریخ‌دارِ سه فایلِ کلید (فقط root؛ خط‌ها کلیدِ عمومی و فرمان‌اند، ولی با آن می‌شود یک ویرایشِ اشتباه را برگرداند)؛
#         (۲) خط‌های دعوت/کانالِ کامپیوترِ «قالبِ قدیمی» (۱۱/۱۶: بدونِ IP ِ مبدأ ⇒ ping بی client_ip و probe رد) به قالبِ فعلی می‌روند — همان کلید، همان شناسه، همان اعتبار
#         (pcrlib.upgrade_invite_lines؛ پشتیبانِ .bak کنارِ فایل)؛ (۳) بازماندهٔ آزمون‌ها پاک می‌شود: شناسه‌های ساختگیِ pcrt… در پایگاهِ hbbs و /tmp/pcr-wau-* (pc tidy)
if [ "$SANDBOX" != 1 ]; then
  K=/root/backups/pc-remote-keys-$(date +%Y%m%d-%H%M%S); mkdir -p "$K"; chmod 700 "$K"
  for u in "$U_TUN" "$U_ENR" "$U_CTL"; do [ -f "/var/lib/$u/.ssh/authorized_keys" ] && cp -p "/var/lib/$u/.ssh/authorized_keys" "$K/$u.authorized_keys" || true; done
  echo "key files copied to $K"
fi
( cd "$B/bin" && python3 -c "
import pcrlib
done = pcrlib.upgrade_invite_lines()
print('invitation key lines brought to the current format: %s' % (', '.join(n for _k, n in done) or 'none needed'))
r = pcrlib.tidy_test_leftovers()
print('test leftovers removed: %d synthetic RustDesk id(s), %d /tmp/pcr-wau-* folder(s)' % (r['rd_ids'], r['tmp_dirs']))
" ) || echo "WARNING: could not upgrade the invitation key lines / remove the test leftovers (pc keys-upgrade, pc tidy)" >&2
echo "PC Remote ready: pc invite  (a setup file for the computers),  pc invite-ctl  (the controller for the owner's PC)"
