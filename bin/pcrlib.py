#!/usr/bin/env python3
"""pcrlib - تنظیمات و ابزارهای مشترکِ `pc`، `pc-enroll` و `pc-ctl` (PC Remote، نسخهٔ ۲).

اینجا فقط «مشترک‌ها» هست: مسیرها و نام‌ها، خواندن/نوشتنِ امنِ JSON، فهرستِ کامپیوترها (nodes/)، دعوت‌ها (invites.json)،
کنترلرها (ctl/) و کلیدهای آن‌ها در authorized_keys ِ کاربرِ pcctl، اطلاعاتِ سرورِ RustDesk، و ساختنِ گزینه‌های ssh.

همهٔ مقدارها پیش‌فرضِ «سرورِ واقعی» را دارند و با متغیرهای PCR_* عوض می‌شوند. این فقط برای «جعبهٔ آزمایش» است
(tests/sandbox.sh): همان کد، با کاربران و پوشه‌ها و sshd ِ آزمایشی، بدونِ دست زدن به سرورِ زنده.
  PCR_BASE (پوشهٔ مخزن؛ پیش‌فرض والدِ bin)  PCR_PUBLIC_HOST  PCR_SSH_PORT  PCR_USER_TUNNEL/ENROLL/CTL
  PCR_ADMIN  PCR_KNOWN  PCR_HOST_KEY  PCR_RD_DIR  PCR_RD_HOST  PCR_RD_PORT  PCR_RD_RELAY_PORT  PCR_SUDO
هیچ رازی در این فایل نیست؛ رازها (کلیدها، رمزِ RustDesk) فقط در nodes/ و ctl/ می‌مانند (۷۰۰، فقط root).

نسخهٔ «همه‌چیز خودکار» (Remote-d بخشِ ۲) این‌ها را هم دارد: قفلِ فایلِ nodes/ (node_lock/node_patch)، فهرستِ خطاهای فارسی
(catalog)، کلیدِ «کانالِ کامپیوتر» (pc-node: در pcenroll؛ کامپیوتر بعد از نصب با آن گزارش می‌دهد)، تاریخچهٔ IP، ذخیرهٔ گزارش/لاگ
(logs/)، و تشخیصِ مشکل (diagnose) که `pc doctor` و کنترلر از آن استفاده می‌کنند.
"""
import base64
import contextlib
import fcntl
import json
import os
import pwd
import re
import socket
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.realpath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)



def _load_local_env():
    """اگر کنارِ مخزن فایلِ pcr.local.env (خطوطِ PCR_X=Y) هست، مقدارها را «پیش‌فرض» می‌گذارد. برای جعبهٔ آزمایش لازم است چون
    pc-enroll و pc-ctl از راهِ sudo اجرا می‌شوند و sudo محیط را پاک می‌کند. روی سرورِ واقعی این فایل وجود ندارد."""
    try:
        with open(os.path.join(os.path.dirname(HERE), "pcr.local.env"), encoding="utf-8") as fh:
            for ln in fh:
                ln = ln.strip()
                if ln.startswith("PCR_") and "=" in ln:
                    k, v = ln.split("=", 1)
                    os.environ.setdefault(k.strip(), v.strip())
    except OSError:
        pass


_load_local_env()
BASE = os.environ.get("PCR_BASE") or os.path.dirname(HERE)
NODES = os.path.join(BASE, "nodes")
CTL_DIR = os.path.join(BASE, "ctl")
INVITES = os.path.join(BASE, "invites.json")
INVITE_DIR = os.path.join(BASE, "invites")
OUT = os.path.join(BASE, "out")
WINDOWS_DIR = os.path.join(BASE, "windows")
TEMPLATE = os.path.join(WINDOWS_DIR, "PC-Remote-Setup.template.bat")
CTL_TEMPLATE = os.path.join(WINDOWS_DIR, "PC-Remote-Controller.template.bat")
COMMON_PS = os.path.join(WINDOWS_DIR, "pcr-common.ps1")          # کدِ مشترکِ PowerShell ِ هر دو قالب (جای @@COMMON_PS@@)
ERRORS_JSON = os.path.join(WINDOWS_DIR, "errors.json")           # فهرستِ خطاهای فارسی (جای @@ERRORS_JSON@@؛ pc doctor هم می‌خواند)
LOGS = os.path.join(BASE, "logs")                                # گزارش و لاگِ کامپیوترها (۷۰۰، فقط root)

PUBLIC_HOST = os.environ.get("PCR_PUBLIC_HOST", "87.107.160.17")
SSH_PORT = int(os.environ.get("PCR_SSH_PORT", "22"))
TUNNEL_USER = os.environ.get("PCR_USER_TUNNEL", "pcremote")
ENROLL_USER = os.environ.get("PCR_USER_ENROLL", "pcenroll")
CTL_USER = os.environ.get("PCR_USER_CTL", "pcctl")
ENROLL_KEYS = "/var/lib/%s/.ssh/authorized_keys" % ENROLL_USER
TUNNEL_KEYS = "/var/lib/%s/.ssh/authorized_keys" % TUNNEL_USER
CTL_KEYS = "/var/lib/%s/.ssh/authorized_keys" % CTL_USER
KNOWN = os.environ.get("PCR_KNOWN", "/root/.ssh/pc_known_hosts")
ADMIN = os.environ.get("PCR_ADMIN", "/root/.ssh/pc_admin")
HOST_KEY = os.environ.get("PCR_HOST_KEY", "/etc/ssh/ssh_host_ed25519_key.pub")
SUDO = os.environ.get("PCR_SUDO", "sudo -n")
PORT_BASE = int(os.environ.get("PCR_PORT_BASE", "22300"))     # اولین پورتِ تونل منهای ۱ (کامپیوتر اول = 22301)

RD_DIR = os.environ.get("PCR_RD_DIR", "/var/lib/pc-rustdesk")          # پوشهٔ داده‌ٔ hbbs/hbbr (کلید + دیتابیس)
RD_HOST = os.environ.get("PCR_RD_HOST", PUBLIC_HOST)                    # نشانی که به کلاینت‌ها داده می‌شود
RD_PORT = int(os.environ.get("PCR_RD_PORT", "21116"))
RD_RELAY_PORT = int(os.environ.get("PCR_RD_RELAY_PORT", "21117"))
RD_DIRECT_DEFAULT = 21118                                               # پورتِ پیش‌فرضِ «دسترسیِ مستقیمِ IP» در RustDesk


def load_pins():
    """bin/pins.env (KEY=VALUE) ← dict. نسخه‌ها و SHA-256 ِ هر چیزی که از بیرون می‌آید."""
    pins = {}
    try:
        with open(os.path.join(HERE, "pins.env"), encoding="utf-8") as fh:
            for ln in fh:
                ln = ln.strip()
                if ln and not ln.startswith("#") and "=" in ln:
                    k, v = ln.split("=", 1)
                    pins[k.strip()] = v.strip()
    except OSError:
        pass
    return pins


PINS = load_pins()
ZIP_NAME = PINS.get("OPENSSH_ZIP_NAME", "OpenSSH-Win64-v9.8.3.0p2.zip")
ZIP_SHA256 = PINS.get("OPENSSH_ZIP_SHA256", "")
ZIP_PATH = os.path.join(WINDOWS_DIR, ZIP_NAME)
RD_CLIENT_EXE = PINS.get("RD_CLIENT_EXE", "")
RD_CLIENT_SHA256 = PINS.get("RD_CLIENT_SHA256", "")
RD_CLIENT_VERSION = PINS.get("RD_CLIENT_VERSION", "")
RD_CLIENT_PATH = os.path.join(WINDOWS_DIR, RD_CLIENT_EXE) if RD_CLIENT_EXE else ""
OPENSSH_ZIP_URL = PINS.get("OPENSSH_ZIP_URL", "")                      # نشانیِ عمومیِ بستهٔ OpenSSH (کنترلر اگر ssh نداشت از آن می‌گیرد)
AGENT_VERSION = PINS.get("AGENT_VERSION", "2.0.0")                    # نسخهٔ «عاملِ» روی کامپیوتر (agent.ps1)؛ قدیمی‌تر ⇒ PCR-E207
NODE_PREFIX = "node:"                                                 # پیشوندِ هویتِ «کانالِ کامپیوتر» در خطِ authorized_keys ِ pcenroll

KEY_RE = re.compile(r"^(ssh-ed25519) ([A-Za-z0-9+/]{60,100}={0,2})(?: [^\r\n]{0,120})?$")
USER_RE = re.compile(r"^[^\s\"'@/\\:;|&<>`$*?%]{1,40}$")
RD_ID_RE = re.compile(r"^(?:[0-9]{6,12}|[A-Za-z][A-Za-z0-9_-]{5,15})$")
RD_PW_RE = re.compile(r"^[A-Za-z0-9]{8,64}$")
HOST_RE = re.compile(r"^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$")


# ---------------------------------------------------------------- فایل و JSON ----------------------------------------------
def read_json(path, default):
    """JSON را می‌خواند؛ اگر نبود یا خراب بود default."""
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return default


def write_atomic(path, text, mode=0o600, owner=None):
    """متن را «اتمی» می‌نویسد (فایلِ موقت + rename) با مجوز و مالکِ دلخواه. پوشه را اگر نبود می‌سازد.
    اگر نوشتن/تغییرِ مالک/rename در میانه شکست بخورد (یا فرایند با استثنا قطع شود) فایلِ موقت پاک می‌شود و در پوشه نمی‌ماند
    (v2.2: بازمانده‌های `.tmp-*` در /var/lib/pcctl/.ssh دیده شده بود)؛ و استثنا دوباره پرتاب می‌شود."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".tmp-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as fh:
            fh.write(text)
        os.chmod(tmp, mode)
        if owner:
            pw = pwd.getpwnam(owner)
            os.chown(tmp, pw.pw_uid, pw.pw_gid)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.remove(tmp)
        except OSError:
            pass
        raise


def sweep_tmp(directory, older_than=3600):
    """فایل‌های `.tmp-*` ِ بازمانده از یک نوشتنِ قطع‌شده (که `write_atomic` نتوانست پاکشان کند، مثلاً kill -9) را که دست‌کم `older_than`
    ثانیه قدمت دارند از **همین پوشه** (بدونِ زیرپوشه) پاک می‌کند؛ تعدادِ پاک‌شده را می‌دهد. فقط نامِ دقیقِ `.tmp-*` و فقط فایلِ معمولی."""
    gone = 0
    try:
        names = os.listdir(directory)
    except OSError:
        return 0
    cut = time.time() - older_than
    for f in names:
        p = os.path.join(directory, f)
        try:
            if f.startswith(".tmp-") and os.path.isfile(p) and not os.path.islink(p) and os.path.getmtime(p) < cut:
                os.remove(p)
                gone += 1
        except OSError:
            pass
    return gone


def read_lines(path):
    """خطوطِ غیرخالیِ یک فایل (یا فهرستِ خالی)."""
    try:
        with open(path, encoding="utf-8") as fh:
            return [ln for ln in fh.read().splitlines() if ln.strip()]
    except OSError:
        return []


def write_lines(path, lines, owner=None, mode=0o600):
    """فهرستِ خط‌ها را می‌نویسد (با newline پایانی؛ فهرستِ خالی = فایلِ خالی)."""
    write_atomic(path, "\n".join(lines) + ("\n" if lines else ""), mode=mode, owner=owner)


def slug(computer):
    """نامِ کامپیوتر ← شناسهٔ ایمن (حروفِ کوچکِ لاتین/عدد/خط‌تیره)."""
    s = re.sub(r"[^a-z0-9-]+", "-", (computer or "").lower()).strip("-")[:40]
    return s or "pc"


def tunnel_ports_taken(lines):
    """مجموعهٔ پورت‌هایی که خط‌های کلیدِ کاربرِ تونل با `permitlisten` گرفته‌اند — از **هر** خطی، نه فقط کامپیوترهای ثبت‌شده
    (مثلاً تونلِ پشتیبانِ خودِ مالک با برچسبِ `gpu-fallback:…` که هیچ رکوردی در nodes/ ندارد). `lines` = خط‌های authorized_keys ِ کاربرِ تونل."""
    return {int(m) for ln in lines for m in re.findall(r'permitlisten="(?:[^"]*:)?(\d+)"', ln)}


def port_busy(port):
    """True اگر چیزی همین الان روی 127.0.0.1:port گوش می‌دهد (مثلاً نشستِ زندهٔ یک تونل). با bind سنجیده می‌شود: چیزی نمی‌فرستد و نمی‌گیرد."""
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        s.bind(("127.0.0.1", int(port)))
        return False
    except OSError:
        return True
    finally:
        s.close()


def alloc_tunnel_port(lines, node_ports, busy=None):
    """پورتِ تونلِ یک کامپیوترِ تازه: اولین پورتِ بعد از PORT_BASE که نه پورتِ یک کامپیوترِ ثبت‌شده (`node_ports`) باشد، نه پورتِ هیچ خطِ
    کلیدِ دیگرِ کاربرِ تونل (`lines`؛ `tunnel_ports_taken`)، و نه پورتی که الان کسی رویش گوش می‌دهد (`busy`، پیش‌فرض `port_busy`).
    (v2.2: بدونِ این، کامپیوترِ تازه پورتِ تونلِ پشتیبانِ مالک را می‌گرفت و خطِ کلیدِ او را پاک می‌کرد.)"""
    busy = busy or port_busy
    used = {int(p) for p in node_ports if p} | tunnel_ports_taken(lines)
    port = PORT_BASE + 1
    while port in used or busy(port):
        port += 1
        if port > 65000:
            raise RuntimeError("no free tunnel port")
    return port


# ---------------------------------------------------------------- کامپیوترها (nodes/) --------------------------------------
def nodes():
    """همهٔ کامپیوترهای ثبت‌شده (فهرستِ dict، به ترتیبِ نام)."""
    if not os.path.isdir(NODES):
        return []
    return [read_json(os.path.join(NODES, f), {}) for f in sorted(os.listdir(NODES)) if f.endswith(".json")]


def node_load(name):
    """یک کامپیوتر را با نامش برمی‌گرداند یا None."""
    return read_json(os.path.join(NODES, slug(name) + ".json"), None) or None


def node_save(n):
    """ذخیرهٔ یک کامپیوتر در nodes/ (۶۰۰، فقط root)."""
    write_atomic(os.path.join(NODES, n["name"] + ".json"), json.dumps(n, indent=1, ensure_ascii=False))


def now_str():
    """زمانِ حالا به شکلِ «YYYY-MM-DD HH:MM:SS» (ساعتِ سرور)."""
    return time.strftime("%Y-%m-%d %H:%M:%S")


@contextlib.contextmanager
def node_lock():
    """قفلِ انحصاریِ nodes/ (flock) تا pc-enroll (گزارش‌های کامپیوترها) و pc-watch و pc هم‌زمان یک رکورد را نخوانند-ننویسند و
    تغییرِ هم را گم نکنند. فقط برای «خواندن ⇐ تغییر ⇐ ذخیره»ی کوتاه؛ در حینِ قفل هیچ کارِ شبکه‌ای نکنید."""
    os.makedirs(NODES, mode=0o700, exist_ok=True)
    with open(os.path.join(NODES, ".lock"), "a") as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(fh, fcntl.LOCK_UN)


def node_patch(name, fn):
    """رکوردِ کامپیوتر را زیرِ قفل تازه می‌خواند، fn(node) آن را تغییر می‌دهد، ذخیره می‌کند و رکورد را برمی‌گرداند
    (None اگر کامپیوتری به این نام نیست و fn هم آن را نساخته). fn می‌تواند مقدارِ دلخواه برگرداند؛ آن در n["_ret"] نمی‌ماند."""
    with node_lock():
        n = node_load(name)
        if n is None:
            return None
        fn(n)
        node_save(n)
        return n


def record_ip(node, ip):
    """IP ِ عمومیِ دیده‌شدهٔ کامپیوتر را در تاریخچه (node["ip_history"]، حداکثر ۲۰) می‌گذارد.
    برمی‌گرداند True اگر نسبت به IP ِ قبلی عوض شده باشد (برای حالتِ مستقیم با IP ِ عوض‌شونده و برای `pc doctor`)."""
    if not ip:
        return False
    hist = node.setdefault("ip_history", [])
    now = now_str()
    if hist and hist[-1].get("ip") == ip:
        hist[-1]["last"] = now
        return False
    hist.append({"ip": ip, "first": now, "last": now})
    del hist[:-20]
    return len(hist) > 1


def ip_changes(node, days=14):
    """چند IP ِ «متفاوت» در چند روزِ گذشته دیده شده (برای PCR-E206)."""
    cut = time.time() - days * 86400
    seen = set()
    for h in node.get("ip_history") or []:
        try:
            t = time.mktime(time.strptime(h.get("last", ""), "%Y-%m-%d %H:%M:%S"))
        except ValueError:
            continue
        if t >= cut:
            seen.add(h.get("ip"))
    return len(seen)


def banner(host, port, timeout=3):
    """اگر روی host:port یک sshd گوش می‌دهد، بنرش (SSH-2.0-...) وگرنه ''."""
    try:
        with socket.create_connection((host, int(port)), timeout=timeout) as s:
            s.settimeout(timeout)
            data = s.recv(80)
    except OSError:
        return ""
    return data.decode("ascii", "replace").strip() if data.startswith(b"SSH-") else ""


def up(port):
    """آیا تونلِ این پورت (روی 127.0.0.1 ِ سرور) بالاست و پشتش یک sshd جواب می‌دهد؟"""
    return bool(banner("127.0.0.1", port, 3))


def _tunnel_uid():
    """شناسهٔ عددیِ کاربرِ تونل (pcremote؛ در جعبهٔ آزمایش pcrt-tun) یا None اگر نیست."""
    try:
        return pwd.getpwnam(TUNNEL_USER).pw_uid
    except KeyError:
        return None


def _is_tunnel_session(pid):
    """آیا این pid یک نشستِ sshd از **کاربرِ تونل** است؟ (comm با «sshd» شروع شود و uid ِ واقعیِ پردازه همان کاربرِ تونل باشد)
    فقط این‌ها هرگز کشته می‌شوند؛ هیچ پردازهٔ دیگری (حتی اگر روی همان پورت بنشیند) دست نمی‌خورد."""
    try:
        with open("/proc/%d/comm" % pid, encoding="utf-8") as fh:
            comm = fh.read().strip()
        uid = None
        with open("/proc/%d/status" % pid, encoding="utf-8") as fh:
            for ln in fh:
                if ln.startswith("Uid:"):
                    uid = int(ln.split()[1])
                    break
    except (OSError, ValueError):
        return False
    want = _tunnel_uid()
    return comm.startswith("sshd") and want is not None and uid == want


def tunnel_listener_pids(port):
    """pid ِ نشست‌های sshd ِ کاربرِ تونل که روی 127.0.0.1:port «گوش می‌دهند» (یعنی -R ِ یک کامپیوتر را نگه داشته‌اند)؛ فهرستِ مرتب (ممکن است خالی باشد)."""
    r = subprocess.run(["ss", "-ltnpH", "sport = :%d" % int(port)], capture_output=True, text=True)
    return sorted({int(p) for p in re.findall(r"pid=(\d+)", r.stdout) if _is_tunnel_session(int(p))})


def kill_tunnel(port):
    """نشستِ sshd ِ تونلِ همین پورت را (آن که روی 127.0.0.1:port گوش می‌دهد و از کاربرِ تونل است) با SIGTERM می‌بندد؛ تونلِ کامپیوترهای
    دیگر و هر پردازهٔ غیرِ sshd دست نمی‌خورد. تعدادِ نشست‌های بسته‌شده را برمی‌گرداند. کامپیوتر خودش دوباره وصل می‌شود."""
    n = 0
    for pid in tunnel_listener_pids(port):
        try:
            os.kill(pid, 15)
            n += 1
        except OSError:
            pass
    return n


def direct_up(n, timeout=3):
    """آیا مسیرِ مستقیمِ (IP ثابتِ) کامپیوتر الان جواب می‌دهد؟ (n['direct'] = {host, port})"""
    d = n.get("direct") or {}
    return bool(d.get("host") and d.get("port") and banner(d["host"], d["port"], timeout))


def ssh_opts(port, known=None):
    """گزینه‌های مشترکِ ssh از سرور به کامپیوتر: کلیدِ مدیر، فقط کلید، کلیدِ میزبانِ سنجاق‌شده (هرگز accept-new).
    ServerAliveInterval=30 با ServerAliveCountMax=10 (۵ دقیقه): خطِ پرتلفاتِ خانگی (≈۳۵٪ گمشدنِ بسته) نشستِ زنده را به‌خاطرِ چند بستهٔ گم‌شده قطع نکند."""
    return ["-p", str(port), "-i", ADMIN, "-o", "BatchMode=yes", "-o", "ConnectTimeout=15", "-o", "StrictHostKeyChecking=yes",
            "-o", "UserKnownHostsFile=" + (known or KNOWN), "-o", "ServerAliveInterval=30", "-o", "ServerAliveCountMax=10"]


def routes(n):
    """مسیرهای ممکن به یک کامپیوتر، به ترتیبِ اولویت: [(برچسب, host, port)] — اول «مستقیم» (اگر IP ثابت ثبت شده و جواب می‌دهد)
    بعد «تونل». فهرستِ خالی = هیچ‌کدام در دسترس نیست."""
    out = []
    if direct_up(n):
        out.append(("direct", n["direct"]["host"], int(n["direct"]["port"])))
    if up(n["port"]):
        out.append(("tunnel", "127.0.0.1", int(n["port"])))
    return out


def known_host_pattern(host, port):
    """الگوی known_hosts برای host:port (پورتِ غیرِ ۲۲ داخلِ [] می‌آید)."""
    return "%s" % host if int(port) == 22 else "[%s]:%d" % (host, int(port))


def pin_host(host, port, host_key_line):
    """کلیدِ میزبانِ کامپیوتر را برای host:port در pc_known_hosts سنجاق می‌کند (جایگزینِ خطِ قبلیِ همان نشانی)."""
    pat = known_host_pattern(host, port)
    known = [ln for ln in read_lines(KNOWN) if not ln.startswith(pat + " ")]
    known.append("%s %s" % (pat, host_key_line))
    write_lines(KNOWN, known)


def unpin_host(host, port):
    """خطِ سنجاق‌شدهٔ host:port را از pc_known_hosts برمی‌دارد."""
    pat = known_host_pattern(host, port)
    write_lines(KNOWN, [ln for ln in read_lines(KNOWN) if not ln.startswith(pat + " ")])


def ps_encoded(script):
    """یک اسکریپتِ PowerShell ← «powershell -EncodedCommand ...» (UTF-16LE + base64) تا نقل‌قول‌ها در راه خراب نشوند."""
    script = "$ProgressPreference='SilentlyContinue'" + chr(10) + script          # بدونِ خروجیِ CLIXML ِ progress روی ssh
    b = base64.b64encode(script.encode("utf-16-le")).decode("ascii")
    return "powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand " + b


def ssh_run(n, command, timeout=120, via=None, stdin=None):
    """یک فرمان را روی کامپیوتر اجرا می‌کند (مسیرِ اول از routes، یا via=(label,host,port)). stdin (بایت) اگر داده شود به ورودیِ فرمان می‌رود
    (فرستادنِ فایل بی‌نیاز از sftp). برمی‌گرداند (کدِ خروج, خروجی)."""
    r = [via] if via else routes(n)
    if not r:
        return 255, "no route to %s (tunnel down, no reachable direct address)" % n["name"]
    _, host, port = r[0]
    kw = {"input": stdin} if stdin is not None else {"stdin": subprocess.DEVNULL}
    p = subprocess.run(["ssh"] + ssh_opts(port) + ["-l", n["user"], host, command], capture_output=True, timeout=timeout, **kw)
    return p.returncode, (p.stdout + p.stderr).decode("utf-8", "replace")


# ---------------------------------------------------------------- دعوت‌ها ---------------------------------------------------
def invites_alive():
    """دعوت‌های هنوز معتبر {id: {expires, created, kind}}."""
    now = time.time()
    return {k: v for k, v in read_json(INVITES, {}).items() if float(v.get("expires", 0)) > now}


def prune_invites():
    """دعوت‌های منقضی/باطل را از invites.json، از authorized_keys ِ pcenroll، از invites/ و از out/ پاک می‌کند؛ زنده‌ها را برمی‌گرداند."""
    inv = read_json(INVITES, {})
    alive = invites_alive()
    lines = read_lines(ENROLL_KEYS)
    names = {n.get("name") for n in nodes()}
    keep = [ln for ln in lines if any(ln.rstrip().endswith(" pc-invite:%s" % k) for k in alive)
            or any(ln.rstrip().endswith(node_key_marker(nm)) for nm in names if nm)]       # خطِ «کانالِ کامپیوتر» تا وقتی کامپیوتر هست می‌ماند
    if keep != lines:
        write_lines(ENROLL_KEYS, keep, owner=ENROLL_USER)
    if alive != inv:
        write_atomic(INVITES, json.dumps(alive, indent=1))
    for f in os.listdir(INVITE_DIR) if os.path.isdir(INVITE_DIR) else []:
        if f.split(".")[0] not in alive:
            os.remove(os.path.join(INVITE_DIR, f))
    for f in os.listdir(OUT) if os.path.isdir(OUT) else []:
        for prefix in ("PC-Remote-Setup-", "PC-Remote-Controller-"):
            if f.startswith(prefix) and f[len(prefix):].split(".")[0] not in alive:
                os.remove(os.path.join(OUT, f))
    return alive


# ---------------------------------------------------------------- کانالِ کامپیوتر (بعد از نصب) --------------------------------------
def node_key_marker(name):
    """پسوندِ خطِ authorized_keys ِ pcenroll برای «کانالِ» یک کامپیوتر."""
    return " pc-node:%s" % name


def set_node_key(name, key_line):
    """کلیدِ تونلِ کامپیوتر (ssh-ed25519 KEY) را «کانالِ کامپیوتر» هم می‌کند: همان کلید با کاربرِ pcenroll می‌تواند فقط
    `pc-enroll node:NAME` را (گزارشِ سلامت، لاگ، پروب، ثبتِ RustDesk/مستقیم) اجرا کند — بعد از پایانِ مهلتِ دعوت هم.
    خطِ قبلیِ همان کامپیوتر جایگزین می‌شود."""
    algo, body = key_line.split()[:2]
    marker = node_key_marker(name)
    lines = [ln for ln in read_lines(ENROLL_KEYS) if not ln.rstrip().endswith(marker)]
    lines.append('restrict,command="{sudo} {base}/bin/pc-enroll {prefix}{name} \\"${{SSH_ORIGINAL_COMMAND:-none}}\\" \\"${{SSH_CLIENT%% *}}\\"" '
                 '{algo} {body}{marker}'.format(sudo=SUDO, base=BASE, prefix=NODE_PREFIX, name=name, algo=algo, body=body, marker=marker))
    write_lines(ENROLL_KEYS, lines, owner=ENROLL_USER)


def drop_node_key(name):
    """«کانالِ» یک کامپیوتر را برمی‌دارد (pc remove)."""
    marker = node_key_marker(name)
    write_lines(ENROLL_KEYS, [ln for ln in read_lines(ENROLL_KEYS) if not ln.rstrip().endswith(marker)], owner=ENROLL_USER)


# ---------------------------------------------------------------- فهرستِ خطاهای فارسی ----------------------------------------
_CATALOG = None


def catalog():
    """فهرستِ خطاها {کد: ورودی} از windows/errors.json (یک بار خوانده می‌شود)."""
    global _CATALOG
    if _CATALOG is None:
        _CATALOG = {e["code"]: e for e in read_json(ERRORS_JSON, {}).get("errors", [])}
    return _CATALOG


def catalog_entry(code):
    """رونوشتِ ورودیِ یک کد (اگر کد ناشناخته بود: PCR-E090)."""
    cat = catalog()
    return dict(cat.get(code) or cat.get("PCR-E090") or {"code": code, "title": code, "what": "", "cause": "", "todo": "", "severity": "error"})


def classify(text, area="setup"):
    """متنِ خامِ یک خطا ← کدِ شناخته‌شده (اولین ورودیِ هم‌حوزه که یکی از patterns ِ آن در متن بیاید) یا PCR-E090/E190."""
    for e in catalog().values():
        if e.get("area") != area:
            continue
        for pat in e.get("patterns") or []:
            if re.search(pat, text or "", re.I):
                return e["code"]
    return "PCR-E190" if area == "controller" else "PCR-E090"


# ---------------------------------------------------------------- گزارش و لاگِ کامپیوترها (logs/) ---------------------------------
def store_report(owner, kind, data, keep=5):
    """یک گزارش (dict) را در logs/OWNER/KIND-<زمان>.json و KIND-last.json می‌گذارد و فقط `keep` تای آخر را نگه می‌دارد.
    owner = نامِ کامپیوتر یا «_enroll» (کامپیوتری که هنوز ثبت نشده). برمی‌گرداند مسیرِ فایلِ ساخته‌شده."""
    d = os.path.join(LOGS, owner)
    os.makedirs(d, mode=0o700, exist_ok=True)
    text = json.dumps(data, ensure_ascii=False, indent=1)
    path = os.path.join(d, "%s-%s.json" % (kind, time.strftime("%Y%m%d-%H%M%S")))
    n = 0
    while os.path.exists(path):                       # دو گزارش در یک ثانیه
        n += 1
        path = os.path.join(d, "%s-%s-%d.json" % (kind, time.strftime("%Y%m%d-%H%M%S"), n))
    write_atomic(path, text)
    write_atomic(os.path.join(d, kind + "-last.json"), text)
    old = sorted(f for f in os.listdir(d) if f.startswith(kind + "-2"))
    for f in old[:-keep]:
        try:
            os.remove(os.path.join(d, f))
        except OSError:
            pass
    return path


def last_report(owner, kind):
    """آخرین گزارشِ KIND از logs/OWNER (dict) یا None."""
    return read_json(os.path.join(LOGS, owner, kind + "-last.json"), None)


def prune_logs(days=30):
    """گزارش‌های قدیمی‌تر از `days` روز (همه‌جا در logs/) را پاک می‌کند (فایل‌های *-last.json می‌مانند). تعدادِ پاک‌شده را می‌دهد."""
    cut = time.time() - days * 86400
    gone = 0
    for root, _dirs, files in os.walk(LOGS):
        for f in files:
            p = os.path.join(root, f)
            if f.endswith("-last.json"):
                continue
            try:
                if os.path.getmtime(p) < cut:
                    os.remove(p)
                    gone += 1
            except OSError:
                pass
    return gone


# ---------------------------------------------------------------- سلامت و تشخیص ---------------------------------------------
def health_age(n):
    """چند ثانیه از آخرین گزارشِ سلامتِ کامپیوتر گذشته (None اگر هیچ‌وقت گزارش نداده)."""
    at = (n.get("health") or {}).get("at_epoch")
    return None if at is None else max(0, int(time.time() - float(at)))


def health_text(n):
    """یک خطِ کوتاه از سلامتِ کامپیوتر برای `pc list`: «OK (۳ دقیقه پیش)» / «PROBLEM PCR-E023 ...» / «no report yet»."""
    h = n.get("health")
    age = health_age(n)
    if not h or age is None:
        return "no report yet (old setup file? run: pc %s upgrade)" % n.get("name")
    ago = "%d s" % age if age < 120 else "%d min" % (age // 60) if age < 7200 else "%d h" % (age // 3600)
    le = h.get("last_error") or {}
    if h.get("ok", True):
        return "OK (report %s ago, agent %s)" % (ago, h.get("version", "?"))
    return "PROBLEM %s %s (report %s ago)" % (le.get("code", ""), (le.get("message") or "")[:80], ago)


SEV_ORDER = {"error": 0, "warn": 1, "info": 2}


def offline_phrase(n):
    """جملهٔ «چرا/از کی آفلاین است» برای `pc list` و `pc doctor`. «since» در status فقط لحظه‌ای است که نگهبان (pc-watch) برای اولین بار آن را پایین دید؛
    اگر هیچ‌وقت بالا دیده نشده (status.last_up و گزارشِ سلامت نیست) نباید «از آن ساعت آفلاین است» گفت؛ آن‌وقت صریح می‌گوید «هیچ‌وقت آنلاین دیده نشده»."""
    st = n.get("status") or {}
    seen = n.get("last_seen") or "-"
    ip = n.get("last_ip") or "-"
    if st.get("last_up"):
        return "offline since %s (last seen up %s); last contact %s; last address %s" % (st.get("since") or "?", st["last_up"], seen, ip)
    if n.get("health") or n.get("last_seen"):
        return ("never seen online by the watcher (it first looked at %s); last contact with the server %s; last address %s"
                % (st.get("since") or "?", seen, ip))
    return "never seen online since it was registered (the watcher first looked at %s); no contact with the server yet" % (st.get("since") or "?")


def finding(code, detail="", **extra):
    """یک «یافته» برای diagnose: ورودیِ فهرستِ خطا + detail (متنِ واقعیِ این مورد) + هر چیزِ اضافه."""
    e = catalog_entry(code)
    e["detail"] = detail
    e.update(extra)
    return e


def diagnose(n, probe=True):
    """تشخیصِ مشکلِ یک کامپیوتر از روی گزارشِ خودش (health)، حالتِ دیده‌شده توسطِ pc-watch (status) و — اگر probe — پروبِ زنده
    (تونل، مسیرِ مستقیم، RustDesk). برمی‌گرداند فهرستِ یافته‌ها (هر کدام با کد، عنوان، چه شد، علت، چه کنید، remote_fix) به ترتیبِ
    شدت؛ فهرستِ خالی یعنی «همه‌چیز سالم است»."""
    f = []
    h = n.get("health") or {}
    st = n.get("status") or {}
    age = health_age(n)
    reporting = age is not None and age < 900
    tunnel = up(n["port"]) if (probe and n.get("port")) else bool(st.get("tunnel_up"))
    direct = direct_up(n) if (probe and n.get("direct")) else False
    if not (tunnel or direct):
        if reporting:
            f.append(finding("PCR-E202", "the last report came %d s ago, the tunnel is down%s" % (age, (" since " + st["since"]) if st.get("since") and not st.get("tunnel_up") else "")))
        else:
            f.append(finding("PCR-E201", offline_phrase(n)))
    elif (h.get("checks") or {}).get("admin_login", {}).get("ok") is False:
        f.append(finding("PCR-E203", (h["checks"]["admin_login"].get("detail") or "")))
    rd = n.get("rd") or {}
    if not h:
        f.append(finding("PCR-E207", "this computer never sent a health report"))
    if not rd.get("id"):
        if h:
            f.append(finding("PCR-E208", "no RustDesk ID is registered"))
    elif probe:
        online = rd_online([rd["id"]]).get(rd["id"])
        if online is False:
            f.append(finding("PCR-E204", "RustDesk ID %s is not online in hbbs" % rd["id"]))
    if h and h.get("version") and _vkey(h["version"]) < _vkey(AGENT_VERSION):
        au = n.get("agent_update") or {}
        tail = ""
        if au.get("to") == AGENT_VERSION:
            tail = "; last automatic update attempt %s: %s%s (%d failed attempt(s))" % (au.get("at", "?"), "sent" if au.get("ok") else "FAILED",
                                                                                         (" - " + au["msg"]) if au.get("msg") and not au.get("ok") else "", int(au.get("attempts", 0)))
        f.append(finding("PCR-E207", "agent %s, current is %s%s" % (h["version"], AGENT_VERSION, tail)))
    sc = st.get("stuck_cleared_at")
    if sc:
        try:
            if time.time() - time.mktime(time.strptime(sc, "%Y-%m-%d %H:%M:%S")) < 86400:
                f.append(finding("PCR-E210", "a stuck tunnel session was closed by the server at %s (%d time(s) in all); the computer reconnected by itself"
                                 % (sc, int(st.get("stuck_cleared_n", 1)))))
        except ValueError:
            pass
    skew = h.get("clock_skew_s")
    if isinstance(skew, (int, float)) and abs(skew) > 300:
        f.append(finding("PCR-E205", "the clock differs by %d s" % skew))
    if ip_changes(n) >= 3:
        f.append(finding("PCR-E206", "%d different public addresses in the last 14 days" % ip_changes(n)))
    seen = {x["code"] for x in f}
    for name, c in sorted((h.get("checks") or {}).items()):
        code = (c or {}).get("code")
        if c and c.get("ok") is False and code and code not in seen and code in catalog():
            f.append(finding(code, "%s: %s" % (name, c.get("detail", ""))))
            seen.add(code)
    le = h.get("last_error") or {}
    if le.get("code") and le["code"] in catalog() and le["code"] not in seen and (age is None or age < 86400) and not h.get("ok", True):
        f.append(finding("PCR-E209", "%s at %s: %s" % (le["code"], le.get("at", "?"), le.get("message", ""))))
        f.append(finding(le["code"], le.get("message", "")))
    f.sort(key=lambda x: SEV_ORDER.get(x.get("severity"), 1))
    return f


def _vkey(v):
    """«2.0.1» ← (2,0,1) برای مقایسهٔ نسخه (بخشِ غیرعددی صفر حساب می‌شود)."""
    out = []
    for p in str(v).split(".")[:4]:
        m = re.match(r"\d+", p)
        out.append(int(m.group(0)) if m else 0)
    return tuple(out + [0] * (4 - len(out)))


REMOTE_FIXES = {
    "agent-health": ("run the computer's own self-repair now",
                     "$t = Get-ScheduledTask -TaskPath '\\PCRemote\\' -TaskName 'PC Remote health' -ErrorAction SilentlyContinue\n"
                     "if ($t) { Start-ScheduledTask -TaskPath '\\PCRemote\\' -TaskName 'PC Remote health'; Write-Output 'pc-remote-fix-ok the health task was started' }\n"
                     "else { $a = Join-Path $env:ProgramData 'PCRemote\\agent.ps1'\n"
                     "  if (Test-Path -LiteralPath $a) { Start-Process powershell -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File \"' + $a + '\" health silent'); Write-Output 'pc-remote-fix-ok the agent was started' }\n"
                     "  else { Write-Output 'pc-remote-fix-missing no agent on this computer (old setup): run  pc NAME upgrade' } }\n"),
    "restart-rustdesk": ("restart the RustDesk service",
                         "Restart-Service RustDesk -Force -ErrorAction Stop; Write-Output 'pc-remote-fix-ok the RustDesk service was restarted'\n"),
    "resync-time": ("resync the clock",
                    "Start-Service w32time -ErrorAction SilentlyContinue; $o = (& w32tm /resync /force 2>&1 | Out-String).Trim(); Write-Output ('pc-remote-fix-ok ' + $o)\n"),
}


def run_remote_fix(n, fix_id):
    """یک تعمیرِ از راهِ دور را (از REMOTE_FIXES) روی کامپیوتر اجرا می‌کند. برمی‌گرداند (موفق؟, متنِ نتیجه). بدونِ مسیر ⇒ ناموفق."""
    if fix_id not in REMOTE_FIXES:
        return False, "unknown fix"
    label, script = REMOTE_FIXES[fix_id]
    try:
        code, out = ssh_run(n, ps_encoded(script), timeout=90)
    except (subprocess.TimeoutExpired, OSError) as e:
        return False, "%s: %s" % (label, e)
    ok = code == 0 and "pc-remote-fix-ok" in out
    return ok, "%s: %s" % (label, out.strip()[-300:])


# ---------------------------------------------------------------- کنترلرها (ctl/) ------------------------------------------
def controllers():
    """کنترلرهای ثبت‌شده (کامپیوترِ شخصیِ مالک با برنامهٔ PC-Remote-Controller): فهرستِ dict."""
    if not os.path.isdir(CTL_DIR):
        return []
    return [read_json(os.path.join(CTL_DIR, f), {}) for f in sorted(os.listdir(CTL_DIR)) if f.endswith(".json")]


def ctl_pubkey_lines(include_selftest=False):
    """کلیدهای عمومیِ کنترلرها به شکلِ «ssh-ed25519 KEY pc-remote-ctl:ID» برای administrators_authorized_keys ِ کامپیوترها.
    کنترلرهایی که برچسبشان با «selftest-» شروع می‌شود (آزمونِ خودکار) فقط وقتی می‌آیند که include_selftest=True؛ تا یک کلیدِ
    آزمایشی هرگز روی کامپیوترهای واقعی مجاز نشود."""
    out = []
    for c in controllers():
        if c.get("label", "").startswith("selftest-") and not include_selftest:
            continue
        m = KEY_RE.match(c.get("pubkey", ""))
        if m:
            out.append("%s %s pc-remote-ctl:%s" % (m.group(1), m.group(2), c.get("id")))
    return out


IPV4_RE = re.compile(r"^(?:[0-9]{1,3}\.){3}[0-9]{1,3}$")
IPV6_RE = re.compile(r"^[0-9a-fA-F:]{2,45}$")


def valid_ip(ip):
    """آیا `ip` یک نشانیِ IPv4 یا IPv6 ِ «ساده» است؟ (فقط رقم/نقطه/دونقطه؛ هر بخشِ IPv4 ≤ ۲۵۵؛ برای IPv6 دست‌کم یک «:»).
    نشانیِ ctl و کامپیوتر به قاعدهٔ فایروالِ ویندوز و permitopen ِ sshd می‌رسد؛ پس هرچه شکلِ نشانی ندارد رد می‌شود."""
    ip = str(ip or "").strip()
    if IPV4_RE.match(ip):
        return all(0 <= int(x) <= 255 for x in ip.split("."))
    return bool(IPV6_RE.match(ip)) and ip.count(":") >= 2


def permitopen_for(host, port):
    """یک گزینهٔ `permitopen="host:port"` برای authorized_keys (IPv6 داخلِ [] می‌رود؛ نامِ دامنه هم می‌شود)؛ نامعتبر ⇒ ''."""
    host = str(host or "").strip()
    if not 1 <= int(port) <= 65535:
        return ""
    if valid_ip(host):
        return 'permitopen="%s:%d"' % (("[%s]" % host) if ":" in host else host, int(port))
    if HOST_RE.match(host):
        return 'permitopen="%s:%d"' % (host, int(port))
    return ""


def sync_ctl_keys():
    """فایلِ authorized_keys ِ کاربرِ pcctl را از روی ctl/*.json و پورتِ تونلِ کامپیوترها از نو می‌سازد.
    هر کلید: restrict (بدونِ شِل/pty) + فقط port-forwarding به پورت‌های تونلِ کامپیوترها (permitopen) + فرمانِ اجباریِ
    `pc-ctl` (فقط list/ping/doctor/rustdesk-exe). اگر کامپیوتری نباشد یک permitopen ِ بی‌مصرف می‌گذارد تا «همه‌جا» باز نشود.
    برای کامپیوترِ «IP ثابت» نشانیِ مستقیمش (host:port) هم مجاز است: وقتی فایروالِ آن کامپیوتر فقط سرور را می‌پذیرد و رایانهٔ مالک
    نمی‌تواند مستقیم برود، کنترلر از راهِ همین سرور به نشانیِ مستقیم وصل می‌شود (نامِ مستعارِ pcr-NAME-via، بی‌نیاز از تونل).
    نشانیِ مبدأ (${SSH_CLIENT%% *}) هم به pc-ctl داده می‌شود تا آخرین IP ِ کنترلر ثبت شود (برای فایروالِ مسیرِ مستقیم)."""
    ports = [str(n["port"]) for n in nodes() if n.get("port")] or ["1"]
    opens = ['permitopen="127.0.0.1:%s"' % p for p in ports]
    for n in nodes():
        d = n.get("direct") or {}
        if d.get("host") and d.get("port"):
            o = permitopen_for(d["host"], d["port"])
            if o and o not in opens:
                opens.append(o)
    opens = ",".join(opens)
    lines = []
    for c in controllers():
        m = KEY_RE.match(c.get("pubkey", ""))
        if not m:
            continue
        lines.append('restrict,port-forwarding,%s,command="%s %s/bin/pc-ctl %s \\"${SSH_ORIGINAL_COMMAND:-none}\\" \\"${SSH_CLIENT%%%% *}\\"" %s %s pc-ctl:%s'
                     % (opens, SUDO, BASE, c.get("id"), m.group(1), m.group(2), c.get("id")))
    write_lines(CTL_KEYS, lines, owner=CTL_USER)


def direct_allow_ips(max_age_days=30, limit=10, include_selftest=False):
    """نشانی‌های IP ِ «رایانه‌های مالک» (کنترلرها) که اخیراً به سرور وصل شده‌اند (آخرین last_ip ِ هر کنترلرِ ثبت‌شده، تا max_age_days روز پیش،
    حداکثر `limit` تا، تکراری‌ها یک بار). عاملِ هر کامپیوترِ «IP ثابت» از راهِ پاسخِ health این‌ها را به قاعدهٔ فایروالِ مسیرِ مستقیمش
    می‌افزاید تا رایانهٔ مالک بتواند مستقیم وصل شود. کنترلرهای آزمایشی (برچسبِ selftest-) فقط با include_selftest می‌آیند (مثلِ ctl_pubkey_lines)، و نشانیِ نامعتبر هرگز."""
    cut = time.time() - max_age_days * 86400
    out = []
    for c in sorted(controllers(), key=lambda x: x.get("last_seen", ""), reverse=True):
        if c.get("label", "").startswith("selftest-") and not include_selftest:
            continue
        ip = str(c.get("last_ip") or "").strip()
        try:
            seen = time.mktime(time.strptime(c.get("last_seen") or c.get("enrolled_at") or "", "%Y-%m-%d %H:%M:%S"))
        except ValueError:
            seen = 0
        if valid_ip(ip) and seen >= cut and ip not in out:
            out.append(ip)
    return out[:limit]


# ---------------------------------------------------------------- قالب‌ها و «عامل» (به‌روزرسانیِ خودکار، v2.2) ---------------------
def known_hosts_line():
    """خطِ known_hosts ِ خودِ این سرور (برای فایل‌های راه‌اندازی/کنترلر/عامل)."""
    with open(HOST_KEY, encoding="utf-8") as fh:
        hk = fh.read().split()
    return "%s %s %s" % (known_host_pattern(PUBLIC_HOST, SSH_PORT), hk[0], hk[1])


def render_template(kind, enroll_b64, expires_text):
    """قالبِ Setup (kind=pc) یا Controller (kind=ctl) را مثلِ `pc invite` پر می‌کند: کدِ مشترک + فهرستِ خطاها + مقدارهای نصب. کلیدِ دعوت
    (enroll_b64) و متنِ انقضا را از فراخوان می‌گیرد؛ برای «عامل» خالی است. خروجی: متن با CRLF. هیچ فایلی نمی‌نویسد."""
    with open(CTL_TEMPLATE if kind == "ctl" else TEMPLATE, encoding="utf-8") as fh:
        t = fh.read()
    with open(COMMON_PS, encoding="utf-8") as fh:                       # کدِ مشترکِ هر دو قالب (خطاها، لاگ، تلاشِ دوباره، پنجرهٔ فارسی)
        t = t.replace("@@COMMON_PS@@", fh.read())
    with open(ERRORS_JSON, encoding="utf-8") as fh:                     # فهرستِ خطاهای فارسی داخلِ خودِ فایل است (آفلاین هم کار کند)
        t = t.replace("@@ERRORS_JSON@@", json.dumps(json.load(fh), ensure_ascii=False, separators=(",", ":")))
    subs = {"@@HOST@@": PUBLIC_HOST, "@@SSH_PORT@@": str(SSH_PORT), "@@KNOWN_HOSTS@@": known_hosts_line(),
            "@@AGENT_VERSION@@": AGENT_VERSION, "@@OPENSSH_ZIP_URL@@": OPENSSH_ZIP_URL,
            "@@ENROLL_KEY_B64@@": enroll_b64, "@@ZIP_SHA256@@": ZIP_SHA256, "@@RD_HOST@@": RD_HOST,
            "@@RD_PORT@@": str(RD_PORT), "@@RD_RELAY@@": str(RD_RELAY_PORT), "@@RD_KEY@@": rd_key(),
            "@@RD_EXE@@": RD_CLIENT_EXE, "@@RD_SHA256@@": RD_CLIENT_SHA256, "@@RD_VERSION@@": RD_CLIENT_VERSION,
            "@@ENROLL_USER@@": ENROLL_USER, "@@CTL_USER@@": CTL_USER, "@@EXPIRES@@": expires_text}
    for k, v in subs.items():
        t = t.replace(k, v)
    return t.replace("\r\n", "\n").replace("\n", "\r\n")


NO_INVITE_TEXT = "(this copy holds no invitation)"


def setup_bat_bytes():
    """فایلِ PC-Remote-Setup.bat «بدونِ کلیدِ دعوت» (همان که روی دسکتاپِ عمومیِ کامپیوتر برای پنل/تعمیر می‌ماند) به‌صورتِ بایت (UTF-8، CRLF)."""
    return render_template("pc", "", NO_INVITE_TEXT).encode("utf-8")


def agent_ps1_bytes():
    """متنِ دقیقِ فایلِ agent.ps1 که روی کامپیوتر می‌نشیند: همان بخشِ PowerShell ِ Setup (پس از «#<PS1>»)، بدونِ کلیدِ دعوت، با سرآیندِ ورودیِ
    خطِ فرمان، CRLF و **BOM ِ UTF-8** (PowerShell 5.1 بی‌BOM را ANSI می‌خواند). با `Install-Agent` ِ قالبِ Setup بایت‌به‌بایت هم‌خوان است؛
    کامپیوتر نسخهٔ تازه را (SHA-256 + «selfcheck») با همین بایت‌ها می‌سنجد."""
    t = render_template("pc", "", NO_INVITE_TEXT).replace("\r\n", "\n")
    body = t[t.index("#<PS1>") + 6:]
    body = re.sub(r"\$EnrollKeyB64 = '[^']*'", "$EnrollKeyB64 = ''", body)
    header = ("# agent.ps1 - generated by PC-Remote-Setup.bat (PC Remote %s): the self-repair agent. Run by the SYSTEM task \\PCRemote\\PC Remote health.\n"
              "if ($args.Count -gt 0) { $env:PCR_ARGS = ($args -join ' ') }\n$env:PCR_SELF = $PSCommandPath\n") % AGENT_VERSION
    return b"\xef\xbb\xbf" + (header + body).replace("\n", "\r\n").encode("utf-8")


def sha256_hex(data):
    """SHA-256 ِ بایت‌ها به‌صورتِ حروفِ بزرگِ هگز (همان قالبی که Get-FileHash ِ ویندوز می‌دهد)."""
    import hashlib

    return hashlib.sha256(data).hexdigest().upper()


def agent_info():
    """مشخصاتِ نسخهٔ تازهٔ عامل که سرور می‌دهد: {version, sha256, size, setup_sha256}. کامپیوتر با آن تصمیم می‌گیرد به‌روز شود یا نه."""
    a = agent_ps1_bytes()
    return {"version": AGENT_VERSION, "sha256": sha256_hex(a), "size": len(a), "setup_sha256": sha256_hex(setup_bat_bytes())}


AGENT_REMOTE_DIR = "C:/ProgramData/PCRemote"
AGENT_CHUNK = 12000          # حرفِ base64 در هر «قطعه» (≈ ۹ کیلوبایتِ gzip)؛ هر قطعه یک ssh ِ کوتاهِ جدا و تکرارپذیر است
PUSH_BUDGET = 600            # ثانیه: بیشینهٔ زمانِ یک تلاشِ push (یونیتِ pc-agent-update.service مهلتِ ۱۵ دقیقه دارد)


def agent_chunks(data):
    """بایت‌های agent.ps1 ← (برچسب, قطعه‌ها): gzip (با زمانِ صفر، پس همیشه همان بایت‌ها) ← base64 ← تکه‌های AGENT_CHUNK حرفی. «برچسب» ۱۲ حرفِ اولِ
    SHA-256 ِ خودِ فایل است؛ قطعهٔ i روی کامپیوتر agent-part-<برچسب>-NNN.txt می‌شود، پس قطعه‌های یک تلاشِ نیمه‌کاره در تلاشِ بعدی دوباره استفاده
    می‌شوند و قطعهٔ نسخهٔ دیگر هرگز قاطی نمی‌شود. (۲۷۸ کیلوبایتِ agent.ps1 ≈ ۷۶ کیلوبایتِ gzip ≈ ۹ قطعه؛ روی خطِ پرتلفات یک فایلِ بزرگ نمی‌رسید.)"""
    import gzip

    b = base64.b64encode(gzip.compress(data, 9, mtime=0)).decode("ascii")
    return sha256_hex(data)[:12].lower(), [b[i:i + AGENT_CHUNK] for i in range(0, len(b), AGENT_CHUNK)]


def agent_parts_script(tag):
    """اسکریپتِ PowerShell ِ «کدام قطعه‌ها از تلاشِ قبلی روی کامپیوتر مانده»: agent-part-<tag>-*.txt را با اندازه می‌شمارد؛ خروجی
    «pc-remote-parts 000:12000 001:12000 ...» (بدونِ قطعه فقط «pc-remote-parts »). سرور قطعه‌ای را که اندازه‌اش درست است دوباره نمی‌فرستد."""
    return ("$d = Join-Path $env:ProgramData 'PCRemote'\n"
            "$r = @(Get-ChildItem -LiteralPath $d -Filter 'agent-part-%s-*.txt' -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName.Substring($_.BaseName.Length - 3) + ':' + $_.Length })\n"
            "Write-Output ('pc-remote-parts ' + ($r -join ' '))\n" % tag)


def agent_part_script(tag, i):
    """اسکریپتِ PowerShell ِ نوشتنِ قطعهٔ i: متنِ base64 از stdin می‌آید و در agent-part-<tag>-<iii>.txt نوشته می‌شود (هر بار روی همان فایل، پس تکرارش
    بی‌ضرر است). خروجی «pc-remote-agent-part iii طول»؛ سرور طولِ برگشتی را با طولِ قطعه می‌سنجد (stdin ناقص ⇒ طولِ کمتر ⇒ دوباره). فقط حرف‌های base64 نگه داشته می‌شوند: BOM یا CR/LF ِ احتمالیِ stdin ِ کنسول اثری ندارد."""
    return ("$ErrorActionPreference = 'Stop'\n"
            "$t = [Console]::In.ReadToEnd() -replace '[^A-Za-z0-9+/=]', ''\n"
            "[IO.File]::WriteAllText((Join-Path (Join-Path $env:ProgramData 'PCRemote') 'agent-part-%(tag)s-%(i)03d.txt'), $t, [Text.Encoding]::ASCII)\n"
            "Write-Output ('pc-remote-agent-part %(i)03d ' + $t.Length)\n" % {"tag": tag, "i": i})


def agent_swap_script(sha, version, tag="", count=0):
    """اسکریپتِ PowerShell ِ «جایگزینیِ امنِ عامل» (از راهِ ssh، با دسترسیِ مدیر) برای `pc NAME update-agent`. اگر count>0 اول قطعه‌های
    agent-part-<tag>-000..count-1 را به‌ترتیب به‌هم می‌چسباند (base64 ← gunzip) و agent-new.ps1 می‌سازد؛ بعد SHA-256 را می‌سنجد، با `selfcheck` (بدونِ هیچ
    اثرِ جانبی) می‌آزماید که PowerShell ِ همان کامپیوتر آن را می‌خواند، نسخهٔ قبلی را به agent.prev.ps1 پشتیبان می‌کند، جایگزین می‌کند و پیامِ موفقیت را
    **پیش از** شروعِ کارِ سلامت‌سنج می‌نویسد (عاملِ تازه تونل را دوباره می‌سازد و ssh ِ جاری را می‌بندد؛ پیام باید پیش از آن به سرور برسد). هر مرحله شکست
    بخورد agent.ps1 دست‌نخورده می‌ماند و فایلِ جدید و قطعه‌ها پاک می‌شوند. اگر agent.ps1 از قبل همان SHA-256 را دارد (تکرارِ تلاشی که جوابش گم شد) فقط
    «از قبل بود» می‌گوید. خروجی: «pc-remote-agent-updated نسخه» یا «pc-remote-agent-update-failed علت»."""
    pre = ""
    if count:
        pre = ("  $sb = New-Object System.Text.StringBuilder\n"
               "  for ($i = 0; $i -lt %(count)d; $i++) { $p = Join-Path $d ('agent-part-%(tag)s-{0:D3}.txt' -f $i); if (-not (Test-Path -LiteralPath $p)) { throw ('piece ' + $i + ' is missing') }; [void]$sb.Append([IO.File]::ReadAllText($p)) }\n"
               "  $bytes = [Convert]::FromBase64String($sb.ToString())\n"
               "  $ms = New-Object IO.MemoryStream (,$bytes)\n"
               "  $gz = New-Object IO.Compression.GZipStream ($ms, [IO.Compression.CompressionMode]::Decompress)\n"
               "  $o = New-Object IO.MemoryStream; $gz.CopyTo($o); $gz.Dispose()\n"
               "  [IO.File]::WriteAllBytes($new, $o.ToArray())\n")
    s = ("$ErrorActionPreference = 'Stop'\n"
         "$d = Join-Path $env:ProgramData 'PCRemote'\n"
         "$new = Join-Path $d 'agent-new.ps1'; $cur = Join-Path $d 'agent.ps1'\n"
         "$clean = { Get-ChildItem -LiteralPath $d -Filter 'agent-part-*.txt' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue }\n"
         "try {\n"
         "  if ((Test-Path -LiteralPath $cur) -and ((Get-FileHash -LiteralPath $cur -Algorithm SHA256).Hash -eq '%(sha)s')) { & $clean; Write-Output 'pc-remote-agent-updated %(ver)s (it was already in place)'; exit 0 }\n"
         + pre +
         "  if (-not (Test-Path -LiteralPath $new)) { throw 'the new agent file did not arrive' }\n"
         "  $h = (Get-FileHash -LiteralPath $new -Algorithm SHA256).Hash\n"
         "  if ($h -ne '%(sha)s') { throw ('SHA-256 does not match: ' + $h) }\n"
         "  $o = (& (Join-Path $env:SystemRoot 'System32\\WindowsPowerShell\\v1.0\\powershell.exe') -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $new selfcheck 2>&1 | Out-String)\n"
         "  if ($o -notmatch 'PCR-SELFCHECK-OK %(ver)s') { throw ('selfcheck failed: ' + $o.Trim()) }\n"
         "  if (Test-Path -LiteralPath $cur) { Copy-Item -LiteralPath $cur -Destination (Join-Path $d 'agent.prev.ps1') -Force }\n"
         "  Move-Item -LiteralPath $new -Destination $cur -Force\n"
         "  & $clean\n"
         "  Write-Output 'pc-remote-agent-updated %(ver)s'\n"
         "  Start-ScheduledTask -TaskPath '\\PCRemote\\' -TaskName 'PC Remote health' -ErrorAction SilentlyContinue\n"
         "} catch { Remove-Item -LiteralPath $new -Force -ErrorAction SilentlyContinue; & $clean; Write-Output ('pc-remote-agent-update-failed ' + $_.Exception.Message); exit 1 }\n")
    return s % {"sha": sha, "ver": version, "tag": tag, "count": count}


def push_agent(n, timeout=90, budget=None):
    """عاملِ نسخهٔ تازه را از سرور روی کامپیوتر می‌گذارد (برای کامپیوترهایی که عاملِ قدیمی دارند و خودشان نمی‌توانند به‌روز شوند). **v2.2 برای خطِ
    پرتلفات:** فایلِ ۲۷۸ کیلوبایتی یک‌جا نمی‌رفت (سه تلاشِ واقعی با «Broken pipe» شکست خورد)؛ حالا gzip + base64 در قطعه‌های ≈ ۱۲ هزار حرفی (`agent_chunks`)،
    هر قطعه با یک ssh ِ کوتاهِ جدا که تا ۵ بار تکرار می‌شود (قطعه‌ای که سالم رسیده بود دوباره نمی‌رود؛ تلاشِ بعدی هم از همان‌جا ادامه می‌دهد)، بعد یک
    اسکریپت قطعه‌ها را می‌چسباند و `agent_swap_script` عامل را جایگزین می‌کند (۳ تلاش؛ جایگزینیِ تکراری بی‌ضرر است). `timeout` = مهلتِ هر ssh؛ `budget` = بیشینهٔ
    کلِ زمان (پیش‌فرض PUSH_BUDGET). فقط این یک فایل جایگزین می‌شود؛ Setup دوباره اجرا نمی‌شود و تونل/RustDesk/کلیدها دست نمی‌خورند. برمی‌گرداند (موفق؟, متن).
    PCR_PUSH_PAUSE = ثانیه‌های صبر بینِ تکرارها (پیش‌فرض ۶؛ آزمون ۰)."""
    if not routes(n):
        return False, "no route (the tunnel is down)"
    budget = PUSH_BUDGET if budget is None else budget
    pause = float(os.environ.get("PCR_PUSH_PAUSE", "6"))
    data = agent_ps1_bytes()
    sha = sha256_hex(data)
    tag, chunks = agent_chunks(data)
    t0 = time.monotonic()

    def call(script, stdin=None, tries=4, done="", stop="", tmo=None):
        """یک اسکریپت را روی کامپیوتر اجرا می‌کند و تا tries بار (با pause ثانیه صبر) تکرار می‌کند تا `done` در خروجی بیاید (یا `stop` که شکستِ قطعی است)؛
        قطعِ تونل/مهلت/خروجیِ ناقص همه «دوباره». از budget بگذرد دیگر تکرار نمی‌کند. برمی‌گرداند (کد, خروجی)."""
        code, out = 255, ""
        for k in range(tries):
            if time.monotonic() - t0 > budget:
                return 255, out or "out of time (%d s)" % budget
            try:
                code, out = ssh_run(n, ps_encoded(script), timeout=tmo or timeout, stdin=stdin)
            except (subprocess.TimeoutExpired, OSError) as e:
                code, out = 255, "%s" % e
            if (done and done in out) or (stop and stop in out):
                break
            if k < tries - 1 and pause > 0:
                time.sleep(pause)
        return code, out

    have = {}                                                            # قطعه‌هایی که از تلاشِ قبلی روی کامپیوتر مانده: {شماره: اندازه}
    _c, out = call(agent_parts_script(tag), tries=2, done="pc-remote-parts")
    m = re.search(r"pc-remote-parts([^\r\n]*)", out)
    for tok in (m.group(1).split() if m else []):
        try:
            idx, size = tok.split(":")
            have[int(idx)] = int(size)
        except ValueError:
            pass
    sent = skipped = 0
    for i, c in enumerate(chunks):
        if have.get(i) == len(c):
            skipped += 1
            continue
        want = "pc-remote-agent-part %03d %d" % (i, len(c))
        _c, out = call(agent_part_script(tag, i), stdin=c.encode("ascii"), tries=5, done=want)
        if want not in out:
            return False, "could not send the agent (piece %d of %d; %d sent, %d were already there: %s)" % (i + 1, len(chunks), sent, skipped, out.strip()[-160:])
        sent += 1
    _c, out = call(agent_swap_script(sha, AGENT_VERSION, tag, len(chunks)), tries=3, done="pc-remote-agent-updated", stop="pc-remote-agent-update-failed", tmo=max(timeout, 180))
    ok = "pc-remote-agent-updated" in out
    text = out.strip()[-300:]
    return ok, ("%s [%d pieces: %d sent, %d already there]" % (text, len(chunks), sent, skipped)) if ok else text


def record_agent_update(name, ok, text, manual=False):
    """نتیجهٔ آخرین تلاشِ به‌روزرسانیِ عامل را زیرِ قفل در رکوردِ کامپیوتر می‌گذارد: {at, ts, from, to, ok, msg, attempts}. موفقیت ⇒ attempts=0؛ شکست ⇒ +۱
    (pc-watch با فاصله‌های ۳۰ دقیقه، ۲، ۶ ، ۱۲ و ۲۴ ساعت تکرار می‌کند و بعد از ۶ شکست می‌ایستد؛ اجرای دستیِ `pc NAME update-agent` شمارنده را صفر می‌کند)."""
    def put(n):
        """رکوردِ تلاش را در n["agent_update"] می‌نویسد."""
        au = n.get("agent_update") or {}
        same = au.get("to") == AGENT_VERSION
        attempts = 0 if (ok or manual) else int(au.get("attempts", 0)) + 1
        pushes = (int(au.get("pushes", 0)) if same else 0) + (1 if ok else 0)
        n["agent_update"] = {"at": now_str(), "ts": time.time(), "from": (n.get("health") or {}).get("version", ""), "to": AGENT_VERSION,
                             "ok": bool(ok), "msg": (text or "")[:240], "attempts": attempts, "pushes": pushes, "manual": bool(manual)}
    return node_patch(name, put)


UPDATE_GAPS = (0, 1800, 7200, 21600, 43200, 86400)          # ثانیه: فاصلهٔ لازم پیش از تلاشِ بعدی بعد از ۰ تا ۵ شکست؛ بعد از ۶ شکست دیگر خودکار نه


def want_agent_update(n, now=None):
    """آیا pc-watch باید همین حالا عاملِ این کامپیوتر را به‌روز کند؟ شرط‌ها: گزارشِ سلامتِ تازه (≤۱۵ دقیقه) با نسخهٔ **قدیمی‌تر** از نسخهٔ سرور،
    کلیدِ خاموشیِ `out/no-auto-update` (یا PCR_NO_AUTO_UPDATE=1) نباشد، فاصلهٔ لازم از تلاشِ قبلی گذشته باشد، و بعد از ۳ جایگزینیِ «موفق» که نسخه
    عوض نشد یا ۶ شکست دیگر خودکار تلاش نشود. (داشتنِ مسیر را خودِ push می‌سنجد.) برمی‌گرداند (bool, دلیل)."""
    now = now or time.time()
    h = n.get("health") or {}
    cur = h.get("version")
    if not cur:
        return False, "no health report (a version-1 setup has no agent to replace: run  pc NAME upgrade)"
    if _vkey(cur) >= _vkey(AGENT_VERSION):
        return False, "the agent is current"
    if os.path.exists(os.path.join(OUT, "no-auto-update")) or os.environ.get("PCR_NO_AUTO_UPDATE") == "1":
        return False, "automatic updates are switched off (out/no-auto-update)"
    age = health_age(n)
    if age is None or age > 900:
        return False, "the last health report is older than 15 minutes"
    au = n.get("agent_update") or {}
    if au.get("to") == AGENT_VERSION and not au.get("ok"):
        k = int(au.get("attempts", 0))
        if k >= len(UPDATE_GAPS):
            return False, "gave up after %d failed attempts (run  pc %s update-agent  by hand)" % (k, n.get("name"))
        if now - float(au.get("ts", 0)) < UPDATE_GAPS[k]:
            return False, "waiting before the next attempt"
    elif au.get("to") == AGENT_VERSION and au.get("ok"):
        if int(au.get("pushes", 1)) >= 3:
            return False, "the agent was replaced %d times but still reports %s (run  pc %s update-agent  by hand and read its log)" % (au.get("pushes"), cur, n.get("name"))
        if now - float(au.get("ts", 0)) < 1800:
            return False, "updated a moment ago; waiting for the new agent's first report"
    return True, "agent %s is older than %s" % (cur, AGENT_VERSION)


# ---------------------------------------------------------------- RustDesk --------------------------------------------------
def rd_key():
    """کلیدِ عمومیِ سرورِ RustDesk (id_ed25519.pub) یا ''. این همان چیزی است که در فایلِ راه‌اندازی گذاشته می‌شود."""
    try:
        with open(os.path.join(RD_DIR, "id_ed25519.pub"), encoding="utf-8") as fh:
            return fh.read().strip()
    except OSError:
        return ""


def rd_online(ids):
    """{شناسهٔ RustDesk: True/False/None}؛ None یعنی خودِ hbbs جواب نداد (پایین است یا فایروال)."""
    import rdproto

    ids = [i for i in ids if i]
    try:
        return rdproto.online(RD_HOST, RD_PORT, ids)
    except (OSError, ValueError, ConnectionError):
        return {i: None for i in ids}


def server_info():
    """اطلاعاتِ سرور که کامپیوتر/کنترلر لازم دارد (بدونِ راز): نشانی، پورتِ ssh، RustDesk (نشانی/پورت/کلیدِ عمومی)، نسخهٔ کلاینت."""
    return {"host": PUBLIC_HOST, "ssh_port": SSH_PORT, "tunnel_user": TUNNEL_USER, "ctl_user": CTL_USER,
            "rd_host": RD_HOST, "rd_port": RD_PORT, "rd_relay_port": RD_RELAY_PORT, "rd_key": rd_key(),
            "rd_client_exe": RD_CLIENT_EXE, "rd_client_sha256": RD_CLIENT_SHA256, "rd_client_version": RD_CLIENT_VERSION,
            "agent_version": AGENT_VERSION, "server_time": int(time.time())}


def health_view(n):
    """خلاصهٔ بی‌رازِ گزارشِ سلامتِ کامپیوتر برای `pc list --json` و کنترلر: {at, age_s, ok, version, last_error, failed:[کدها]} یا None."""
    h = n.get("health")
    if not h:
        return None
    failed = [(c or {}).get("code") for _k, c in sorted((h.get("checks") or {}).items()) if c and c.get("ok") is False and c.get("code")]
    return {"at": h.get("at"), "age_s": health_age(n), "ok": h.get("ok", True), "version": h.get("version", ""),
            "last_error": h.get("last_error"), "failed": failed, "clock_skew_s": h.get("clock_skew_s")}


def computers_view(with_secrets=False, probe=True):
    """نمای یکجای کامپیوترها برای `pc list --json` و pc-ctl: وضعیتِ تونل، مسیرِ مستقیم، RustDesk (شناسه/آنلاین/رمز فقط اگر
    with_secrets). probe=False یعنی بدونِ شبکه (فقط آنچه ثبت شده)."""
    rows = nodes()
    online = {}
    if probe:
        online = rd_online([(r.get("rd") or {}).get("id") for r in rows])
    out = []
    for n in rows:
        rd = n.get("rd") or {}
        row = {"name": n.get("name"), "user": n.get("user"), "port": n.get("port"), "windows": n.get("windows", ""),
               "computer": n.get("computer", ""), "enrolled_at": n.get("enrolled_at", ""), "host_key": n.get("host_key", ""),
               "last_ip": n.get("last_ip", ""), "last_seen": n.get("last_seen", ""),
               "tunnel": up(n["port"]) if (probe and n.get("port")) else None,
               "direct": None, "rd": None,
               "health": health_view(n), "status": n.get("status"), "ip_changes": ip_changes(n)}
        d = n.get("direct")
        if d:
            row["direct"] = {"host": d.get("host"), "port": d.get("port"), "up": direct_up(n) if probe else None}
        if rd.get("id"):
            row["rd"] = {"id": rd["id"], "online": online.get(rd["id"]), "direct_port": n.get("rd_direct_port"),
                         "version": rd.get("version", ""), "registered_at": rd.get("registered_at", "")}
            if with_secrets:
                row["rd"]["password"] = rd.get("password", "")
        out.append(row)
    return out
