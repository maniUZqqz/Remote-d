# معماریِ PC Remote (نسخهٔ ۲: تصویرِ گرافیکی + خطِ فرمان، IP ثابت و عوض‌شونده، کنترلرِ مالک)

مخزن: `maniUZqqz/Remote-d` · روی سرور: `/opt/pc-remote` · مستقل از NMarketing / InstAI / چغر.
هر فایل و تابع یک توضیحِ فارسیِ کوتاه دارد (چه می‌کند، ورودی/خروجی، اثرِ جانبی). فهرستِ فایل‌ها: `docs/FILES-fa.md`.

## ۱. هدف

مالک می‌خواهد به کامپیوترهای ویندوزیِ خودش (دفتر، GPU، …) **هم تصویرِ کامل (دسکتاپ) و هم خطِ فرمان** دسترسی داشته باشد، **هم وقتی IP ثابت است و هم وقتی IP عوض می‌شود**. چیزی نباید به شبکهٔ محلیِ کامپیوتر یا اینترنت باز شود مگر خودِ مالک «حالتِ IP ثابت» را بخواهد.

|  | IP عوض‌شونده (بدونِ تنظیم) | IP ثابت (اختیاری) |
|---|---|---|
| خطِ فرمان + فایل | تونلِ SSH معکوس به سرور | sshd ِ کامپیوتر روی پورتِ دلخواه هم گوش می‌دهد؛ `pc NAME` اول مستقیم |
| تصویر | RustDesk ← سرورِ خودمان (hbbs/hbbr)، تصویر از رلی | «دسترسیِ مستقیمِ IP» در RustDesk روی پورتِ دلخواه |

## ۲. نمای کلی

```
   کامپیوتر ویندوزی (Setup)                         سرور VPS (87.107.160.17)                     رایانهٔ مالک (Controller)
 ┌───────────────────────────┐   تونلِ SSH معکوس   ┌─────────────────────────────┐   ssh (کلیدِ pcctl)  ┌──────────────────────┐
 │ sshd  127.0.0.1(:2222؟)   │ ───────────────────▶│ sshd: pcremote (فقط پورتِ   │◀─────────────────────│ list / پرش / scp     │
 │ کارِ زمان‌بندی‌شده (SYSTEM)│   pcremote@VPS      │ خودش)، pcenroll، pcctl      │                      │ RustDesk (کلاینت)    │
 │ RustDesk (سرویس)          │ ────UDP/TCP────────▶│ pc-hbbs :21116 / pc-hbbr    │◀──────── RustDesk ───│  --connect ID --pw   │
 └───────────────────────────┘   21115-21117       │ :21117 (فقط کلیدِ سرور)     │      21115-21117     └──────────────────────┘
                                                   │ pc, pc-enroll, pc-ctl, nodes/│
                                                   └─────────────────────────────┘
```

## ۳. سمتِ سرور

**کاربران** (`install.sh`): `pcremote` (تونل؛ بی‌شِل؛ هر کلید فقط `permitlisten` ِ پورتِ خودش)، `pcenroll` (کلیدِ دعوتِ فایل‌ها؛ فرمانِ اجباری `sudo bin/pc-enroll`)، `pcctl` (کلیدِ کنترلر؛ فرمانِ اجباری `sudo bin/pc-ctl`، `permitopen` فقط به پورت‌های تونل)، `pcrd` (سرورِ RustDesk؛ بی‌ورود).
**sshd:** `/etc/ssh/sshd_config.d/61-pc-remote.conf` سه بلوکِ `Match User` (پیش‌فرضِ سخت: بی‌رمز، بی‌pty، forwardِ محدود). **sudoers:** `/etc/sudoers.d/pc-remote` (pc-enroll و pc-ctl).
**RustDesk:** `pc-hbbs` (`-p 21116 -r HOST:21117 -k _`) و `pc-hbbr` (`-p 21117 -k _`)، کاربرِ `pcrd`، `MemoryMax=96M`، `ProtectSystem=strict`، داده در `/var/lib/pc-rustdesk` (کلیدِ سرور `id_ed25519.pub`، پایگاهِ `db_v2.sqlite3`). `-k _` یعنی فقط کلاینتی که کلیدِ سرور را دارد؛ وگرنه «Key mismatch». باینری‌ها: انتشارِ رسمیِ `rustdesk-server 1.1.16` بدونِ تغییر (AGPL-3.0)، SHA-256 در `bin/pins.env`. **فایروال:** `21115:21117/tcp`، `21116/udp`؛ ۲۱۱۱۸/۲۱۱۱۹ (کلاینتِ وب) بسته.
**فرمان‌ها:** `bin/pc` (مدیر)، `bin/pc-enroll` (درخواست‌های فایل‌ها)، `bin/pc-ctl` (درخواست‌های کنترلر)، `bin/pcrlib.py` (مشترک‌ها)، `bin/rdproto.py` (کلاینتِ کوچکِ پروتکلِ RustDesk برای پایش/آزمون)، `bin/live-test.sh` + `bin/live-test-watch.sh` (آزمونِ زنده).
**وضعیت** (فقط root، ۷۰۰، در `.gitignore`): `nodes/NAME.json` (پورتِ تونل، کاربر، کلیدِ میزبان، `rd{id,password}`، `direct{host,port}`، `rd_direct_port`، `last_ip`)، `invites.json` و `invites/` (کلیدِ دعوت؛ فیلدِ `kind` = pc | ctl)، `ctl/ID.json` (کنترلرها)، `out/` (فایل‌های ساخته‌شده و لاگِ آزمونِ زنده).

## ۴. جریان‌ها

**ثبت‌نامِ کامپیوتر** (`PC-Remote-Setup.bat`، هشت گام): Setup کلیدِ دعوتِ داخلِ فایل را فقط برای لحظهٔ درخواست روی دیسک می‌گذارد (`Use-InviteKey`) و با `ssh pcenroll@SERVER enroll` (JSON روی stdin) ثبت می‌کند: سرور پورتِ تونل را می‌دهد، کلیدِ تونل را در `pcremote` (با `permitlisten` ِ همان پورت) و کلیدِ میزبانِ sshd را در `/root/.ssh/pc_known_hosts` (سنجاق) می‌گذارد، و کلیدِ مدیر + کلیدِ کنترلرها + تنظیماتِ RustDesk را پس می‌دهد. ثبتِ دوبارهٔ همان نام فقط با همان کلیدِ میزبان.
**تونل:** کارِ زمان‌بندی‌شدهٔ SYSTEM (`\PCRemote\PC Remote tunnel`) فایلِ `tunnel.cmd` را اجرا می‌کند: `ssh -N -R 127.0.0.1:PORT:127.0.0.1:22 pcremote@SERVER` در حلقه (۱۵ ثانیه صبر). `pc NAME` از `127.0.0.1:PORT` به sshd ِ ویندوز می‌رسد (کلیدِ `pc_admin`، کلیدِ میزبانِ سنجاق‌شده).
**تصویر:** گامِ ۷: کلاینتِ سنجاق‌شده از سرور (کانالِ ssh، SHA-256) ← `--silent-install` ← `RustDesk2.toml` (فقط سرورِ ما: `custom-rendezvous-server`، `relay-server`، `key`؛ `approve-mode=password`، `verification-method=use-permanent-password`، LAN خاموش، `direct-server=N`) در پوشه‌های سرویس و کاربر ← `--config` و `--password` (رمزِ ۱۶ حرفیِ تصادفیِ ساخته‌شده روی کامپیوتر) ← `--get-id` ← درخواستِ `gui` به سرور (شناسه + رمز؛ فقط با کلیدِ میزبانِ ثبت‌شده) ← سرور با `OnlineRequest` می‌بیند آنلاین است. سرویسِ RustDesk تا پیش از ورود هم کار می‌کند. اتصال: کلاینتِ مالک `--connect ID --password PW` با همان کلید/سرور؛ ID ← hbbs، تصویر ← مستقیم (hole punching) یا از hbbr.
**IP ثابت** (پیش‌فرض خاموش): `PC-Remote-Setup.bat direct ssh=2222 rd=21118 from=…` ← در بلوکِ ما در `sshd_config` یک `ListenAddress 0.0.0.0:2222` اضافه می‌شود (باز هم `PasswordAuthentication no`)، قاعدهٔ فایروالِ ویندوز فقط برای همان پورت (و در صورتِ `from`، فقط از آن آدرس‌ها)، و در RustDesk `direct-server=Y` + `direct-access-port`. به سرور خبر می‌دهد (`direct`)؛ سرور IPِ عمومیِ دیده‌شده را با پورت ثبت و کلیدِ میزبان را برای `[IP]:PORT` سنجاق می‌کند. `pc NAME` از `routes()` اول «direct» (اگر بنرِ SSH بدهد) بعد «tunnel» را می‌رود. دستیِ سرور: `pc add-direct NAME HOST|auto PORT [RDPORT]`.
**کنترلر** (`PC-Remote-Controller.bat`): کلیدِ ed25519 ِ همان رایانه ← با دعوتِ `kind=ctl` درخواستِ `enroll-ctl` ← سرور کلیدِ عمومی را در `pcctl` (با `restrict,port-forwarding,permitopen=پورت‌های تونل,command=pc-ctl`) و (از راهِ `pc sync-keys`) در `administrators_authorized_keys` ِ کامپیوترهای آنلاین می‌گذارد. `list` ← JSON کامپیوترها + اطلاعاتِ سرورِ RustDesk + شناسه و رمز. خط فرمان/فایل/فرمان: `ssh -F ssh_config` با `ProxyJump` از `pcr-jump` (پرش) یا مستقیم. «تصویر»: کلاینتِ RustDesk (محلی یا آینهٔ سنجاق‌شده از `pc-ctl rustdesk-exe`) + `--connect`.
**آزمونِ زنده:** `pc-live-test.timer` (هر ۲ دقیقه) ← `live-test-watch.sh`: اگر تونلِ هدف بالاست و `out/live-test.done` نیست، `live-test.sh` را اجرا می‌کند (حداکثر ۳ بار؛ بعد از موفقیت دیگر نه).

## ۵. امنیت

- هیچ پورتِ ورودی روی کامپیوتر (مگر IP ثابتِ خواسته‌شده). sshd ِ ویندوز فقط کلید.
- کلیدها: تونل (فقط پورتِ خودش، بی‌شِل)، دعوتِ pc (فقط درخواست‌های `pc-enroll`)، دعوتِ ctl (فقط `enroll-ctl`)، کنترلر (فقط `pc-ctl` + پرش به پورت‌های تونل). هر کدام جدا و باطل‌شدنی.
- `StrictHostKeyChecking=yes` همه‌جا؛ کلیدِ میزبانِ هر کامپیوتر سنجاق (سرور و کنترلر).
- رمزِ RustDesk فقط در `nodes/*.json` (۶۰۰ root) و برای کنترلرِ ثبت‌شده؛ در لاگ/گیت/راهنمای ویندوز نیست.
- `bin/check-public.sh` (قلابِ pre-commit): جلوی کلید، فایلِ دعوت، باینری، حالتِ زنده در گیتِ عمومی.
- نیاز به اعتماد: root ِ سرور = Administrator ِ همهٔ کامپیوترها؛ کنترلر هم همین‌طور.

## ۶. آزمون‌ها

| آزمون | چه را می‌سنجد |
|---|---|
| `selftest.sh` (سرور) | hbbs/hbbr، دعوت، ثبت، تونل، `pc run/put/get`، RustDesk، IP ثابت (مستقیم/بازگشت)، کنترلر (پرش، scp، محدودیت‌ها)، آزمونِ زنده و نگهبانش، ردِّ نابجاها، کلیدِ میزبانِ جعلی |
| `tests/sandbox.sh` | همهٔ بالا روی یک نسخهٔ یک‌بارمصرف (پورت‌های آزمایشی، کاربرانِ `pcrt-*`) بدونِ دست زدن به سرورِ زنده |
| `tests/check-windows.ps1` | تجزیهٔ PowerShell ِ هر دو قالب با تجزیه‌گرِ ویندوز، پرشدنِ جاگذارها |
| `PC-Remote-Setup.bat dryrun` / `Controller dryrun` | هر کار فقط چاپ می‌شود (چیزی نصب/عوض نمی‌شود) |
| `tests/win-protocol.ps1` | درخواست‌های شبکهٔ Setup با `ssh.exe` ِ واقعیِ ویندوز، دریافتِ بسته‌ها با SHA-256، متن‌های `RustDesk2.toml`/`sshd_config`، تونلِ واقعی با کلیدِ محدود |
| کنترلر `selftest` / `list` / `run` / `put` / `get` / `screen` / `shot` | کنترلر روی ویندوزِ واقعی علیه سرورِ آزمایشی (ثبت، فهرست، پرش، scp، راه‌اندازیِ RustDesk) |
| `bin/live-test.sh` | دو ماشینهٔ واقعی (وقتی `desktop-eafbtgq` روشن شد) |

## ۷. ارتقا و تغییر

- نسخهٔ RustDesk/OpenSSH: فقط `bin/pins.env` (نسخه + نشانی + SHA-256) و دوباره `install.sh`؛ کامپیوترهای قدیمی با `pc NAME upgrade` به فایلِ تازه می‌رسند.
- نشانیِ سرور: `PCR_PUBLIC_HOST` (و `PCR_RD_HOST`) در `bin/pcrlib.py`.
- `PCR_*` (در `pcrlib.py`): کاربران، مسیرها، پورت‌ها، پیشوندِ یونیت‌ها — همان کد را در جعبهٔ آزمایش می‌دواند.

## ۸. محدودیت‌های شناخته‌شده

- جلسهٔ کاملِ RustDesk با دو سرِ واقعی روی ویندوزِ واقعی دیده می‌شود (`live-test.sh`)؛ روی یک رایانه یک کاربرِ ویندوز نمی‌تواند دو RustDesk ِ مستقل داشته باشد. آنچه در این‌جا واقعاً دیده شد: ثبتِ کلاینتِ واقعی در hbbs، «ID does not exist» برای شناسهٔ ناموجود، «Key mismatch» برای کلیدِ غلط، رلیِ hbbr با دو همتا.
- نصب/سرویس/وظیفهٔ زمان‌بندی‌شده/فایروالِ ویندوز تنها روی ویندوزِ واقعیِ هدف (وقتی مالک اجرا کرد) آزموده می‌شود؛ تا آن‌وقت با dryrun و خواندنِ کد و آزمونِ تکه‌های بی‌نصب پوشش داده شده است.
- «IP ثابت» نیاز به IPِ عمومیِ واقعی و باز بودنِ پورت در مودم دارد.
