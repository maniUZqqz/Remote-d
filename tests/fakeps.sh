#!/bin/bash
# tests/fakeps.sh - «PowerShell ِ ساختگی» برای آزمون: فرمانِ اجباریِ sshd ِ stand-in (یک sshd ِ لینوکسی که نقشِ کامپیوترِ ویندوزی را بازی می‌کند).
# آرگومان ۱: فایلِ authorized_keys ِ همان stand-in (اثرِ «sync-keys» روی آن اعمال می‌شود، مثلِ administrators_authorized_keys ِ ویندوز).
# رفتار: «Write-Output pc-remote-ok» ← pc-remote-ok ؛ -EncodedCommand ِ همگام‌سازیِ کلیدها ← خطوطِ pc-remote-ctl را در فایل عوض می‌کند و
# «pc-remote-sync-ok N» می‌گوید؛ یکی از سه «تعمیرِ از راهِ دور» (pcrlib.REMOTE_FIXES: agent-health, restart-rustdesk, resync-time) ← «pc-remote-fix-ok ...» و نامِ تعمیر در
# فایلِ AK.fixes (تا آزمون ببیند کدام اجرا شد)؛ هر چیزِ دیگر ← «fake-ps: <فرمان>». (PowerShell ِ واقعیِ همین اسکریپت‌ها را tests/check-windows.ps1 می‌آزماید.)
AK="$1"
cmd="${SSH_ORIGINAL_COMMAND:-}"
case "$cmd" in
  *-EncodedCommand*)
    script=$(printf '%s' "${cmd##*-EncodedCommand }" | base64 -d | iconv -f UTF-16LE -t UTF-8)
    if printf '%s' "$script" | grep -q 'pc-remote-ctl'; then
      grep -v 'pc-remote-ctl' "$AK" > "$AK.new" || true
      new=$(printf '%s\n' "$script" | sed -n "s/^\$new = @(\(.*\))\$/\1/p" | tr ',' '\n' | sed "s/^'//; s/'\$//" | grep -v '^$' || true)
      [ -n "$new" ] && printf '%s\n' "$new" >> "$AK.new"
      mv "$AK.new" "$AK"
      echo "pc-remote-sync-ok $(printf '%s' "$new" | grep -c . || true)"
    elif printf '%s' "$script" | grep -q 'PC Remote health'; then
      echo agent-health >> "$AK.fixes"; echo "pc-remote-fix-ok the health task was started (fake-ps)"       # REMOTE_FIXES['agent-health'] (pc doctor --fix)
    elif printf '%s' "$script" | grep -q 'Restart-Service RustDesk'; then
      echo restart-rustdesk >> "$AK.fixes"; echo "pc-remote-fix-ok the RustDesk service was restarted (fake-ps)"
    elif printf '%s' "$script" | grep -q 'w32tm /resync'; then
      echo resync-time >> "$AK.fixes"; echo "pc-remote-fix-ok the clock was resynced (fake-ps)"
    else
      echo "fake-ps: (encoded command)"
    fi ;;
  *"Write-Output pc-remote-ok"*) echo "pc-remote-ok" ;;
  "scp -t "*|"scp -f "*|*" scp -t "*|*" scp -f "*) cd "${PCR_SFTP_DIR:-/tmp}" 2>/dev/null; exec $cmd ;;   # the old (non-sftp) scp protocol
  *sftp-server*) cd "${PCR_SFTP_DIR:-/tmp}" 2>/dev/null; exec $cmd ;;   # scp/sftp (the controller's «file transfer»): the real sftp-server, in a scratch folder
  "") echo "fake-ps: interactive session" ;;
  *) echo "fake-ps: $cmd" ;;
esac
