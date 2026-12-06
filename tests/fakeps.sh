#!/bin/bash
# tests/fakeps.sh - «PowerShell ِ ساختگی» برای آزمون: فرمانِ اجباریِ sshd ِ stand-in (یک sshd ِ لینوکسی که نقشِ کامپیوترِ ویندوزی را بازی می‌کند).
# آرگومان ۱: فایلِ authorized_keys ِ همان stand-in (اثرِ «sync-keys» روی آن اعمال می‌شود، مثلِ administrators_authorized_keys ِ ویندوز).
# رفتار: «Write-Output pc-remote-ok» ← pc-remote-ok ؛ -EncodedCommand ِ همگام‌سازیِ کلیدها ← خطوطِ pc-remote-ctl را در فایل عوض می‌کند و
# «pc-remote-sync-ok N» می‌گوید؛ یکی از سه «تعمیرِ از راهِ دور» (pcrlib.REMOTE_FIXES: agent-health, restart-rustdesk, resync-time) ← «pc-remote-fix-ok ...» و نامِ تعمیر در
# فایلِ AK.fixes (تا آزمون ببیند کدام اجرا شد)؛ v2.2: «جایگزینیِ عامل» (pcrlib.agent_swap_script؛ فایلِ scp‌شده با SHA-256 سنجیده و در AK.agent نگه داشته می‌شود) و
# قطعه‌های gzip+base64 (pcrlib.agent_parts_script / agent_part_script: وضعیتِ قطعه‌ها و نوشتنِ یک قطعه از stdin؛ swap آن‌ها را می‌چسباند، gunzip می‌کند و SHA-256 را می‌سنجد)؛ فایلِ AK.drop (عدد) = همان‌قدر فرمانِ بعدیِ push قطع می‌شود (خطِ پرتلفات)؛ وجودِ فایلِ AK.noscp کاری می‌کند scp شکست بخورد؛ هر چیزِ دیگر ← «fake-ps: <فرمان>». (PowerShell ِ واقعیِ همین اسکریپت‌ها را tests/check-windows.ps1 می‌آزماید.)
AK="$1"
SF="$(dirname "$AK")/sftp"          # v2.2: the folder where the agent files of the update tests land (inside the test's own scratch folder)
cmd="${SSH_ORIGINAL_COMMAND:-}"
# v2.2: the test file $AK.drop holds a number K: the next K remote calls of the agent push (status / piece / swap) are dropped (exit 255 = the line broke); for the lossy-line tests
maybe_drop() { if [ -s "$AK.drop" ]; then k=$(cat "$AK.drop"); if [ "$k" -gt 0 ] 2>/dev/null; then echo $((k - 1)) > "$AK.drop"; echo "fake-ps: connection dropped" >&2; exit 255; fi; fi; }
case "$cmd" in
  *-EncodedCommand*)
    script=$(printf '%s' "${cmd##*-EncodedCommand }" | base64 -d | iconv -f UTF-16LE -t UTF-8)
    if printf '%s' "$script" | grep -q 'pc-remote-ctl'; then
      grep -v 'pc-remote-ctl' "$AK" > "$AK.new" || true
      new=$(printf '%s\n' "$script" | sed -n "s/^\$new = @(\(.*\))\$/\1/p" | tr ',' '\n' | sed "s/^'//; s/'\$//" | grep -v '^$' || true)
      [ -n "$new" ] && printf '%s\n' "$new" >> "$AK.new"
      mv "$AK.new" "$AK"
      echo "pc-remote-sync-ok $(printf '%s' "$new" | grep -c . || true)"
    elif printf '%s' "$script" | grep -q 'pc-remote-parts'; then
      # pcrlib.agent_parts_script (push_agent, v2.2): which pieces of the agent (agent-part-<tag>-NNN.txt) are already on the computer, with their sizes
      maybe_drop
      d="$SF/C:/ProgramData/PCRemote"; tag=$(printf '%s' "$script" | sed -n "s/.*agent-part-\([0-9a-f]*\)-\*\.txt.*/\1/p" | head -1); r=""
      for f in "$d"/agent-part-"$tag"-*.txt; do [ -e "$f" ] && r="$r $(basename "$f" .txt | sed 's/.*-//'):$(stat -c %s "$f")"; done
      echo "pc-remote-parts ${r# }"
    elif printf '%s' "$script" | grep -q 'pc-remote-agent-part '; then
      # pcrlib.agent_part_script: one piece (base64 text) arrives on stdin and is written to agent-part-<tag>-<NNN>.txt (only the base64 characters are kept, like the real script)
      maybe_drop
      pn=$(printf '%s' "$script" | sed -n "s/.*'\(agent-part-[0-9a-f]*-[0-9]*\.txt\)'.*/\1/p" | head -1); idx=$(printf '%s' "$pn" | sed 's/.*-\([0-9]*\)\.txt/\1/')
      d="$SF/C:/ProgramData/PCRemote"; mkdir -p "$d"; t=$(tr -dc 'A-Za-z0-9+/='); printf '%s' "$t" > "$d/$pn"; echo agent-part >> "$AK.fixes"; echo "pc-remote-agent-part $idx ${#t}"
    elif printf '%s' "$script" | grep -q "pc-remote-agent-updated"; then
      # pcrlib.agent_swap_script (pc NAME update-agent / pc-watch): put the pieces together (base64 -> gunzip, like the PowerShell of the real swap), compare the SHA-256 with the one
      # the script expects, play «selfcheck + backup + swap» and keep the new agent in AK.agent so that the test can compare it with what the server renders
      maybe_drop
      want=$(printf '%s' "$script" | sed -n "s/.*-ne '\([0-9A-Fa-f]\{64\}\)'.*/\1/p" | head -1 | tr a-f A-F)
      ver=$(printf '%s' "$script" | sed -n "s/.*Write-Output 'pc-remote-agent-updated \([0-9.]*\)'.*/\1/p" | head -1)
      d="$SF/C:/ProgramData/PCRemote"; f="$d/agent-new.ps1"
      [ -e "$AK.failswap" ] && { rm -f "$d"/agent-part-*.txt; echo "pc-remote-agent-update-failed selfcheck failed (fake: $AK.failswap exists)"; exit 1; }
      cnt=$(printf '%s' "$script" | sed -n 's/.*\$i -lt \([0-9][0-9]*\);.*/\1/p' | head -1)
      tag=$(printf '%s' "$script" | sed -n "s/.*'agent-part-\([0-9a-f]*\)-{0:D3}\.txt'.*/\1/p" | head -1)
      if [ -n "$cnt" ]; then
        for i in $(seq 0 $((cnt - 1))); do
          p=$(printf '%s/agent-part-%s-%03d.txt' "$d" "$tag" "$i")
          [ -e "$p" ] || { rm -f "$d"/agent-part-*.txt; echo "pc-remote-agent-update-failed piece $i is missing"; exit 1; }
          cat "$p"
        done | base64 -d 2>/dev/null | gunzip > "$f" 2>/dev/null
      fi
      have=$(sha256sum "$f" 2>/dev/null | cut -d' ' -f1 | tr a-f A-F)
      rm -f "$d"/agent-part-*.txt
      if [ -n "$have" ] && [ "$have" = "$want" ]; then
        echo agent-update >> "$AK.fixes"; cp "$f" "$AK.agent"; rm -f "$f"; echo "pc-remote-agent-updated $ver (fake-ps)"
      else
        rm -f "$f"; echo "pc-remote-agent-update-failed SHA-256 does not match: $have"; exit 1
      fi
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
