# فهرستِ فایل‌های PC Remote (Remote-d)

هر فایل یک توضیحِ فارسیِ بالای خودش دارد. معماری: `docs/ARCHITECTURE-fa.md`.

## ریشه

| فایل | کار |
|---|---|
| `README.md` | معرفی و راهنمای فارسی + English: نصب، فایل‌ها، ویندوز، کنترلر، فرمان‌ها، **عیب‌یابی و کدهای خطا**، آزمون‌ها، برداشتن، امنیت |
| `install.sh` | نصبِ تکرارپذیرِ سمتِ سرور (**v2.2.1:** نسخهٔ تاریخ‌دارِ فایل‌های کلید در `/root/backups/pc-remote-keys-*`، ارتقای خط‌های دعوتِ قالب‌قدیمی، پاک‌کردنِ بازمانده‌های آزمون): کاربران (pcremote/pcenroll/pcctl/pcrd)، sshd drop-in، sudoers، کلیدِ مدیر، بسته‌های ویندوز (OpenSSH + RustDesk با SHA-256)، سرورِ RustDesk (یونیت‌های systemd)، ufw، زمان‌سنجِ آزمونِ زنده، قلابِ pre-commit. با `PCR_*` در «جعبهٔ آزمایش» اجرا می‌شود؛ **v2.2:** `ClientAliveCountMax 10` (نه ۳)، یونیتِ `pc-agent-update.service`، جاروی `.tmp-*` ِ بازمانده |
| `selftest.sh` | آزمونِ سرتاسریِ سمتِ سرور با «کامپیوترِ ساختگی» و «کنترلرِ ساختگی» (122 بررسی در جعبه و 124 روی سرورِ زنده — دو بررسیِ فقط-زنده: کاربرِ `pcctl` و sudo: ثبت، تونل، RustDesk، IP ثابت (+ پرشِ مستقیم)، کنترلر (+ ثبتِ IP)، `pc doctor --fix`، کانالِ خودِ کامپیوتر (`health/diag/probe`)، `pc doctor`، `pc errors`، آزمونِ زنده و نگهبانش، ردِّ نابجاها، پاک‌سازی؛ شناسهٔ RustDesk ِ ساختگی با حلقهٔ نبض آنلاین می‌ماند)؛ **v2.2:** بخشِ ۷c؛ **v2.2.1:** ۲۷۷ بررسی در جعبه، بخشِ ۷d (کلیدها از چک‌اوتِ دوم، تکرارِ بنرِ `check`، ارتقای دعوتِ قدیمی) و پاک‌سازیِ پایانیِ `pcr-wau-*` و شناسهٔ ساختگیِ RustDesk (trap) |
| `.gitignore` | وضعیتِ زنده، کلیدها، رمزها، باینری‌ها و فایل‌های پرشدهٔ دعوت هرگز در گیت نمی‌روند |

## `bin/` (روی سرور)

| فایل | کار |
|---|---|
| `bin/pc` | دستورِ مدیر (**v2.2.1:** `keys` / `keys-upgrade [--dry-run]` / `tidy [--dry-run]`؛ همهٔ نوشتن‌ها در فایل‌های کلید از `pcrlib.edit_keys`) : list (با سلامت و «از کی آفلاین») / invite / invite-ctl / revoke / `NAME` (ssh) / run / put / get / gui / rdp / upgrade / add-direct / del-direct / sync-keys / ctl / ctl-remove / rd / **doctor** (تشخیصِ فارسی، `--fix`، `--log`، `--json`) / **errors** (فهرستِ کدها، `--md`) / remove؛ **v2.2:** `update-agent` / `update-agents` (فقط `agent.ps1` را جایگزین می‌کند)، «هیچ‌وقت آنلاین دیده نشد» به‌جای «از کی آفلاین» برای کامپیوترِ هیچ‌وقت‌دیده‌نشده، و `make_invite` از `pcrlib.render_template` می‌سازد |
| `bin/pc-enroll` | فرمانِ اجباریِ `pcenroll`: با کلیدِ دعوت: enroll / check / openssh-zip / rustdesk-exe / gui / direct / **probe** / **ping** / **diag** (کامپیوتر) و enroll-ctl (کنترلر)؛ با کلیدِ تونلِ خودِ کامپیوتر (`node:NAME`): **health** (گزارشِ عامل؛ جواب: کلیدهای کنترلر و تنظیماتِ RustDesk) و بقیه؛ **v2.2:** ثبتِ دوبارهٔ کامپیوترِ ثبت‌شده خطِ قدیمیِ تونل را جایگزین می‌کند (`replaced`/`replaced_key`)، و روی کانالِ کامپیوتر `agent-info` / `agent-ps1` / `setup-bat`؛ پاسخِ `health` هم `agent_latest`/`agent_sha256` دارد؛ **v2.2.1:** `check` با تونلِ پرتلفات یک بار دیگر با مهلتِ ۸ ثانیه می‌پرسد (`banner_patient`)؛ نوشتنِ کلیدهای تونل از `edit_keys` |
| `bin/pc-ctl` | فرمانِ اجباریِ `pcctl`: فقط list / ping / **doctor NAME [--fix]** / rustdesk-exe؛ آرگومانِ سومِ اختیاری = IP ِ مبدأ (sshd می‌دهد) که در `ctl/ID.json` ثبت می‌شود (`touch_ctl`) |
| `bin/pc-watch` | نگهبانِ وضع (`pc-watch.timer`، هر ۲ دقیقه): «از کی» روشن/آفلاین بودنِ هر کامپیوتر و RustDesk را در `nodes/NAME.json` (`status`) می‌نویسد؛ لاگ‌های قدیمی‌تر از ۳۰ روز را پاک می‌کند؛ **v2.2:** نشستِ گیرکردهٔ تونل را (فقط همان) می‌بندد، فایل‌های `.tmp-*` ِ بازمانده را جارو می‌کند، و به‌روزرسانیِ خودکارِ عاملِ قدیمی را شروع می‌کند (`--update`؛ `PCR_WATCH_NO_UPDATE`، `PCR_UPDATE_ONLY`، `PCR_WATCH_INLINE`، `out/no-auto-update`) |
| `bin/pcrlib.py` | مشترک‌ها: مسیرها و `PCR_*`، JSON/فایلِ اتمی، nodes/ctl/invites، مسیرهای اتصال (مستقیم/تونل)، سنجاق کردنِ کلیدِ میزبان، کلیدهای کنترلر در `pcctl` (با `permitopen` ِ تونل **و نشانیِ مستقیمِ** کامپیوترهای IP ثابت: `sync_ctl_keys`، `permitopen_for`، `valid_ip`)، نشانی‌های مجازِ فایروالِ مسیرِ مستقیم (`direct_allow_ips`)، کلیدِ کانالِ کامپیوتر (`set_node_key`)، **فهرستِ خطا و تشخیص** (`catalog`، `classify`، `diagnose`، `run_remote_fix`)، ذخیرهٔ لاگ/عیب‌یابیِ فرستاده‌شده (`store_report`)، اطلاعاتِ RustDesk، نمای `computers_view` (سلامت، آخرین خطا، «از کی»)؛ **v2.2.1:** `edit_keys` (تنها دروازهٔ نوشتنِ authorized_keys: قفل، اتمی، `.bak`، نگهبان)، `key_line_info`/`dead_key_lines`/`base_state` (قضاوت با وضعیتِ همان چک‌اوتی که در خطِ کلید آمده)، `enroll_key_line`/`invite_line`/`node_line`/`current_line`، `upgrade_invite_lines`، `keys_report`، `banner_patient`، `rd_forget_test_ids`/`tidy_test_leftovers`، مسیرهای `PCR_ENROLL_KEYS`/`PCR_TUNNEL_KEYS`/`PCR_CTL_KEYS`؛ **v2.2:** `render_template`/`agent_ps1_bytes`/`setup_bat_bytes`/`agent_info`، `push_agent` (قطعه‌ای و ادامه‌پذیر: `agent_chunks`/`agent_parts_script`/`agent_part_script`)/`agent_swap_script`/`record_agent_update`/`want_agent_update`، `kill_tunnel`/`tunnel_listener_pids`، `offline_phrase`، `sweep_tmp`، و `write_atomic` ِ بی‌بازمانده |
| `bin/rdproto.py` | کلاینتِ کوچکِ پروتکلِ RustDesk (فقط کتابخانهٔ استاندارد): online / register / relay / doctor — برای `pc list`، `pc rd` و آزمون‌ها (**v2.2.2:** `online_settled`: همتای ساختگیِ doctor با مکث و ثبتِ دوباره؛ `doctor` روی UDP/hbbr ِ مرده traceback نمی‌دهد) |
| `bin/pins.env` | نسخه + نشانی + SHA-256 ِ هر چیزِ بیرونی (OpenSSH ِ ویندوز، سرورِ RustDesk، کلاینتِ RustDesk) و نسخهٔ عامل (`AGENT_VERSION`)؛ `AGENT_VERSION=2.2.0` |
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
| `systemd/pc-watch.service` / `pc-watch.timer` | `bin/pc-watch` را هر ۲ دقیقه اجرا می‌کند (وضعِ روشن/آفلاین و «از کی»، بستنِ نشستِ گیرکردهٔ تونل) |
| `systemd/pc-agent-update.service` | (v2.2) یک‌باره: `bin/pc-watch --update` ← عاملِ قدیمیِ کامپیوترهای آنلاین را با `pc NAME update-agent` به‌روز می‌کند؛ pc-watch آن را با `systemctl start --no-block` می‌زند (oneshot ⇒ هم‌زمان دو بار نه) |

## `windows/` (قالب‌ها؛ فایل‌های پرشده فقط در `out/` می‌مانند)

| فایل | کار |
|---|---|
| `windows/pcr-common.ps1` | کدِ مشترکِ PowerShell ِ دو فایل (`pc invite` در جای `@@COMMON_PS@@` می‌گذارد): فهرستِ خطا، لاگِ چرخشی، `Mask-Secret`، تلاشِ دوباره با backoff، شناختنِ خطا از متنِ خام، پنجرهٔ خطای فارسی با «درستش کن»، تزریقِ خطا برای آزمون، `nogui`، ابزارهای شبکه؛ **v2.2:** `Init-Console`/`Stdout-IsFile` (کنسول UTF-8، BOM برای خروجیِ فایل)، لاگِ UTF-8 با BOM، `Tail-File -Encoding UTF8` |
| `windows/errors.json` | **فهرستِ کدهای خطا** (کد، حوزه، شدت، چه شد/علت/چه کنید، چه نصب شود + لینک، «درستش کن»، الگوها، تعمیرِ از راهِ دور)؛ تنها منبعِ حقیقت؛ هم داخلِ فایل‌ها می‌رود هم `pc doctor` از آن می‌خواند؛ **v2.2:** `PCR-E029` `E042` `E051` `E062` `E118` `E210` و `E024`/`E207` بازنویسی |
| `windows/PC-Remote-Setup.template.bat` | فایلِ راه‌اندازیِ کامپیوتر: `.bat` + PowerShell. پیش‌بررسی، OpenSSH (ویژگیِ ویندوز ← بستهٔ سرور)، تونل، RustDesk (آینهٔ سرور)، تشخیصِ نوعِ IP، IP ثابت، «عاملِ» تعمیرِ خودکار (`agent.ps1` + کارِ زمان‌بندی‌شده)، آزمونِ سرتاسری و خلاصهٔ فارسی، پنجرهٔ کنترل، راهنمای HTML، `dryrun`/`nogui`/`repair`/`health`/`diag`/`remove`؛ **v2.2:** `Tunnel-Plan` (خط قطع در برابرِ گیرکرده، backoff)، فقط-ssh-ِ-خودمان، `tunnel.cmd` نسخهٔ ۲.۲، فایروالِ خاموش (E051)، `ssh-prior.json` و `remove` ِ کامل‌تر، `Update-Agent` (کششی)، `selfcheck`، کارتِ پوستهٔ OpenSSH و جدولِ کدها در راهنما |
| `windows/PC-Remote-Controller.template.bat` | (**v2.2.2:** `shot` در هیچ مسیری پنجره ندارد: `$ShotMode` ⇒ `$NoGui`، خطای کاربرد = کدِ خروجِ ۲) کنترلرِ رایانهٔ مالک: راه‌اندازیِ اولِ خودکار، پنجرهٔ WinForms (فارسی، تیره، «از کی آفلاین»، دکمهٔ **عیب‌یابی**)، فهرستِ رمزشده با DPAPI، «تصویر» بدونِ دست زدن به RustDesk ِ مالک (+ `rdsetup` برای «Key mismatch»)، حالت‌های `list/screen/run/put/get/diagnose/doctor/rdsetup/selftest/dryrun/shot` و `nogui`؛ **v2.2:** `PCR-E118` برای نامِ غلط (پیشنهاد)، «هیچ‌وقت آنلاین دیده نشد»؛ **v2.2.1:** حالتِ `shot FILE.png` عکس را در حافظه می‌کشد (`Render-FormShot`) و هیچ پنجره‌ای نشان نمی‌دهد |
| `windows/*.zip`، `windows/*.exe` | بسته‌های دانلودیِ سنجاق‌شده (در گیت نیستند) |

## `tests/`

| فایل | کار |
|---|---|
| `tests/sandbox.sh` | جعبهٔ آزمایشِ یک‌بارمصرف (up / test / down / all) بدونِ دست زدن به سرورِ زنده |
| `tests/standin.sh` | یک کامپیوترِ ساختگیِ «demo-pc» و فایلِ کنترلر داخلِ جعبه، برای آزمونِ برنامهٔ ویندوزی از رایانهٔ دفتر (پورتِ sshd ِ ساختگی با `PCR_STANDIN_PORT` عوض می‌شود؛ اگر پورت گرفته باشد خطا می‌دهد؛ `down` همهٔ فایل‌هایش را برمی‌دارد)؛ **v2.2.1:** `down` شناسهٔ ساختگیِ RustDesk ِ stand-in را از پایگاهِ hbbs برمی‌دارد |
| `tests/fakeps.sh` | «PowerShell ِ ساختگی» برای sshd ِ ساختگی (فرمان‌ها، همگام‌سازیِ کلیدها، سه تعمیرِ از راهِ دور ← `pc-remote-fix-ok` + `AK.fixes`، scp/sftp)؛ **v2.2:** جایگزینیِ عامل (SHA-256 + AK.agent)، راهِ stdin، `AK.noscp`/`AK.failswap` |
| `tests/check-windows.ps1` | تجزیهٔ PowerShell ِ هر دو قالب، پرکردنِ جاگذارها (با کدِ مشترک و فهرستِ خطا) و بررسیِ «توضیحِ فارسی برای هر تابع» (بی‌نصب) |
| `tests/inject-windows.ps1` | تزریقِ خطا برای هر کدِ فهرست (کد، عنوان، چه نصب شود، «درستش کن»، تعمیرِ خودکار) + تشخیصِ IP + خلاصه + عامل؛ همه در `dryrun nogui` |
| `tests/unit-windows.ps1` | آزمونِ واحدِ تابع‌های خالصِ هر دو فایلِ ویندوزی (سنجشِ IP، فهرستِ مجازِ فایروال، ترتیبِ مسیرهای کنترلر، «وصل نشد»، scp ِ قدیمی، شکستنِ آرگومان‌ها) از روی فایلِ پرشده؛ بی‌شبکه و بی‌پنجره |
| `tests/keys-guard.sh` | (**v2.2.1**) آزمونِ «چک‌اوتِ دوم»: دو چک‌اوتِ ساختگی + فایل‌های کلیدِ موقت؛ ثابت می‌کند `pc` از هر نسخهٔ دیگر هیچ خطِ زنده‌ای را نمی‌برد، وضعیتِ ناخوانا ⇒ هیچ خطی نمی‌رود؛ `.bak`، نگهبانِ `edit_keys`، `pc keys`، `pc keys-upgrade`، `pc tidy` (۵۶ بررسی؛ هیچ فایلِ زنده‌ای خوانده/نوشته نمی‌شود) |
| `tests/check-retry.py` | (**v2.2.1**) `pc-enroll check` با تونلِ ساختگیِ بنر-دیرکرده (۵ ثانیه): دوباره می‌پرسد؛ گوش‌نده یا بی‌بنر هنوز «بالا نیست» (۷ بررسی) |
| `tests/invite-upgrade.sh` | (**v2.2.1**) «ثبت‌نامِ خشک» روی sshd ِ موقت (پورتِ ۲۲۹۷): دعوتِ قالب‌قدیمی با همان کلیدِ خصوصی پیش و پس از `pc keys-upgrade` (پیش: `client_ip` خالی و `probe` رد؛ پس: پر و پذیرفته؛ کلید/شناسه/اعتبار همان) (۱۶ بررسی؛ نیازِ root) |
| `tests/shot-windows.ps1` | (**v2.2.1**) `shot` ِ Controller بی‌پنجره: ایستا، `Render-FormShot` روی فرمِ آزمایشی، و `Show-Main` ِ واقعی با چند تابعِ ساختگی؛ فرم هرگز Visible نمی‌شود (۳۱ بررسی) |
| `tests/shot-paths.ps1` | (**v2.2.2**) آزمونِ «هر مسیرِ `shot` بی‌پنجره است»: ایستا (AST) + پویا روی دسکتاپِ پنهان (`CreateDesktop`)؛ بدونِ فایل، غیر-png، شکستِ ثبت/ابزار/کلید/پوشه/نوشتن، مسیرِ خوش، `PCR_SHOT_DIR`، `dryrun`؛ شاهدِ مثبت؛ فقط داخلِ `-Work` می‌نویسد و هیچ‌چیز را به بیرون نمی‌فرستد |
| `tests/rd-settle.py` | (**v2.2.2**) آزمونِ مکث و ثبتِ دوبارهٔ `pc rd` برای همتای ساختگیِ doctor: واحد، hbbs/hbbr ِ ساختگی روی 127.0.0.1 (با رفتارِ «ثبتِ اول آنلاین نمی‌کند»)، و hbbs ِ واقعی روی پورتِ آزمایشی (اگر باینری هست)؛ پایانِ کار همه‌چیز را برمی‌دارد |
| `tests/ctl-rdconfig.ps1` | آزمونِ بی‌پنجرهٔ منطقِ تنظیمِ RustDesk ِ مالک و سبکِ scp در کنترلر، روی پوشهٔ موقت |
| `tests/push-scripts.py` | (v2.2) اسکریپت‌های هل‌دادنِ عامل (`agent_parts_script`، `agent_part_script`، `agent_swap_script`) و قطعه‌های base64 ِ `agent.ps1` را برای آزمونِ PowerShell ِ واقعی در یک پوشه می‌نویسد؛ به هیچ‌جا وصل نمی‌شود |
| `tests/push-windows.ps1` | (v2.2) همان اسکریپت‌ها را با PowerShell ِ واقعیِ ویندوز، مثلِ sshd ِ ویندوز («powershell -Command 'powershell -EncodedCommand ...'» با stdin ِ ریدایرکت‌شده) اجرا می‌کند؛ فقط `ProgramData` ِ آن فرایندها به پوشهٔ `-Work` اشاره می‌کند: قطعهٔ خراب/گم‌شده ⇒ شکستِ تمیز، موفقیت (چسباندن، gunzip، SHA-256، `selfcheck`، پشتیبان)، تکرارِ swap ⇒ «از قبل بود» (۱۸ بررسی)؛ بی‌نصب و بی‌پنجره |
| `tests/win-protocol.ps1` | درخواست‌های شبکهٔ فایلِ راه‌اندازی با `ssh.exe` ِ واقعیِ ویندوز علیه سرورِ آزمایشی یا زنده (بی‌نصب؛ فایل‌های موقتش فقط در پوشهٔ `-Work`، نه `C:\ProgramData\PCRemote`)؛ شاملِ `health` از کانالِ خودِ کامپیوتر و `direct_allow` (۲۱ بررسی) |

## فقط روی سرور (در گیت نیستند)

| مسیر | محتوا |
|---|---|
| `nodes/` | کامپیوترهای ثبت‌شده (پورت، کلیدِ میزبان، شناسه/رمزِ RustDesk، مسیرِ مستقیم) — ۷۰۰ root |
| `invites/`، `invites.json` | کلیدها و وضعیتِ دعوت‌ها |
| `ctl/` | کنترلرهای ثبت‌شده |
| `out/` | فایل‌های پرشدهٔ دعوت (`PC-Remote-Setup-ID.bat`، `PC-Remote-Controller-ID.bat`) و `live-test.log` / `.done` / `.state` / `.target` (نامِ هدف) / `.upgrade` (نشانهٔ «خودت upgrade کن») |
| `rustdesk-server/` | باینری‌های hbbs/hbbr (از zip ِ سنجاق‌شده بازشده) |
| `/var/lib/pc-rustdesk/` | کلیدِ سرورِ RustDesk و پایگاهِ شناسه‌ها |
