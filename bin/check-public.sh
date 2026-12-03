#!/bin/bash
# PC Remote - نگهبانِ مخزنِ عمومی: جلوی ورودِ کلید، فایلِ دعوت، باینری، حالتِ زنده و هر عبارتِ شخصی (ورودِ ویندوز، نامِ کامپیوتر) به گیت را می‌گیرد.
# PC Remote: refuses to let secrets into this PUBLIC repository. Used as the git pre-commit hook (install.sh sets it up);
# also runnable by hand:  bin/check-public.sh   (checks everything that is tracked or staged).
# Forbidden: the live state (invites/, nodes/, ctl/, logs/, out/, invites.json, pcr.local.env), filled-in setup/controller files, any private key
# (also the RustDesk server key id_ed25519 and its database), downloaded binaries (*.exe, *.zip, rustdesk-server/), and a filled-in
# invitation key inside the templates (the templates only hold the placeholder).
# Personal identifiers: if the (untracked, git-ignored) file check-public.deny exists next to this repo's files - one literal term per line,
# case-sensitive: the owner's Windows login, the real computer names ... - no tracked file may contain any of them (rule: no personal data
# in the public repo). The list itself is NOT in git (it would be the very leak it guards against); install it by hand on the server.
cd "$(dirname "$0")/.." || exit 2
M1="-----BEGIN"                      # built from pieces so that this file does not match itself
M2="PRIVATE KEY"
B64="LS0tLS1CRUdJTi""B"              # base64 of "-----BEGIN" (a private key embedded as base64, like the setup file does)
bad=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  case "$f" in
    invites/*|nodes/*|out/*|ctl/*|logs/*|rustdesk-server/*|invites.json|pcr.local.env|*.zip|*.exe|*_key|*_key.pub|id_ed25519|id_ed25519.pub|*.sqlite3|*.sqlite3-*|*.pem|PC-Remote-Setup-*.bat|*/PC-Remote-Setup-*.bat|PC-Remote-Controller-*.bat|*/PC-Remote-Controller-*.bat)
      echo "check-public: NOT ALLOWED in the repository: $f"; bad=1; continue ;;
  esac
  blob=$(git show ":$f" 2>/dev/null) || continue
  if printf '%s' "$blob" | grep -q -E -e "${M1}[A-Z ]*${M2}" -e "${B64}"; then
    echo "check-public: $f contains a private key (or a setup file with an embedded key)"; bad=1
  fi
done < <(git ls-files)
# عبارت‌های شخصیِ فایلِ محلیِ check-public.deny (ورودِ ویندوز، نامِ کامپیوترِ واقعی…) نباید در هیچ فایلِ گیت بیاید
if [ -s check-public.deny ]; then
  # -I: binaries are skipped; -F: the terms are literal; each term is searched in the STAGED/committed content of every tracked file
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    hit=$(git show ":$f" 2>/dev/null | grep -I -n -F -f <(grep -v '^[[:space:]]*$' check-public.deny) | head -1)
    [ -z "$hit" ] || { echo "check-public: $f contains a personal identifier from check-public.deny (line: ${hit%%:*})"; bad=1; }
  done < <(git ls-files)
fi
[ "$bad" = 0 ] || { echo "check-public: refused. Keys and invitation files are handed over privately, never committed."; exit 1; }
exit 0
