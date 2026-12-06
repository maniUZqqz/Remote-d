#!/usr/bin/env python3
"""tests/check-retry.py - آزمونِ «تکرارِ بنر» در `pc-enroll check` (v2.2.1).

مشکل: روی خطِ پرتلفات بنرِ ssh ِ یک تونلِ سالم گاهی دیرتر از ۳ ثانیه می‌رسد. `check` یک‌بار با مهلتِ ۳ ثانیه می‌پرسید و می‌گفت «the tunnel is not up yet»؛ عاملِ ویندوز دو شکستِ
پیاپی را «تونلِ گیرکرده» می‌شمارد و تونلِ سالم را دوباره راه می‌انداخت. اکنون `check` (مثلِ pc-watch) یک بار با مهلتِ ۸ ثانیه دوباره می‌پرسد (`pcrlib.banner_patient`).
این آزمون یک «تونلِ» ساختگی روی 127.0.0.1 می‌سازد (سوکتی که پس از چند ثانیه بنرِ ssh می‌فرستد) و تابعِ واقعیِ `check` را اجرا می‌کند (ssh و رکوردِ کامپیوتر ساختگی‌اند؛ هیچ
فایلِ زنده‌ای خوانده یا نوشته نمی‌شود). خروجی: خط‌های PASS/FAIL و «RESULT: n passed, m failed»؛ کدِ خروج ۰ = همه درست. اجرا: python3 tests/check-retry.py (حدودِ ۳۰ ثانیه)."""
import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
import socket
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
sys.path.insert(0, os.path.join(HERE, "bin"))
import pcrlib as L  # noqa: E402

PASS = FAIL = 0


def t(name, cond, info=""):
    """یک بررسی: نتیجه را چاپ و می‌شمارد."""
    global PASS, FAIL
    if cond:
        print("PASS  " + name)
        PASS += 1
    else:
        print("FAIL  %s  %s" % (name, info))
        FAIL += 1


def load_enroll():
    """bin/pc-enroll (اسکریپتِ بی‌پسوند) را به‌صورتِ ماژول بار می‌کند؛ main() فقط زیرِ __main__ اجرا می‌شود."""
    path = os.path.join(HERE, "bin", "pc-enroll")
    loader = importlib.machinery.SourceFileLoader("pcenroll_under_test", path)
    spec = importlib.util.spec_from_loader("pcenroll_under_test", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class FakeTunnel(object):
    """یک «تونل»ی ساختگی: روی 127.0.0.1 گوش می‌دهد؛ هر اتصال را در یک نخِ جدا می‌پذیرد و بعد از `delay` ثانیه بنرِ ssh را می‌فرستد (None = هرگز نمی‌فرستد، فقط نگه می‌دارد)."""

    def __init__(self, delay):
        self.delay = delay
        self.sock = socket.socket()
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen(8)
        self.port = self.sock.getsockname()[1]
        self.alive = True
        self.thread = threading.Thread(target=self.loop, daemon=True)
        self.thread.start()

    def loop(self):
        """اتصال‌ها را می‌پذیرد و هرکدام را به handle می‌سپارد."""
        while self.alive:
            try:
                c, _ = self.sock.accept()
            except OSError:
                return
            threading.Thread(target=self.handle, args=(c,), daemon=True).start()

    def handle(self, c):
        """بعد از delay بنر را می‌فرستد (یا اگر delay=None نگه می‌دارد)؛ اگر مشتری رفته باشد بی‌صدا تمام می‌شود."""
        try:
            if self.delay is None:
                time.sleep(30)
            else:
                time.sleep(self.delay)
                c.sendall(b"SSH-2.0-OpenSSH_fake\r\n")
                time.sleep(1)
        except OSError:
            pass
        finally:
            c.close()

    def close(self):
        """سوکتِ شنونده را می‌بندد."""
        self.alive = False
        self.sock.close()


def run_check(mod, port):
    """تابعِ واقعیِ `check` را با رکوردِ ساختگیِ یک کامپیوتر روی این پورت اجرا می‌کند؛ ssh ِ واقعی صدا زده نمی‌شود (جای آن پاسخِ «ورود موفق»).
    برمی‌گرداند (پاسخِ JSON، ثانیه‌ها، آیا به مرحلهٔ ssh رسید)."""
    node = {"name": "fake-pc", "port": port, "user": "u"}
    reached = {"ssh": False}

    def fake_run(*a, **k):
        reached["ssh"] = True
        return subprocess.CompletedProcess(a[0], 0, stdout=b"pc-remote-ok\n", stderr=b"")
    saved = (L.node_load, L.node_patch, L.ssh_opts, subprocess.run, mod.stdin_json, mod.touch)
    L.node_load = lambda name: dict(node)
    L.node_patch = lambda name, fn: fn(dict(node))
    L.ssh_opts = lambda port_: []
    subprocess.run = fake_run
    mod.stdin_json = lambda *a, **k: {"name": "fake-pc"}
    mod.touch = lambda n, ip: None
    out = io.StringIO()
    t0 = time.time()
    try:
        with contextlib.redirect_stdout(out):
            try:
                mod.check("127.0.0.1")
            except SystemExit:
                pass
    finally:
        L.node_load, L.node_patch, L.ssh_opts, subprocess.run, mod.stdin_json, mod.touch = saved
    took = time.time() - t0
    try:
        data = json.loads(out.getvalue().strip().splitlines()[-1])
    except (ValueError, IndexError):
        data = {"raw": out.getvalue()}
    return data, took, reached["ssh"]


def main():
    """چهار حالت: بنرِ فوری، بنرِ دیرکرده (بین ۳ و ۸ ثانیه)، هیچ‌کس گوش نمی‌دهد، و گوش می‌دهد ولی هیچ‌وقت بنر نمی‌دهد."""
    mod = load_enroll()

    s = FakeTunnel(0)
    data, took, ssh = run_check(mod, s.port)
    s.close()
    t("a healthy tunnel with an instant banner: ok, one quick look", data.get("ok") is True and ssh and took < 2.5, "%s %.1fs" % (data, took))

    s = FakeTunnel(5)
    old = L.banner("127.0.0.1", s.port, 3)
    t("the premise: a banner that needs 5 s is NOT seen by the old single 3 s look", old == "", repr(old))
    data, took, ssh = run_check(mod, s.port)
    s.close()
    t("a lossy line (banner after 5 s): check waits once more (8 s) and does NOT say «not up yet»", data.get("ok") is True and ssh, "%s %.1fs" % (data, took))
    t("...within about 3 + 5 seconds, not more", 7.0 <= took <= 10.5, "%.1fs" % took)

    free = socket.socket()
    free.bind(("127.0.0.1", 0))
    port = free.getsockname()[1]
    free.close()
    data, took, ssh = run_check(mod, port)
    t("nothing listens (the tunnel is really down): «the tunnel is not up yet», quickly, ssh is not tried", data.get("ok") is False and "not up yet" in data.get("message", "") and not ssh and took < 2.5, "%s %.1fs" % (data, took))

    s = FakeTunnel(None)
    data, took, ssh = run_check(mod, s.port)
    s.close()
    t("a socket that listens but never speaks: still «not up yet» (after the 3 s + 8 s looks)", data.get("ok") is False and "not up yet" in data.get("message", "") and not ssh and 10.0 <= took <= 14.0, "%s %.1fs" % (data, took))

    t("pcrlib.banner_patient: first look short, second long", L.banner_patient.__defaults__ == (3, 8), str(L.banner_patient.__defaults__))
    print("RESULT: %d passed, %d failed" % (PASS, FAIL))
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
