#!/usr/bin/env python3
"""rdproto - یک کلاینتِ کوچکِ پروتکلِ RustDesk (فقط کتابخانهٔ استاندارد) برای «پایش و آزمونِ» سرورِ خودمان.

چه می‌کند (همه با پروتکلِ خودِ RustDesk، همان چیزی که کلاینتِ واقعی به hbbs/hbbr می‌گوید):
  online   HOST[:PORT] ID...      کدام شناسه‌ها همین الان به hbbs وصل‌اند؟ (OnlineRequest روی پورتِ «NAT test» یعنی PORT-1؛ بدونِ کلید)
  register HOST[:PORT] [ID]       یک «دستگاهِ ساختگی» را در hbbs ثبت می‌کند (UDP: RegisterPeer + RegisterPk) و می‌گوید ثبت شد یا نه
  relay    HOST[:PORT] [KEY]      دو اتصال به hbbr می‌زند با یک uuid و می‌سنجد بایت‌ها از هر طرف به طرفِ دیگر می‌رسد
  doctor   HOST [PORT] [RELAY] [KEY]   هر سه را پشتِ هم می‌زند و یک گزارشِ خوانا می‌دهد (کدِ خروج ۰ = همه سالم)
           (v2.2.2) همتای ساختگیِ doctor بعد از ری‌استارتِ hbbs با «مکث + ثبتِ دوباره» (online_settled) آنلاین می‌شود؛ FAIL ِ گذرا نمی‌دهد

چرا لازم است: RustDesk خودش ابزارِ «ببین دستگاه آنلاین است؟» برای خطِ فرمان ندارد؛ `pc list` و آزمونِ سرور به این نیاز دارند.
هیچ چیزی را روی دیسک نمی‌نویسد و هیچ رازی نمی‌خواهد (OnlineRequest بدونِ کلید جواب می‌دهد؛ register/relay فقط برای آزمون‌اند).
نکتهٔ مهم (از سورسِ hbbs 1.1.16): اتصال از 127.0.0.1 به hbbs/hbbr «دستورهای مدیر» (check_cmd) است نه پروتکلِ کلاینت؛
پس همهٔ پروب‌ها باید به نشانیِ عمومیِ سرور بروند (حتی از خودِ سرور؛ hairpin کار می‌کند)، نه 127.0.0.1.
قالبِ پیام‌ها از libs/hbb_common/protos/rendezvous.proto (نسخهٔ سرور 1.1.16) است:
  RendezvousMessage{ register_peer=6, register_peer_response=7, register_pk=15, register_pk_response=16,
                     request_relay=18, online_request=23, online_response=24 }
"""
import hashlib
import os
import socket
import struct
import sys
import time
import uuid as _uuid

DEFAULT_PORT = 21116
DEFAULT_RELAY = 21117
DOCTOR_ID = "pcrdoctor"                       # شناسهٔ ساختگیِ ثابتِ آزمونِ سلامت (doctor)
SETTLE_TRIES = 4                              # (v2.2.2) حداکثرِ دفعاتِ پرسشِ «آنلاین است؟» برای شناسهٔ تازه‌ثبت‌شده
SETTLE_GAP = 0.6                              # (v2.2.2) ثانیه‌ٔ مکث بینِ دو پرسش (و پیش از ثبتِ دوباره)


# ---------------------------------------------------------------- protobuf (فقط آنچه لازم است) ----------------------------
def varint(n):
    """عددِ صحیحِ بدون‌علامت را به صورتِ varint ِ protobuf درمی‌آورد (bytes)."""
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def f_bytes(field, data):
    """یک فیلدِ length-delimited (رشته/بایت/پیامِ تو در تو) با شمارهٔ field."""
    if isinstance(data, str):
        data = data.encode("utf-8")
    return varint((field << 3) | 2) + varint(len(data)) + data


def f_int(field, value):
    """یک فیلدِ varint (عدد/بولی) با شمارهٔ field."""
    return varint(field << 3) + varint(int(value))


def parse(buf):
    """پیامِ protobuf را به فهرستِ (field, wiretype, value) می‌شکند. value برای wiretype 2 بایت است و برای 0 عدد."""
    i, out = 0, []
    while i < len(buf):
        key, i = _read_varint(buf, i)
        field, wt = key >> 3, key & 7
        if wt == 0:
            v, i = _read_varint(buf, i)
        elif wt == 2:
            n, i = _read_varint(buf, i)
            v, i = buf[i:i + n], i + n
        elif wt == 1:
            v, i = buf[i:i + 8], i + 8
        elif wt == 5:
            v, i = buf[i:i + 4], i + 4
        else:
            raise ValueError("unsupported wire type %d" % wt)
        out.append((field, wt, v))
    return out


def _read_varint(buf, i):
    """یک varint ِ protobuf را از buf و از جایگاهِ i می‌خواند؛ برمی‌گرداند (عدد، جایگاهِ بعدی). (کمکیِ parse؛ داده کوتاه باشد IndexError)"""
    shift, n = 0, 0
    while True:
        b = buf[i]
        i += 1
        n |= (b & 0x7F) << shift
        if not b & 0x80:
            return n, i
        shift += 7


def first(msgs, field):
    """مقدارِ اولین فیلدِ شمارهٔ field در خروجیِ parse() یا None."""
    for f, _, v in msgs:
        if f == field:
            return v
    return None


# ---------------------------------------------------------------- قاب‌بندیِ TCP (BytesCodec ِ RustDesk) ----------------------
def frame(payload):
    """هدرِ ۱ تا ۴ بایتیِ RustDesk (دو بیتِ پایینِ بایتِ اول = تعدادِ بایتِ طول منهای ۱؛ طول در ۶ بیتِ بالاتر) + بدنه."""
    n = len(payload)
    if n <= 0x3F:
        head = struct.pack("<B", n << 2)
    elif n <= 0x3FFF:
        head = struct.pack("<H", (n << 2) | 1)
    elif n <= 0x3FFFFF:
        head = struct.pack("<I", (n << 2) | 2)[:3]
    else:
        head = struct.pack("<I", (n << 2) | 3)
    return head + payload


def recv_exact(sock, n):
    """دقیقاً n بایت از سوکت می‌خواند (یا استثنا اگر بسته شد)."""
    data = b""
    while len(data) < n:
        chunk = sock.recv(n - len(data))
        if not chunk:
            raise ConnectionError("connection closed")
        data += chunk
    return data


def read_frame(sock):
    """یک پیامِ قاب‌بندی‌شده را از TCP می‌خواند و بدنه را برمی‌گرداند."""
    b0 = recv_exact(sock, 1)
    extra = b0[0] & 3
    head = b0 + (recv_exact(sock, extra) if extra else b"")
    value = int.from_bytes(head, "little")
    return recv_exact(sock, value >> 2)


def split_hostport(arg, default_port):
    """«host» یا «host:port» ← (host, port)."""
    if ":" in arg:
        h, p = arg.rsplit(":", 1)
        return h, int(p)
    return arg, default_port


# ---------------------------------------------------------------- عملیات -----------------------------------------------------
def online(host, port, ids, timeout=5):
    """OnlineRequest به hbbs: {شناسه: True/False}. port = پورتِ اصلیِ hbbs (21116)؛ پرسش به پورتِ «NAT test» (port-1) می‌رود
    چون hbbs آنجا از غیرِ loopback جواب می‌دهد. «آنلاین» = در ۳۰ ثانیهٔ اخیر ثبت‌نام/نبض داده. خطا ⇒ استثنا."""
    ids = [i for i in ids if i]
    if not ids:
        return {}
    msg = f_bytes(23, f_bytes(1, "pc-remote") + b"".join(f_bytes(2, i) for i in ids))
    with socket.create_connection((host, port - 1), timeout=timeout) as s:
        s.settimeout(timeout)
        s.sendall(frame(msg))
        resp = parse(read_frame(s))
    body = first(resp, 24)
    if body is None:
        raise ValueError("hbbs did not answer with OnlineResponse")
    states = first(parse(body), 1) or b""
    return {rid: bool(i // 8 < len(states) and states[i // 8] & (0x80 >> (i % 8))) for i, rid in enumerate(ids)}


def register(host, port, rid=None, timeout=5):
    """ثبتِ یک دستگاهِ ساختگی با UDP (مثلِ کلاینتِ واقعی): RegisterPeer ← (request_pk) ← RegisterPk.
    برمی‌گرداند (ok, شرح, id). کلیدِ عمومیِ ساختگی ۳۲ بایتِ تصادفی است؛ hbbs آن را فقط ذخیره می‌کند."""
    fixed = rid is not None                          # شناسهٔ داده‌شده ⇒ uuid/کلیدِ ساختگیِ ثابت (ثبتِ دوباره سطرِ تازه نمی‌سازد)
    rid = rid or ("pcrt" + _uuid.uuid4().hex[:8])
    uuid_b = hashlib.md5(rid.encode()).digest() if fixed else os.urandom(16)
    pk_b = hashlib.sha256(rid.encode()).digest() if fixed else os.urandom(32)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(timeout)
    try:
        s.sendto(f_bytes(6, f_bytes(1, rid) + f_int(2, 0)), (host, port))
        r1 = parse(s.recvfrom(4096)[0])
        body = first(r1, 7)
        if body is None:
            return False, "no RegisterPeerResponse (got fields %s)" % [f for f, _, _ in r1], rid
        want_pk = bool(first(parse(body), 2))
        if not want_pk:
            return True, "already registered", rid
        s.sendto(f_bytes(15, f_bytes(1, rid) + f_bytes(2, uuid_b) + f_bytes(3, pk_b)), (host, port))
        r2 = parse(s.recvfrom(4096)[0])
        body = first(r2, 16)
        if body is None:
            return False, "no RegisterPkResponse", rid
        result = first(parse(body), 1) or 0          # 0 = OK
        return result == 0, "RegisterPkResponse result=%d" % result, rid
    except socket.timeout:
        return False, "timeout (UDP %d blocked, or hbbs is down)" % port, rid
    except OSError as e:                             # (v2.2.2) مثلاً «ICMP: پورت بسته» روی ویندوز؛ شکستِ روشن، نه traceback
        return False, "UDP %d: %s" % (port, e), rid
    finally:
        s.close()


def relay_pair(host, port, key="", timeout=8):
    """دو «همتا» با یک uuid به hbbr وصل می‌شوند (RequestRelay)؛ بعد بایت‌ها در دو جهت رد و بدل می‌شود.
    برمی‌گرداند (ok, شرح). با «-k _» کلیدِ درست باید داده شود، وگرنه hbbr قطع می‌کند."""
    u = str(_uuid.uuid4())
    req = frame(f_bytes(18, f_bytes(2, u) + (f_bytes(6, key) if key else b"")))
    a = socket.create_connection((host, port), timeout=timeout)
    b = socket.create_connection((host, port), timeout=timeout)
    try:
        for s in (a, b):
            s.settimeout(timeout)
        a.sendall(req)
        time.sleep(0.3)
        b.sendall(req)
        time.sleep(0.3)
        a.sendall(b"ping-from-A")
        got = recv_exact(b, len(b"ping-from-A"))
        if got != b"ping-from-A":
            return False, "B received %r" % got
        b.sendall(b"pong-from-B")
        got = recv_exact(a, len(b"pong-from-B"))
        return got == b"pong-from-B", "relay paired and forwarded both ways"
    except (OSError, ConnectionError) as e:
        return False, "relay failed: %s" % e
    finally:
        a.close()
        b.close()


def tcp_open(host, port, timeout=4):
    """آیا پورتِ TCP باز است؟"""
    try:
        socket.create_connection((host, port), timeout=timeout).close()
        return True
    except OSError:
        return False


def online_settled(host, port, rid, tries=SETTLE_TRIES, gap=SETTLE_GAP, ask=None, reg=None, sleep=None):
    """(v2.2.2) «آیا شناسهٔ تازه‌ثبت‌شده آنلاین است؟» با «مکث و تلاشِ دوباره» تا یک همتای تازه‌ساخته شکستِ دروغین نشود.
    دلیل (روی hbbs 1.1.16 دیده و بازتولید شد): بعد از ری‌استارتِ hbbs، شناسه‌ای که از پیش در پایگاه هست با «ثبتِ اول» (RegisterPeer ← RegisterPk) OK می‌شود ولی هنوز
    «آنلاین» به حساب نمی‌آید (ممکن است چند ثانیه هم نیاید)؛ با «ثبتِ دومِ» RegisterPeer آنلاین می‌شود (کلاینتِ واقعی هم هر چند ثانیه دوباره ثبت می‌کند). پس اگر
    پاسخ «آنلاین نیست» بود، کمی صبر می‌کنیم، دوباره ثبت می‌کنیم و دوباره می‌پرسیم (تا tries بار). «nobody-<id>» باید همیشه آفلاین بماند (شاهدِ درستیِ پرسش).
    ورودی: نشانی/پورتِ hbbs، شناسه؛ (برای آزمون) ask/reg/sleep جایگزینِ online/register/time.sleep. خروجی: (ok, حالت‌ها، شمارِ پرسش‌ها).
    خطای شبکه در پرسش همان لحظه به فراخوان می‌رسد (شکستِ واقعی است، نه تأخیرِ ثبت). اثرِ جانبی: فقط ثبتِ دوبارهٔ همان شناسهٔ ساختگی."""
    ask = ask or online
    reg = reg or register
    sleep = sleep or time.sleep
    st = {}
    for attempt in range(1, max(1, tries) + 1):
        st = ask(host, port, [rid, "nobody-" + rid])
        if st.get(rid) is True and st.get("nobody-" + rid) is False:
            return True, st, attempt
        if attempt < tries:
            sleep(gap)
            reg(host, port, rid)
    return False, st, max(1, tries)


def doctor(host, port=DEFAULT_PORT, relay=DEFAULT_RELAY, key=""):
    """همهٔ آزمون‌ها پشتِ هم؛ برمی‌گرداند فهرستِ (نام، ok, شرح). NAT-test پورتِ hbbs منهای یک است.
    (v2.2.2) «online request» با online_settled: همتای ساختگیِ تازه‌ثبت‌شده را بعد از ری‌استارتِ hbbs شکست نمی‌شمارد؛ شرح می‌گوید اگر چند تلاش لازم شد."""
    rows = [("tcp %d (NAT test)" % (port - 1), tcp_open(host, port - 1), ""),
            ("tcp %d (hbbs)" % port, tcp_open(host, port), ""),
            ("tcp %d (hbbr relay)" % relay, tcp_open(host, relay), "")]
    ok, why, rid = register(host, port, DOCTOR_ID)           # همیشه همان شناسهٔ ساختگی: `pc rd` پایگاهِ hbbs را پر نمی‌کند
    rows.append(("udp %d register" % port, ok, why))
    try:
        good, st, n = online_settled(host, port, rid)
        rows.append(("online request", good, str(st) + ("" if n == 1 else " (needed %d tries: hbbs counts a fresh peer online only after a second registration)" % n)))
    except (OSError, ValueError, ConnectionError) as e:
        rows.append(("online request", False, str(e)))
    try:
        ok, why = relay_pair(host, relay, key)
    except OSError as e:                             # (v2.2.2) hbbr پایین است ⇒ ردیفِ FAIL، نه traceback (پیش‌تر create_connection بیرونِ try بود)
        ok, why = False, "relay connect failed: %s" % e
    rows.append(("relay pairing", ok, why))
    return rows


def main(argv):
    """خطِ فرمان (توضیحِ بالای فایل)."""
    if len(argv) >= 3 and argv[0] == "online":
        h, p = split_hostport(argv[1], DEFAULT_PORT)
        for rid, st in online(h, p, argv[2:]).items():
            print("%s %s" % (rid, "online" if st else "offline"))
        return 0
    if len(argv) >= 2 and argv[0] == "register":
        h, p = split_hostport(argv[1], DEFAULT_PORT)
        ok, why, rid = register(h, p, argv[2] if len(argv) > 2 else None)
        print("%s %s (%s)" % ("OK" if ok else "FAIL", rid, why))
        return 0 if ok else 1
    if len(argv) >= 2 and argv[0] == "relay":
        h, p = split_hostport(argv[1], DEFAULT_RELAY)
        ok, why = relay_pair(h, p, argv[2] if len(argv) > 2 else "")
        print("%s %s" % ("OK" if ok else "FAIL", why))
        return 0 if ok else 1
    if len(argv) >= 2 and argv[0] == "doctor":
        port = int(argv[2]) if len(argv) > 2 else DEFAULT_PORT
        relay = int(argv[3]) if len(argv) > 3 else DEFAULT_RELAY
        key = argv[4] if len(argv) > 4 else ""
        bad = 0
        for name, ok, why in doctor(argv[1], port, relay, key):
            print("%-4s %-22s %s" % ("OK" if ok else "FAIL", name, why))
            bad += 0 if ok else 1
        return 1 if bad else 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
