# فهرستِ فایل‌های PC Remote (Remote-d)

هر فایل یک توضیحِ فارسیِ بالای خودش دارد. معماری: `docs/ARCHITECTURE-fa.md`.

## ریشه

| فایل | کار |
|---|---|
| `README.md` | معرفی و راهنمای فارسی + English: نصب، فایل‌ها، ویندوز، کنترلر، فرمان‌ها، آزمون‌ها، برداشتن، امنیت |
| `install.sh` | نصبِ تکرارپذیرِ سمتِ سرور: کاربران (pcremote/pcenroll/pcctl/pcrd)، sshd drop-in، sudoers، کلیدِ مدیر، بسته‌های ویندوز (OpenSSH + RustDesk با SHA-256)، سرورِ RustDesk (یونیت‌های systemd)، ufw، زمان‌سنجِ آزمونِ زنده، قلابِ pre-commit. با `PCR_*` در «جعبهٔ آزمایش» اجرا می‌شود |
| `selftest.sh` | آزمونِ سرتاسریِ سمتِ سرور با «کامپیوترِ ساختگی» و «کنترلرِ ساختگی» (۶۷ بررسی؛ شناسهٔ RustDesk ِ ساختگی با حلقهٔ نبض آنلاین می‌ماند) |
| `.gitignore` | وضعیتِ زنده، کلیدها، رمزها، باینری‌ها و فایل‌های پرشدهٔ دعوت هرگز در گیت نمی‌روند |

## `bin/` (روی سرور)

| فایل | کار |
|---|---|
| `bin/pc` | دستورِ مدیر: list / invite / invite-ctl / revoke / `NAME` (ssh) / run / put / get / gui / rdp / upgrade / add-direct / del-direct / sync-keys / ctl / ctl-remove / rd / remove |
| `bin/pc-enroll` | فرمانِ اجباریِ `pcenroll`: enroll / check / openssh-zip / rustdesk-exe / gui / direct (کامپیوتر) و enroll-ctl (کنترلر) |
| `bin/pc-ctl` | فرمانِ اجباریِ `pcctl`: فقط list / ping / rustdesk-exe |
| `bin/pcrlib.py` | مشترک‌ها: مسیرها و `PCR_*`، JSON/فایلِ اتمی، nodes/ctl/invites، مسیرهای اتصال (مستقیم/تونل)، سنجاق کردنِ کلیدِ میزبان، کلیدهای کنترلر در `pcctl`، اطلاعاتِ RustDesk، نمای `computers_view` |
| `bin/rdproto.py` | کلاینتِ کوچکِ پروتکلِ RustDesk (فقط کتابخانهٔ استاندارد): online / register / relay / doctor — برای `pc list`، `pc rd` و آزمون‌ها |
| `bin/pins.env` | نسخه + نشانی + SHA-256 ِ هر چیزِ بیرونی (OpenSSH ِ ویندوز، سرورِ RustDesk، کلاینتِ RustDesk) |
| `bin/check-public.sh` | قلابِ pre-commit: کلید، دعوت، باینری یا حالتِ زنده در گیتِ عمومی ممنوع؛ و هر عبارتِ فایلِ محلیِ `check-public.deny` (ورودِ ویندوز، نامِ کامپیوترهای واقعی؛ بیرون از گیت) |
| `bin/live-test.sh` | آزمونِ زندهٔ دو ماشینه روی یک کامپیوترِ واقعی (تونل، PowerShell، فایل، کنترلرِ موقت، RustDesk، مستقیم، RDP، `pc rd`) |
| `bin/live-test-watch.sh` | نگهبان: وقتی تونلِ هدف (`out/live-test.target`) بالا آمد، `live-test.sh` را تا یک بارِ «کامل» اجرا می‌کند (حداکثر ۳ شکست)؛ اجرای «ناقص» (کد ۳: RustDesk نیست) تک‌نوبتی را مصرف نمی‌کند |

## `systemd/` (قالب‌ها؛ `install.sh` جاگذارهای `@@…@@` را پر می‌کند)

| فایل | کار |
|---|---|
| `systemd/pc-hbbs.service` | سرورِ شناسهٔ RustDesk (hbbs): `-k _`، کم‌حافظه، سخت‌شده |
| `systemd/pc-hbbr.service` | رلیِ RustDesk (hbbr) |
| `systemd/pc-live-test.service` | اجرای یک‌بارهٔ نگهبانِ آزمونِ زنده |
| `systemd/pc-live-test.timer` | هر ۲ دقیقه نگهبان را می‌زند |

## `windows/` (قالب‌ها؛ فایل‌های پرشده فقط در `out/` می‌مانند)

| فایل | کار |
|---|---|
| `windows/PC-Remote-Setup.template.bat` | فایلِ راه‌اندازیِ کامپیوتر: `.bat` + PowerShell. OpenSSH، تونل، RustDesk، IP ثابت، پنجرهٔ کنترل، راهنمای HTML، `dryrun`، `remove` |
| `windows/PC-Remote-Controller.template.bat` | کنترلرِ رایانهٔ مالک: پنجرهٔ WinForms (فارسی، تیره) + حالت‌های `list/screen/run/put/get/selftest/dryrun/shot` |
| `windows/*.zip`، `windows/*.exe` | بسته‌های دانلودیِ سنجاق‌شده (در گیت نیستند) |

## `tests/`

| فایل | کار |
|---|---|
| `tests/sandbox.sh` | جعبهٔ آزمایشِ یک‌بارمصرف (up / test / down / all) بدونِ دست زدن به سرورِ زنده |
| `tests/standin.sh` | یک کامپیوترِ ساختگیِ «demo-pc» و فایلِ کنترلر داخلِ جعبه، برای آزمونِ برنامهٔ ویندوزی از رایانهٔ دفتر (پورتِ sshd ِ ساختگی با `PCR_STANDIN_PORT` عوض می‌شود؛ اگر پورت گرفته باشد خطا می‌دهد؛ `down` همهٔ فایل‌هایش را برمی‌دارد) |
| `tests/fakeps.sh` | «PowerShell ِ ساختگی» برای sshd ِ ساختگی (فرمان‌ها، همگام‌سازیِ کلیدها، scp/sftp) |
| `tests/check-windows.ps1` | تجزیهٔ PowerShell ِ هر دو قالب و پرکردنِ جاگذارها (بی‌نصب) |
| `tests/win-protocol.ps1` | درخواست‌های شبکهٔ فایلِ راه‌اندازی با `ssh.exe` ِ واقعیِ ویندوز علیه سرورِ آزمایشی (بی‌نصب) |

## فقط روی سرور (در گیت نیستند)

| مسیر | محتوا |
|---|---|
| `nodes/` | کامپیوترهای ثبت‌شده (پورت، کلیدِ میزبان، شناسه/رمزِ RustDesk، مسیرِ مستقیم) — ۷۰۰ root |
| `invites/`، `invites.json` | کلیدها و وضعیتِ دعوت‌ها |
| `ctl/` | کنترلرهای ثبت‌شده |
| `out/` | فایل‌های پرشدهٔ دعوت (`PC-Remote-Setup-ID.bat`، `PC-Remote-Controller-ID.bat`) و `live-test.log` / `.done` / `.state` / `.target` (نامِ هدف) / `.upgrade` (نشانهٔ «خودت upgrade کن») |
| `rustdesk-server/` | باینری‌های hbbs/hbbr (از zip ِ سنجاق‌شده بازشده) |
| `/var/lib/pc-rustdesk/` | کلیدِ سرورِ RustDesk و پایگاهِ شناسه‌ها |
