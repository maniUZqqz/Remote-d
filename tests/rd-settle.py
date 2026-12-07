#!/usr/bin/env python3
"""tests/rd-settle.py - آزمونِ «مکث و تلاشِ دوباره» در `pc rd` برای همتای ساختگیِ doctor (v2.2.2).

مشکل: `pc rd` شناسهٔ ثابتِ `pcrdoctor` را ثبت می‌کند و بلافاصله می‌پرسد «آنلاین است؟». روی hbbs 1.1.16، بعد از ری‌استارتِ hbbs شناسه‌ای که از پیش در پایگاه هست با «ثبتِ اول»
(RegisterPeer ← RegisterPk) OK می‌شود ولی هنوز آنلاین به حساب نمی‌آید؛ فقط «ثبتِ دوم» آن را آنلاین می‌کند. نتیجه: یک FAIL ِ گذرا («online request {'pcrdoctor': False ...}»)
که با اجرای دوباره می‌رفت. اکنون `rdproto.online_settled` مکث می‌کند، دوباره ثبت می‌کند و دوباره می‌پرسد (تا ۴ بار).

چه می‌سنجد:
  ۱) واحد (بی‌شبکه): ask/reg/sleep ساختگی؛ آنلاین از همان بار اول، بعد از چند بار، هرگز، «nobody-…» که به‌غلط آنلاین است، خطای شبکه، tries=1؛
  ۲) hbbs/hbbr ِ ساختگی روی 127.0.0.1 (UDP + TCP، با همان پروتکلِ RustDesk و همان رفتارِ «ثبتِ اول آنلاین نمی‌کند»): تک‌پرسشِ قدیمی دروغِ FAIL می‌دهد (بازتولیدِ ایراد)، online_settled
     با ۲ تلاش درست می‌شود، و کلِ `rdproto.doctor` هیچ FAIL ندارد و در شرح می‌گوید چند تلاش لازم شد؛ hbbs ِ مرده هنوز FAIL می‌دهد (تلاشِ دوباره شکستِ واقعی را قایم نمی‌کند)؛
  ۳) (اگر باینریِ hbbs هست) hbbs ِ واقعی روی پورتِ آزمایشی: ثبت ← ری‌استارت ← online_settled باید True شود. پورت‌ها/پوشهٔ موقت پس از آزمون برداشته می‌شوند.
اجرا: python3 tests/rd-settle.py [نشانیِ عمومیِ سرور برای بخشِ ۳؛ پیش‌فرض PCR_RD_HOST]؛ خروجی: PASS/FAIL و «RESULT: n passed, m failed»؛ کدِ خروج ۰ = همه درست. هیچ فایلِ زنده‌ای دست نمی‌خورد."""
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
sys.path.insert(0, os.path.join(HERE, "bin"))
import rdproto as R  # noqa: E402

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


# ---------------------------------------------------------------- ۱) واحد (بی‌شبکه) --------------------------------------------
def scripted(answers):
    """یک «ask» ِ ساختگی: به ترتیب پاسخ‌های داده‌شده (هر پاسخ: True/False برای شناسهٔ اصلی) را برمی‌گرداند و تماس‌ها را می‌شمارد. برمی‌گرداند (ask, calls)."""
    calls = []

    def ask(host, port, ids):
        calls.append(ids)
        a = answers[min(len(calls) - 1, len(answers) - 1)]
        if isinstance(a, Exception):
            raise a
        return {ids[0]: a, ids[1]: False}
    return ask, calls


def unit_tests():
    """بخشِ ۱: منطقِ online_settled با تابع‌های ساختگی (بدونِ سوکت و بدونِ خواب)."""
    sleeps, regs = [], []
    sl = lambda s: sleeps.append(s)                      # noqa: E731
    rg = lambda h, p, rid: regs.append(rid)              # noqa: E731
    ask, calls = scripted([True])
    ok, st, n = R.online_settled("h", 1, "pcrdoctor", ask=ask, reg=rg, sleep=sl)
    t("online at once: ok after 1 question, no sleep, no second registration", ok and n == 1 and not sleeps and not regs and len(calls) == 1, (ok, n, sleeps, regs))
    sleeps.clear(); regs.clear()
    ask, calls = scripted([False, False, True])
    ok, st, n = R.online_settled("h", 1, "pcrdoctor", tries=4, gap=0.5, ask=ask, reg=rg, sleep=sl)
    t("online on the 3rd question: ok, 3 attempts", ok and n == 3 and len(calls) == 3, (ok, n))
    t("between the questions it waits (the given gap) and registers the SAME id again", sleeps == [0.5, 0.5] and regs == ["pcrdoctor", "pcrdoctor"], (sleeps, regs))
    sleeps.clear(); regs.clear()
    ask, calls = scripted([False])
    ok, st, n = R.online_settled("h", 1, "pcrdoctor", tries=3, ask=ask, reg=rg, sleep=sl)
    t("never online: still a failure after exactly `tries` questions (a real failure is not hidden)", (not ok) and n == 3 and len(calls) == 3 and st.get("pcrdoctor") is False, (ok, n))
    t("never online: it registered again between the questions only (tries-1 times)", len(regs) == 2 and len(sleeps) == 2, (regs, sleeps))
    sleeps.clear(); regs.clear()

    def ask_bad(host, port, ids):
        return {ids[0]: True, ids[1]: True}              # «nobody-…» به‌غلط آنلاین: پرسش نادرست است ⇒ نباید OK شود
    ok, st, n = R.online_settled("h", 1, "pcrdoctor", tries=2, ask=ask_bad, reg=rg, sleep=sl)
    t("a «nobody-…» id that shows online makes the answer untrustworthy: not ok", (not ok) and n == 2, (ok, n))
    sleeps.clear(); regs.clear()
    ask, calls = scripted([OSError("connection refused")])
    try:
        R.online_settled("h", 1, "pcrdoctor", ask=ask, reg=rg, sleep=sl)
        raised = False
    except OSError:
        raised = True
    t("a network error is raised at once (no retry loop around a dead hbbs)", raised and len(calls) == 1 and not regs, (raised, len(calls)))
    ask, calls = scripted([False])
    ok, st, n = R.online_settled("h", 1, "pcrdoctor", tries=1, ask=ask, reg=rg, sleep=sl)
    t("tries=1: one question, no registration, no sleep", (not ok) and n == 1 and len(calls) == 1 and not regs and not sleeps, (ok, n))


# ---------------------------------------------------------------- ۲) hbbs/hbbr ِ ساختگی ---------------------------------------
class FakeRustDesk(object):
    """یک hbbs + hbbr ِ ساختگی روی 127.0.0.1 با همان پروتکلِ RustDesk که rdproto می‌زند (UDP ثبت، TCP «آنلاین؟» روی پورت-۱، TCP relay).
    `after_restart=True` یعنی hbbs تازه ری‌استارت شده: `pcrdoctor` در «پایگاه» هست ولی در «حافظه» نه؛ ثبتِ اول (RegisterPeer ← RegisterPk) آن را آنلاین نمی‌کند و ثبتِ دوم می‌کند —
    همان رفتاری که روی hbbs ِ واقعی دیده شد. `after_restart=False` یعنی شناسه از نو ساخته می‌شود و با ثبتِ اول آنلاین است. `stats` شمارِ ثبت‌ها و پرسش‌ها را نگه می‌دارد."""

    def __init__(self, after_restart):
        self.after_restart = after_restart
        self.mem = {}                                    # شناسه ← آنلاین؟ (حافظهٔ hbbs)
        self.stats = {"register_peer": 0, "register_pk": 0, "online_request": 0}
        self.alive = True
        self.udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.tcp = None
        self.main_tcp = None                             # TCP ِ پورتِ اصلیِ hbbs (p): فقط باز است (tcp_open ِ doctor)؛ هر اتصال را می‌پذیرد و می‌بندد
        self.relay = socket.socket()
        self.relay.bind(("127.0.0.1", 0)); self.relay.listen(8)
        self.relay_port = self.relay.getsockname()[1]
        # پورتِ UDP = p و TCP ِ «NAT test» = p-1 (مثلِ hbbs): یک جفتِ آزاد پیدا کن
        for _ in range(200):
            self.udp.bind(("127.0.0.1", 0))
            p = self.udp.getsockname()[1]
            tcp = socket.socket()
            main = socket.socket()
            try:
                tcp.bind(("127.0.0.1", p - 1)); tcp.listen(8)
                main.bind(("127.0.0.1", p)); main.listen(8)
                self.tcp = tcp; self.main_tcp = main; self.port = p
                break
            except OSError:
                tcp.close(); main.close(); self.udp.close(); self.udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        if self.tcp is None:
            raise RuntimeError("no free port pair")
        self.udp.settimeout(0.3)
        self.threads = [threading.Thread(target=f, daemon=True) for f in (self.udp_loop, self.tcp_loop, self.relay_loop, self.main_loop)]
        for th in self.threads:
            th.start()

    def udp_loop(self):
        """UDP: RegisterPeer(6) ← RegisterPeerResponse(7){request_pk}؛ RegisterPk(15) ← RegisterPkResponse(16){result=OK}."""
        while self.alive:
            try:
                data, addr = self.udp.recvfrom(4096)
            except socket.timeout:
                continue
            except OSError:
                return
            msg = R.parse(data)
            if R.first(msg, 6) is not None:
                rid = R.first(R.parse(R.first(msg, 6)), 1).decode()
                self.stats["register_peer"] += 1
                if rid in self.mem:
                    self.mem[rid] = True                 # در حافظه هست ⇒ این ثبت آن را آنلاین می‌کند
                    self.udp.sendto(R.f_bytes(7, b""), addr)
                else:
                    self.udp.sendto(R.f_bytes(7, R.f_int(2, 1)), addr)      # در حافظه نیست (تازه، یا پس از ری‌استارت) ⇒ کلید بخواه
            elif R.first(msg, 15) is not None:
                rid = R.first(R.parse(R.first(msg, 15)), 1).decode()
                self.stats["register_pk"] += 1
                self.mem[rid] = (not self.after_restart)          # ایرادِ hbbs: بعد از ری‌استارت، ثبتِ اول آنلاین نمی‌کند
                self.udp.sendto(R.f_bytes(16, R.f_int(1, 0)), addr)

    def tcp_loop(self):
        """TCP روی p-1: OnlineRequest(23) ← OnlineResponse(24){states} (بیتِ i از بالا = i-امین شناسه آنلاین است)."""
        self.tcp.settimeout(0.3)
        while self.alive:
            try:
                c, _ = self.tcp.accept()
            except socket.timeout:
                continue
            except OSError:
                return
            try:
                c.settimeout(2)
                msg = R.parse(R.read_frame(c))
                body = R.first(msg, 23)
                if body is not None:
                    self.stats["online_request"] += 1
                    ids = [v.decode() for f, _, v in R.parse(body) if f == 2]
                    bits = bytearray((len(ids) + 7) // 8)
                    for i, rid in enumerate(ids):
                        if self.mem.get(rid):
                            bits[i // 8] |= 0x80 >> (i % 8)
                    c.sendall(R.frame(R.f_bytes(24, R.f_bytes(1, bytes(bits)))))
            except (OSError, ConnectionError, ValueError):
                pass
            finally:
                c.close()

    def main_loop(self):
        """TCP ِ پورتِ اصلی: فقط اتصال را می‌پذیرد و می‌بندد (برای «tcp 21116 (hbbs)» ِ doctor)."""
        self.main_tcp.settimeout(0.3)
        while self.alive:
            try:
                c, _ = self.main_tcp.accept()
            except socket.timeout:
                continue
            except OSError:
                return
            c.close()

    def relay_loop(self):
        """hbbr ِ ساختگی: دو اتصال با RequestRelay می‌آید؛ بایت‌ها را در دو جهت به هم می‌رساند."""
        self.relay.settimeout(0.3)
        waiting = []
        while self.alive:
            try:
                c, _ = self.relay.accept()
            except socket.timeout:
                continue
            except OSError:
                return
            try:
                c.settimeout(3)
                R.read_frame(c)
            except (OSError, ConnectionError):
                c.close(); continue
            waiting.append(c)
            if len(waiting) == 2:
                a, b = waiting
                waiting = []
                for src, dst in ((a, b), (b, a)):
                    threading.Thread(target=self.pipe, args=(src, dst), daemon=True).start()

    def pipe(self, src, dst):
        """بایت‌های src را به dst می‌فرستد تا یکی ببندد."""
        try:
            src.settimeout(5)
            while self.alive:
                d = src.recv(4096)
                if not d:
                    break
                dst.sendall(d)
        except OSError:
            pass

    def close(self):
        """همه را می‌بندد."""
        self.alive = False
        time.sleep(0.4)
        for s in (self.udp, self.tcp, self.main_tcp, self.relay):
            try:
                s.close()
            except OSError:
                pass


def fake_tests():
    """بخشِ ۲: hbbs ِ ساختگی با رفتارِ «ثبتِ اول آنلاین نمی‌کند» (بعد از ری‌استارت) — ایراد بازتولید و رفع‌شدنش."""
    f = FakeRustDesk(after_restart=True)
    try:
        ok, why, rid = R.register("127.0.0.1", f.port, R.DOCTOR_ID)
        old = R.online("127.0.0.1", f.port, [rid, "nobody-" + rid])
        asked_before = f.stats["online_request"]
        t("[the old behaviour] right after the first registration the peer is NOT online (the flake is reproduced)", ok and old.get(rid) is False, old)
        ok2, st, n = R.online_settled("127.0.0.1", f.port, rid)
        t("online_settled: the same situation now succeeds, on the 2nd question", ok2 and n == 2 and st.get(rid) is True and st.get("nobody-" + rid) is False, (ok2, n, st))
        t("it registered the peer a second time (RegisterPeer) and asked twice", f.stats["register_peer"] == 2 and f.stats["register_pk"] == 1 and f.stats["online_request"] - asked_before == 2, f.stats)
    finally:
        f.close()
    f = FakeRustDesk(after_restart=True)
    try:
        rows = R.doctor("127.0.0.1", f.port, f.relay_port, "")
        by = dict((name.split(" (")[0], (ok, why)) for name, ok, why in rows)
        t("doctor against a just-restarted hbbs: no FAIL row at all", all(ok for _, ok, _ in rows), [(n, w) for n, ok, w in rows if not ok])
        t("doctor: the online row says how many tries it needed", "needed 2 tries" in by.get("online request", (0, ""))[1], by.get("online request"))
        t("doctor: the relay row is OK too (the fake relay forwards both ways)", by.get("relay pairing", (0, ""))[0] is True, by.get("relay pairing"))
        rows2 = R.doctor("127.0.0.1", f.port, f.relay_port, "")
        t("doctor a second time (peer already in memory): OK at the first question, no «needed» note", all(ok for _, ok, _ in rows2) and "needed" not in dict((n, w) for n, ok, w in rows2)["online request"], rows2)
    finally:
        f.close()
    f = FakeRustDesk(after_restart=False)
    try:
        rows = R.doctor("127.0.0.1", f.port, f.relay_port, "")
        t("doctor against a hbbs that counts a fresh peer online at once: all OK, no extra tries", all(ok for _, ok, _ in rows) and "needed" not in dict((n, w) for n, ok, w in rows)["online request"], rows)
    finally:
        f.close()
    # hbbs ِ مرده: بعد از بستن، پرسش خطا می‌دهد و doctor آن را «FAIL» می‌نویسد (تلاشِ دوباره شکستِ واقعی را قایم نمی‌کند)
    f = FakeRustDesk(after_restart=True)
    port, relay = f.port, f.relay_port
    f.close()
    t0 = time.time()
    rows = R.doctor("127.0.0.1", port, relay, "")
    t("doctor against a dead hbbs: the online row and the registration still FAIL", (not dict((n.split(" (")[0], ok) for n, ok, _ in rows)["online request"]) and (not dict((n.split(" (")[0], ok) for n, ok, _ in rows)["udp %d register" % port]), rows)
    t("doctor against a dead hbbs finishes quickly (no long retry loop)", time.time() - t0 < 20, time.time() - t0)


# ---------------------------------------------------------------- ۳) hbbs ِ واقعی روی پورتِ آزمایشی ------------------------------
def free_port_group(host):
    """یک پورتِ p پیدا می‌کند که TCP p-1، p، p+1 (و UDP p) روی همین دستگاه آزاد باشند (برای hbbs: NAT test، اصلی، relay)."""
    for p in range(39516, 39700, 8):
        if not any(R.tcp_open(host, q, timeout=0.5) for q in (p - 1, p, p + 1)):
            try:
                u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                u.bind(("0.0.0.0", p)); u.close()
                return p
            except OSError:
                pass
    return None


def start_hbbs(binary, workdir, port, host):
    """hbbs ِ آزمایشی را در workdir (برای پایگاهِ موقتش) راه می‌اندازد و منتظر می‌ماند پورتِ NAT-test باز شود؛ برمی‌گرداند Popen."""
    pr = subprocess.Popen([binary, "-p", str(port), "-r", "%s:%d" % (host, port + 1), "-k", "_"], cwd=workdir, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(60):
        if R.tcp_open(host, port - 1, timeout=0.5):
            return pr
        time.sleep(0.25)
    pr.kill()
    raise RuntimeError("hbbs did not start")


def real_tests(host):
    """بخشِ ۳: hbbs ِ واقعی (اگر باینری و نشانی هست): ثبت ← ری‌استارت ← online_settled. هر چیزِ ساخته‌شده در پایان برداشته می‌شود."""
    binary = os.environ.get("PCR_HBBS") or os.path.join(HERE, "rustdesk-server", "hbbs")
    if not (host and os.access(binary, os.X_OK)):
        print("SKIP  real hbbs (no executable at %s or no server address given); the fake-server tests above cover the logic" % binary)
        return
    port = free_port_group(host)
    if not port:
        t("a free test port group for a real hbbs exists", False, "ports 39516-39700 busy")
        return
    work = tempfile.mkdtemp(prefix="pcr-rdsettle-")
    procs = []
    try:
        procs.append(start_hbbs(binary, work, port, host))
        ok, why, rid = R.register(host, port, R.DOCTOR_ID)
        t("real hbbs (test port %d): the doctor peer registers" % port, ok, why)
        procs[0].terminate(); procs[0].wait(10)
        procs.append(start_hbbs(binary, work, port, host))               # ری‌استارت: پایگاه می‌ماند، حافظه خالی می‌شود
        ok, why, rid = R.register(host, port, R.DOCTOR_ID)
        once = R.online(host, port, [rid, "nobody-" + rid]).get(rid)
        print("NOTE  real hbbs: the single question right after the first registration after a restart said online=%s (False = the flake this release fixes)" % once)
        good, st, n = R.online_settled(host, port, rid)
        t("real hbbs after a restart: online_settled succeeds (%d question(s))" % n, good and st.get(rid) is True and st.get("nobody-" + rid) is False, (good, st, n))
        procs[-1].terminate(); procs[-1].wait(10)
        procs.append(start_hbbs(binary, work, port, host))
        rows = R.doctor(host, port, port + 1, "")
        online_row = [r for r in rows if r[0] == "online request"][0]
        t("real hbbs right after another restart: the doctor's «online request» row is OK", online_row[1], online_row)
    except Exception as e:                                               # noqa: BLE001 - هر خطای راه‌اندازی یک شکستِ روشن است
        t("real hbbs test ran", False, repr(e))
    finally:
        for pr in procs:
            try:
                pr.terminate(); pr.wait(10)
            except Exception:                                            # noqa: BLE001
                try:
                    pr.kill()
                except Exception:                                        # noqa: BLE001
                    pass
        if os.path.basename(work).startswith("pcr-rdsettle-"):
            shutil.rmtree(work, ignore_errors=True)


def main():
    """هر سه بخش را اجرا می‌کند و «RESULT» را چاپ می‌کند؛ کدِ خروج ۰ = همه درست."""
    host = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("PCR_RD_HOST", "")
    unit_tests()
    fake_tests()
    real_tests(host)
    print("RESULT: %d passed, %d failed" % (PASS, FAIL))
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
