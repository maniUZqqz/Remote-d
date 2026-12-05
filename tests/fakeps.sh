#!/bin/bash
# tests/fakeps.sh - «PowerShell ِ ساختگی» برای آزمون: فرمانِ اجباریِ sshd ِ stand-in (یک sshd ِ لینوکسی که نقشِ کامپیوترِ ویندوزی را بازی می‌کند).
# آرگومان ۱: فایلِ authorized_keys ِ همان stand-in (اثرِ «sync-keys» روی آن اعمال می‌شود، مثلِ administrators_authorized_keys ِ ویندوز).
# رفتار: «Write-Output pc-remote-ok» ← pc-remote-ok ؛ -EncodedCommand ِ همگام‌سازیِ کلیدها ← خطوطِ pc-remote-ctl را در فایل عوض می‌کند و
# «pc-remote-sync-ok N» می‌گوید؛ یکی از سه «تعمیرِ از راهِ دور» (pcrlib.REMOTE_FIXES: agent-health, restart-rustdesk, resync-time) ← «pc-remote-fix-ok ...» و نامِ تعمیر در
# فایلِ AK.fixes (تا آزمون ببیند کدام اجرا شد)؛ v2.2: «جایگزینیِ عامل» (pcrlib.agent_swap_script؛ فایلِ scp‌شده با SHA-256 سنجیده و در AK.agent نگه داشته می‌شود) و
# فرستادنِ base64 روی stdin (راهِ دوم)؛ وجودِ فایلِ AK.noscp کاری می‌کند scp شکست بخورد؛ هر چیزِ دیگر ← «fake-ps: <فرمان>». (PowerShell ِ واقعیِ همین اسکریپت‌ها را tests/check-windows.ps1 می‌آزماید.)
AK="$1"
SF="$(dirname "$AK")/sftp"          # v2.2: the folder where the agent files of the update tests land (inside the test's own scratch folder)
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
    elif printf '%s' "$script" | grep -q "pc-remote-agent-updated"; then
      # pcrlib.agent_swap_script (pc NAME update-agent / pc-watch): compare the SHA-256 of the file that scp put in place with the one the script expects,
      # play «selfcheck + backup + swap» and keep the new agent in AK.agent so that the test can compare it with what the server renders
      want=$(printf '%s' "$script" | sed -n "s/.*-ne '\([0-9A-Fa-f]\{64\}\)'.*/\1/p" | head -1 | tr a-f A-F)
      ver=$(printf '%s' "$script" | sed -n "s/.*Write-Output 'pc-remote-agent-updated \([0-9.]*\)'.*/\1/p" | head -1)
      f="$SF/C:/ProgramData/PCRemote/agent-new.ps1"
      [ -e "$AK.failswap" ] && { echo "pc-remote-agent-update-failed selfcheck failed (fake: $AK.failswap exists)"; exit 1; }
      have=$(sha256sum "$f" 2>/dev/null | cut -d' ' -f1 | tr a-f A-F)
      if [ -n "$have" ] && [ "$have" = "$want" ]; then
        echo agent-update >> "$AK.fixes"; cp "$f" "$AK.agent"; rm -f "$f"; echo "pc-remote-agent-updated $ver (fake-ps)"
      else
        echo "pc-remote-agent-update-failed SHA-256 does not match: $have"; exit 1
      fi
    elif printf '%s' "$script" | grep -qF 'ReadToEnd()'; then
      # the second way pcrlib.push_agent sends the file: base64 on stdin (when scp does not work)
      d="$SF/C:/ProgramData/PCRemote"; mkdir -p "$d"; base64 -d > "$d/agent-new.ps1"; echo agent-send-stdin >> "$AK.fixes"; echo "pc-remote-agent-sent"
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
  "scp -t "*|"scp -f "*|*" scp -t "*|*" scp -f "*)
    [ -e "$AK.noscp" ] && { echo "scp: this stand-in refuses scp (test of the fallback)" >&2; exit 1; }
    case "$cmd" in *" C:/ProgramData/PCRemote/"*) mkdir -p "$SF/C:/ProgramData/PCRemote"; cd "$SF" ;; *) cd "${PCR_SFTP_DIR:-/tmp}" 2>/dev/null ;; esac     # the agent file (pc update-agent) lands in the scratch folder
    exec $cmd ;;   # the old (non-sftp) scp protocol
  *sftp-server*) mkdir -p "$SF/C:/ProgramData/PCRemote"; cd "${PCR_SFTP_DIR:-$SF}" 2>/dev/null; exec $cmd ;;       # (OpenSSH >= 9 scp talks sftp: a relative C:/... path lands in the scratch folder, absolute paths are unaffected)   # scp/sftp (the controller's «file transfer»): the real sftp-server, in a scratch folder
  "") echo "fake-ps: interactive session" ;;
  *) echo "fake-ps: $cmd" ;;
esac
