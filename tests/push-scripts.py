#!/usr/bin/env python3
"""tests/push-scripts.py OUTDIR - اسکریپت‌های «هل‌دادنِ عامل» (pcrlib.agent_parts_script / agent_part_script / agent_swap_script) و قطعه‌های base64 ِ
agent.ps1 را برای آزمونِ PowerShell ِ واقعی (tests/push-windows.ps1) در پوشهٔ OUTDIR می‌نویسد: agent.ps1، expected.json، status.ps1، part-NNN.ps1 و
part-NNN.txt (متنِ قطعه برای stdin)، swap.ps1. هیچ‌جا به سرور یا کامپیوتری وصل نمی‌شود؛ فقط فایل می‌نویسد."""
import json
import os
import sys

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "bin"))
import pcrlib as L  # noqa: E402


def main(out):
    """فایل‌ها را در پوشهٔ out (ساخته می‌شود) می‌نویسد و شمارهٔ قطعه‌ها را چاپ می‌کند."""
    os.makedirs(out, exist_ok=True)
    data = L.agent_ps1_bytes()
    sha = L.sha256_hex(data)
    tag, chunks = L.agent_chunks(data)

    def w(name, content):
        """یک فایل در out می‌نویسد (متن ⇒ UTF-8 بدونِ BOM؛ اسکریپت‌ها ASCII خالص‌اند)."""
        with open(os.path.join(out, name), "wb") as fh:
            fh.write(content if isinstance(content, bytes) else content.encode("utf-8"))

    w("agent.ps1", data)
    w("expected.json", json.dumps({"sha": sha, "version": L.AGENT_VERSION, "tag": tag, "pieces": len(chunks)}))
    w("status.ps1", L.agent_parts_script(tag))
    for i, c in enumerate(chunks):
        w("part-%03d.ps1" % i, L.agent_part_script(tag, i))
        w("part-%03d.txt" % i, c)
    w("swap.ps1", L.agent_swap_script(sha, L.AGENT_VERSION, tag, len(chunks)))
    print("pieces: %d, agent %d bytes, SHA-256 %s" % (len(chunks), len(data), sha[:16]))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: push-scripts.py OUTDIR")
    main(sys.argv[1])
