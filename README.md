# PC Remote

**فارسی** | [English](#english)

<div dir="rtl" align="right">

## این چیست؟

PC Remote یک ابزارِ **مستقل** است (جدا از NMarketing، InstAI و هر پروژهٔ دیگر): کامپیوترهای ویندوزیِ مالک را مثلِ یک سرور (VPS) در دسترس می‌گذارد، **هم با تصویرِ گرافیکی (دسکتاپِ کامل) و هم با خطِ فرمان**، و **هم وقتی IP ثابت است و هم وقتی IP عوض می‌شود**.

| | IP عوض‌شونده (پیش‌فرض، بدونِ هیچ تنظیمی) | IP ثابت (اختیاری، پیش‌فرض خاموش) |
|---|---|---|
| **خطِ فرمان (SSH، PowerShell با Administrator) و فایل** | تونلِ SSH ِ معکوس: کامپیوتر خودش به سرور وصل می‌شود؛ `pc NAME` از همان تونل می‌رود | sshd ِ کامپیوتر روی یک پورتِ دلخواه هم گوش می‌دهد (فقط کلید، فایروال فقط برای همان پورت و در صورتِ تمایل فقط از چند آدرس). `pc NAME` اول مستقیم می‌رود، اگر جواب نداد از تونل |
| **تصویرِ گرافیکی** | RustDesk ِ وصل به **سرورِ خودمان** (hbbs/hbbr روی همین VPS)؛ کامپیوتر به بیرون وصل می‌شود و تصویر از رلیِ سرور می‌گذرد | «دسترسیِ مستقیمِ IP» در خودِ RustDesk روی یک پورتِ دلخواه (همراه با فایروال)؛ در غیرِ این صورت باز هم از رلی |

هیچ پورتی روی اینترنت یا شبکهٔ محلیِ کامپیوتر باز نمی‌شود، مگر وقتی خودتان «حالتِ IP ثابت» را روشن کنید.

```
 کامپیوتر ویندوزی ──(تونلِ SSH، از خودِ کامپیوتر شروع می‌شود)──────────────▶ سرور (VPS)  ◀── رایانهٔ مالک (PC-Remote-Controller)
   sshd روی 127.0.0.1                                                         pc NAME            دکمه‌ها: تصویر / خط فرمان /
   RustDesk (فقط به سرورِ ما) ──(UDP/TCP 21115-21117)──▶ hbbs + hbbr          pc list --gui      انتقالِ فایل / فرمانِ تکی
```

## راهنمای کوتاهِ مالک

۱. **روی سرور**، یک بار: `git clone https://github.com/maniUZqqz/Remote-d.git /opt/pc-remote && cd /opt/pc-remote && sudo bash install.sh`.
۲. `pc invite 720` ← فایلِ راه‌اندازیِ کامپیوترها (۳۰ روز)؛ `pc invite-ctl 720` ← فایلِ «کنترلر» برای رایانهٔ خودتان. هر دو را **خصوصی** بردارید (`scp`)؛ هرگز در گیت‌هاب نگذارید.
۳. **روی هر کامپیوتر**: `PC-Remote-Setup.bat` را اجرا کنید («Yes»). **یک دوبل‌کلیک همه‌چیز را انجام می‌دهد:** اول کامپیوتر را بررسی می‌کند (ویندوز، PowerShell، دیسک، ساعت، اینترنت، سرور، آنتی‌ویروس، پروکسی/VPN، SSH ِ دیگر)، هر چه کم باشد خودش می‌گذارد (OpenSSH، RustDesk) با راه‌های جایگزین، رمزِ دائمیِ RustDesk را می‌سازد، نوعِ IP را تشخیص می‌دهد (ثابت یا عوض‌شونده)، یک آزمونِ سرتاسری می‌زند و **خلاصهٔ فارسی** می‌دهد؛ و یک «عاملِ» تعمیرِ خودکار هم می‌گذارد که هر ۵ دقیقه همه‌چیز را می‌سنجد و خرابی را درست می‌کند. اگر مشکلی باشد با **کد (`PCR-Exxx`)**، شرح، علت، «چه کنید»، «چه نصب شود» و دکمهٔ «درستش کن» به فارسی می‌گوید. با `PC-Remote-Setup.bat dryrun` می‌توانید پیش از نصب ببینید چه می‌کند (چیزی عوض نمی‌شود).
۴. **روی رایانهٔ خودتان**: `PC-Remote-Controller.bat` را اجرا کنید (بدونِ Administrator و بدونِ نصب). فهرستِ کامپیوترها با «روشن/خاموش»؛ دکمه‌ها: «تصویر (گرافیکی)»، «خط فرمان (SSH)»، «انتقالِ فایل»، «فرمانِ تکی» (و RDP برای ویندوزِ Pro).
۵. **از روی سرور**: `pc` (فهرست؛ برای هر کامپیوتر سلامت، آخرین خطا و «از کی آفلاین») ـ `pc NAME` (PowerShell ِ Administrator) ـ `pc NAME gui` (شناسه و رمزِ RustDesk) ـ `pc list --gui` ـ **`pc doctor NAME`** (تشخیصِ فارسی: چه شده، علت، چه باید کرد؛ `--fix` تعمیرِ از راهِ دور).
۶. **IP ثابت** (اگر کامپیوتر IP ثابتِ عمومی دارد): روی آن کامپیوتر `PC-Remote-Setup.bat direct ssh=2222 rd=21118 from=آدرس۱,آدرس۲` (یا از پنجرهٔ کنترل: «حالتِ IP ثابت»)؛ یا از سرور: `pc add-direct NAME HOST 2222 21118`. برگشت: `PC-Remote-Setup.bat direct off` یا `pc del-direct NAME`.
   **فایروالِ مسیرِ مستقیم:** به‌طورِ پیش‌فرض فقط نشانیِ سرور را می‌پذیرد؛ عاملِ آن کامپیوتر هر ۵ دقیقه (در پاسخِ `health`) نشانیِ آخرِ «رایانه‌های مالک» (کنترلرهایی که سرور می‌شناسد) را هم می‌گیرد و به همان قاعده‌ها (SSH و RustDesk مستقیم) می‌افزاید؛ پس رایانهٔ مالک هم مستقیم وصل می‌شود. فهرستِ صریحِ `from=…` همان‌طور که نوشتید می‌ماند و `ctl=off` این افزودنِ خودکار را خاموش می‌کند. تا وقتی افزوده نشده، کنترلر خودش از تونل (و اگر تونل پایین بود، با پرش از سرور به نشانیِ مستقیم) می‌رود؛ نیازی به دخالت نیست.
۷. **آزمونِ زنده** وقتی کامپیوترِ واقعی روشن شد: `bin/live-test.sh NAME` (و خودش یک بار اجرا می‌شود؛ پایین را ببینید).

## نصب روی سرور

پیش‌نیاز: اوبونتو ۲۲٫۰۴ یا بالاتر، دسترسیِ root، و بسته‌های `openssh-server`، `python3`، `sudo`، `curl`، `unzip`، `systemd` (و `ufw` اگر فایروال دارید).

```bash
git clone https://github.com/maniUZqqz/Remote-d.git /opt/pc-remote
cd /opt/pc-remote && sudo bash install.sh
```

`install.sh` تکرارپذیر است (هر بار اجرا کنید چیزِ خراب نمی‌کند) و این‌ها را آماده می‌کند:

- کاربرِ `pcremote`: فقط برای تونل؛ بی‌شِل، و هر کلیدش فقط مجاز است **پورتِ خودش** را روی `127.0.0.1` ِ سرور باز کند.
- کاربرِ `pcenroll`: کلیدِ دعوتِ داخلِ فایل‌ها با آن وارد می‌شود و فقط می‌تواند `bin/pc-enroll` را اجرا کند (از راهِ یک قاعدهٔ باریکِ sudo).
- کاربرِ `pcctl`: کلیدِ «کنترلر» (رایانهٔ مالک) با آن وارد می‌شود؛ فقط `bin/pc-ctl` (فهرست / ping / گرفتنِ کلاینتِ RustDesk) و «پرش» به پورتِ تونلِ کامپیوترها؛ بی‌شِل.
- کاربرِ `pcrd`: سرورِ RustDesk را اجرا می‌کند (دادهٔ آن در `/var/lib/pc-rustdesk`، ۷۰۰).
- **سرورِ RustDesk** (`pc-hbbs` و `pc-hbbr`، سرویس‌های systemd با سقفِ ۹۶ مگابایتِ حافظه، فقط‌کلید `-k _`): نسخهٔ رسمیِ بدونِ تغییرِ `rustdesk-server 1.1.16` (مجوز AGPL-3.0؛ SHA-256 در `bin/pins.env`). کلیدِ عمومیِ آن (`/var/lib/pc-rustdesk/id_ed25519.pub`) داخلِ فایل‌های راه‌اندازی گذاشته می‌شود؛ کلاینتی که آن کلید را نداشته باشد «Key mismatch» می‌گیرد.
- **فایروال (ufw):** `21115:21117/tcp` و `21116/udp`. پورت‌های ۲۱۱۱۸/۲۱۱۱۹ (کلاینتِ وب) بسته می‌مانند. `pc rd` وضعیت را می‌گوید.
- فایلِ تنظیمِ sshd به نامِ `/etc/ssh/sshd_config.d/61-pc-remote.conf` و قاعدهٔ `/etc/sudoers.d/pc-remote`.
- کلیدِ مدیر `/root/.ssh/pc_admin` (که `pc` با آن به کامپیوترها وارد می‌شود) و فایلِ `/root/.ssh/pc_known_hosts` برای سنجاق کردنِ کلیدِ هر کامپیوتر.
- دستورِ `pc` در `/usr/local/bin`.
- بسته‌های ویندوزی در `windows/` (در گیت نیستند؛ `install.sh` یک بار از انتشارِ رسمی می‌گیرد و با SHA-256 ِ ثبت‌شده در `bin/pins.env` می‌سنجد): OpenSSH ِ ویندوز و کلاینتِ RustDesk ِ ویندوز (آینه روی سرور؛ از ایران کند است).
- زمان‌سنجِ آزمونِ زنده (`pc-live-test.timer`، هر ۲ دقیقه؛ بی‌صدا تا تونلِ کامپیوترِ هدف بالا بیاید).
- یک قلابِ pre-commit که اجازه نمی‌دهد کلید، رمز یا فایلِ دعوت وارد گیت شود (`bin/check-public.sh`). اگر فایلِ محلیِ `check-public.deny` (بیرون از گیت؛ هر خط یک عبارت: ورودِ ویندوزِ مالک، نامِ کامپیوترهای واقعی) روی سرور باشد، هیچ عبارتِ آن هم نباید در فایل‌های گیت بیاید.

نشانیِ سرور (`PUBLIC_HOST`) در `bin/pcrlib.py` (متغیرِ `PCR_PUBLIC_HOST`) است. نسخه‌ها و SHA-256 ِ هر چیزِ بیرونی فقط در `bin/pins.env` است (ارتقا = عوض کردنِ همان فایل).

## گرفتنِ فایل‌ها (`pc invite`، `pc invite-ctl`)

```bash
pc invite 720        # فایلِ راه‌اندازیِ کامپیوتر، ۷۲۰ ساعت (۳۰ روز) اعتبار؛ بی عدد = ۷۲
pc invite-ctl 720    # فایلِ کنترلرِ رایانهٔ مالک
# → /opt/pc-remote/out/PC-Remote-Setup-<شناسه>.bat   و   .../PC-Remote-Controller-<شناسه>.bat
```

فایلِ راه‌اندازی را روی هر کامپیوتر **یک بار** اجرا می‌کنید (یک فایل برای هر تعداد کامپیوتر تا وقتی اعتبارش تمام نشده). فایلِ کنترلر برای رایانهٔ خودِ مالک است و دعوتِ جدا دارد (فقط می‌تواند یک کنترلر ثبت کند، نه کامپیوتر).

> ### ⚠ این فایل‌ها محرمانه‌اند
> داخلِ هر کدام **کلیدِ خصوصیِ دعوت** هست؛ هر کس آن را داشته باشد تا پایانِ اعتبار می‌تواند یک کامپیوتر (یا کنترلر) را در سرور ثبت کند. پس:
> - **هرگز در گیت‌هاب (یا هر مخزنِ عمومی)، کانالِ عمومی، یا هر پوشهٔ همگانی نگذاریدشان.** پوشهٔ `out/` در `.gitignore` است و فقط root به آن دسترسی دارد؛ قلابِ pre-commit هم جلوی افزودنشان را می‌گیرد.
> - **خصوصی تحویل بدهید:** از کامپیوترِ خودتان با `scp root@<سرور>:/opt/pc-remote/out/PC-Remote-Setup-<شناسه>.bat .` بردارید، یا (برای کامپیوتری که قبلاً ثبت شده) `pc NAME put /opt/pc-remote/out/PC-Remote-Setup-<شناسه>.bat C:/Users/<کاربر>/Desktop/PC-Remote-Setup.bat`.
> - اعتبارش را کوتاه بگیرید و وقتی کامپیوترها ثبت شدند، دعوت را باطل کنید: `pc revoke <شناسه>`.

## روی ویندوز: کامپیوتر (`PC-Remote-Setup.bat`)

۱. فایل را دو بار کلیک کنید و در پنجرهٔ ویندوز «Yes» بزنید (دسترسیِ Administrator لازم است). ویندوز باید `ssh.exe` داشته باشد (ویندوز ۱۰/۱۱ معمولاً دارد؛ اگر نه: تنظیمات ▸ برنامه‌ها ▸ ویژگی‌های اختیاری ▸ «OpenSSH Client»).

۲. فایل اول **پیش‌بررسی** می‌کند [۰] و بعد نُه گام را خودش می‌رود و روی صفحه می‌نویسد: [۱] سرورِ OpenSSH (ویژگیِ ویندوز ← اگر نشد بسته از سرور) ـ [۲] فقط روی `127.0.0.1` و فقط با کلید ـ [۳] کلیدِ تونل ـ [۴] ثبت در سرور ـ [۵] کلیدِ مدیر (و کلیدِ کنترلرها) ـ [۶] تونل، به‌صورت یک کارِ زمان‌بندی‌شده (`\PCRemote\PC Remote tunnel`، SYSTEM، از روشن شدنِ ویندوز، و اگر قطع شود دوباره وصل می‌شود) ـ [۷] **RustDesk** (نصبِ بی‌صدا از نسخهٔ سنجاق‌شدهٔ روی سرور با SHA-256، تنظیمِ فقط‌-سرورِ ما، رمزِ دائمیِ تصادفیِ ۱۶ حرفی که روی همین کامپیوتر ساخته می‌شود، حالتِ سرویس تا پیش از ورود به ویندوز و بعد از ری‌استارت هم کار کند، و ثبتِ شناسه + رمز در سرور) ـ [۸] **تشخیصِ نوعِ IP** (سرور با یک شنوندهٔ موقتِ کوتاه می‌سنجد از اینترنت به این کامپیوتر می‌رسد یا نه: «ثابت/در دسترس» ⇒ حالتِ مستقیم پیشنهاد می‌شود؛ «پشتِ مودم» ⇒ تونل و رلی، که با تغییرِ IP هم کار می‌کنند؛ هر دو مسیر همیشه هستند) و «حالتِ IP ثابت» (پیش‌فرض خاموش) ـ [۹] عاملِ تعمیرِ خودکار. در پایان یک **آزمونِ سرتاسری** (تونل بالا، sshd از راهِ سرور جواب می‌دهد، RustDesk در سرورِ ما ثبت و آنلاین، رمزِ بی‌حضور ساخته شده) و خلاصهٔ فارسی: چه کار می‌کند، نامِ کامپیوتر روی سرور، رمز کجاست، چطور وصل شوم.

۳. بعد از نصب، روی Public Desktop پوشه‌ای به نامِ **PC Remote** و راهنمای فارسیِ «PC Remote - Guide.html» ساخته می‌شود. در آن پوشه یک رونوشت از فایلِ راه‌اندازی و `PC Remote.bat` هست که پنجرهٔ کنترل را باز می‌کند: وضعیت (تونل، سرویس، RustDesk و شناسه‌اش)، وصل/قطعِ تونل، شروعِ خودکار با ویندوز، **حالتِ IP ثابت** (پورتِ SSH، پورتِ RustDesk، «فقط از این آدرس‌ها»)، نمایشِ راهنما، راه‌اندازی/تعمیر، و حذف.

   توجه: آن رونوشت هم کلیدِ دعوت را دارد و برای همهٔ کاربرانِ همان کامپیوتر خواندنی است. وقتی کار تمام شد دعوت را با `pc revoke` باطل کنید (تونلِ نصب‌شده با کلیدِ خودش کار می‌کند و تأثیری نمی‌بیند؛ فقط «راه‌اندازی/تعمیرِ دوباره» یک فایلِ تازه می‌خواهد، و اعلامِ «حالتِ IP ثابت» به سرور که آن‌وقت با `pc add-direct NAME auto PORT` دستی انجام می‌شود).

۴. گزینه‌های خطِ فرمانِ فایل: `setup` (راه‌اندازی/تعمیر)، `silent` (بی‌پنجره)، `nogui` (هیچ پنجره/مرورگر/UAC ِ گرافیکی؛ برای آزمون)، `user=NAME` (کاربرِ ویندوز)، `direct ssh=2222 rd=21118 from=1.2.3.4,5.6.7.8`، `direct=auto` و `direct off` (حالتِ IP ثابت)، `repair` (بررسی و تعمیرِ همین الان)، `health`، `diag` (فرستادنِ لاگ و عیب‌یابی به سرور)، `panel`، `guide`، `remove`، `selfcheck` (بی‌اثر؛ فقط «PCR-SELFCHECK-OK نسخه» می‌گوید تا معلوم شود PowerShell ِ این کامپیوتر فایل را می‌خواند؛ به‌روزرسانیِ عامل پیش از جایگزینی با آن می‌آزماید)، و **`dryrun`** (هر کاری را فقط چاپ می‌کند؛ چیزی نصب یا عوض نمی‌شود).

۵. فایل‌های ابزار در `C:\ProgramData\PCRemote` هستند (فقط برای Administrators و SYSTEM خواندنی)؛ لاگ‌ها (چرخشی) در `C:\ProgramData\PCRemote\logs`. هنگامِ خطا و هر ۵ دقیقه که مشکلی باشد، لاگ و عیب‌یابی به سرور هم فرستاده می‌شود تا `pc doctor NAME` آن را ببیند.

### تعمیرِ خودکار («عامل»)

کارِ `\PCRemote\PC Remote health` (۱ دقیقه بعد از روشن شدنِ ویندوز و هر ۵ دقیقه) می‌سنجد: سرویسِ sshd، تونل (و کارِ آن)، ورودِ مدیر از راهِ تونل، سرویسِ RustDesk و تنظیماتش و ثبتش در سرورِ ما، فایروالِ IP ثابت، ساعت و دیسک. هر چه خراب باشد درست می‌کند (راه‌اندازیِ دوبارهٔ سرویس، ساختنِ دوبارهٔ تونل، ثبتِ دوبارهٔ RustDesk، همگام‌سازیِ ساعت…) و وضع را به سرور گزارش می‌دهد؛ جوابِ سرور کلیدهای کنترلر را هم می‌آورد (کنترلرِ تازه‌ثبت‌شده خودکار به کامپیوترِ آفلاین می‌رسد). دستی: «بررسی و تعمیر (همین الان)» در پنجرهٔ کنترل یا `PC-Remote-Setup.bat repair`.

### نسخهٔ ۲.۲: درس‌های اولین نصبِ واقعی (روی یک کامپیوترِ خانگی با خطِ ≈۳۵٪ پرتلفات)

- **تونلِ سالم هرگز دوباره‌راه‌اندازی نمی‌شود.** عامل از `tunnel.log` فقط خطوطِ **بعد از آخرین «connecting»** را می‌خواند (خطوطِ کهنهٔ «remote port forwarding failed» پیش‌تر هر ۵ دقیقه `PCR-E024` ِ دروغ می‌داد). فقط وقتی تونل **واقعاً گیرکرده** باشد (پردازهٔ ssh هست، قدیمی‌تر از ۳ دقیقه، اتصالِ TCP دارد، لاگش ساکت است، ولی سرور از راهش نمی‌رسد؛ دو بررسیِ پیاپی) **فقط ssh ِ خودِ تونلِ PC Remote** را دوباره راه می‌اندازد، با صبرِ ۱۰، ۲۰، ۴۰ و سپس ۶۰ دقیقه (`PCR-E029`). «خط قطع است» (سرور اصلاً جواب نمی‌دهد = `PCR-E009`)، «نشست تمام شد» (`Timeout, server … not responding`؛ حلقهٔ `tunnel.cmd` ۱۶ ثانیه بعد خودش وصل می‌شود) و «پورت هنوز در دستِ نشستِ قدیمیِ سرور است» (`PCR-E024`) هیچ‌کدام دوباره‌راه‌اندازی نمی‌خواهند و نمی‌سازند.
- **فقط ssh ِ خودش:** تونلِ ما فقط از روی «کلیدِ تونلِ ما با `-i` + یک `-R`» در خطِ فرمانِ `ssh.exe` شناخته می‌شود (`Test-TunnelCmdline`). هیچ ssh ِ دیگری — تونلِ پشتیبانِ خودِ مالک، نشست‌های دستی — دیگر کشته نمی‌شود؛ نه در تعمیر، نه در `remove`. بازنویسیِ `sshd` هم فقط وقتی انجام می‌شود که ورودِ مدیر به‌خاطرِ **کلید/دسترسی** رد شده باشد؛ مهلتِ شبکه (خطِ پرتلفات) سرویسِ sshd را راه‌اندازیِ دوباره نمی‌کند (نشست‌های زندهٔ مالک نمی‌میرند).
- **سمتِ سرور:** `pc-watch` اگر نشستِ sshd ِ کاربرِ تونل پورتِ `-R` را نگه دارد ولی بنرِ SSH از آن برنگردد (اتصال‌های عبوری reset می‌شوند)، بعد از ۳ بررسیِ پیاپی (≈۶ دقیقه؛ بنر با مهلتِ ۸ ثانیه دوباره سنجیده می‌شود) **فقط همان نشست** را می‌بندد (حداکثر هر ۱۵ دقیقه یک بار؛ `PCR-E210` در `pc doctor`). هرگز نشستی که بنر می‌دهد یا پردازه‌ای که sshd ِ کاربرِ تونل نیست.
- **خطِ پرتلفات:** `tunnel.cmd` حالا `ServerAliveInterval=20 × ServerAliveCountMax=15` (۵ دقیقه) و `TCPKeepAlive` دارد (پیش‌تر ۳۰×۳ = ۹۰ ثانیه و نشست را با «Timeout, server … not responding» می‌کشت). سرور: `ClientAliveInterval 30 × ClientAliveCountMax 10` برای `pcremote` (`install.sh` حالا ۱۰ می‌نویسد، نه ۳؛ سرورِ زنده از قبل ۱۰ بود و فایلش بایت‌به‌بایت همان است، پس چیزی دوباره‌بارگذاری نمی‌شود). `ssh` ِ سرور به کامپیوترها هم `ServerAliveCountMax=10` دارد. عاملِ نسخهٔ قدیمی `tunnel.cmd` را یک بار (با بستنِ کارِ تونل و فقط ssh ِ خودمان) بازنویسی می‌کند؛ لازم نیست Setup دوباره اجرا شود. لاگِ عیب‌یابی حالا از «همان خطا» حداکثر ساعتی یک بار به سرور می‌رود.
- **فایروالِ ویندوز خاموش** (سرویسِ `MpsSvc` متوقف): «There are no more endpoints available from the endpoint mapper» دیگر `PCR-E090` ِ ناشناخته نیست؛ کدِ `PCR-E051` با راهنمای فارسی است. تشخیصِ IP بدونِ قاعدهٔ موقتِ فایروال ادامه می‌دهد (فایروال خاموش است، چیزی جلویش را نمی‌گیرد)؛ «حالتِ IP ثابت» تا وقتی فایروال خاموش است روشن **نمی‌شود** (بدونِ فایروال نمی‌شود دسترسی را فقط به سرور محدود کرد) و `sshd_config` هم پیش از آن دست‌نخورده می‌ماند.
- **لاگ‌ها UTF-8 با BOM** هستند (پیش‌تر بی‌BOM بود؛ `Get-Content` ِ ویندوز آن را ANSI می‌خواند و فارسیِ لاگ — و لاگی که به سرور می‌رفت — «Ø³Ø±ÙˆØ±…» می‌شد؛ `Tail-File` هم حالا `-Encoding UTF8` دارد و لاگِ قدیمیِ بی‌BOM هم با BOM بازنویسی می‌شود). کنسول UTF-8 است و اگر خروجی به یک **فایل** هدایت شود (`PC-Remote-Setup.bat setup > out.txt`) در آغازش یک BOM ِ UTF-8 هم می‌آید تا Notepad فارسی را درست نشان دهد (برای pipe/ssh BOM نمی‌گذارد).
- **پوستهٔ پیش‌فرضِ OpenSSH روی PowerShell می‌شود** (`HKLM:\SOFTWARE\OpenSSH\DefaultShell`): پیش‌تر بی‌خبر بود. حالا در **خلاصهٔ پایانی** و **راهنمای HTML** (کارتِ «پوستهٔ پیش‌فرضِ SSH…») گفته می‌شود، مقدارِ قبلی در `ssh-prior.json` نگه داشته می‌شود و `remove` آن را — و بلوکِ ما در `sshd_config` (ویرایش‌های خودِ شما می‌ماند) و قاعدهٔ پیش‌فرضِ `OpenSSH-Server-In-TCP` — برمی‌گرداند. **چطور فرمانِ راه‌دور بنویسیم:** هر چه با `pc NAME run '…'` می‌فرستید **PowerShell** است، نه cmd: `pc NAME run 'Get-Service sshd'`، `pc NAME run 'Get-ChildItem C:\Users'`؛ در PowerShell ِ ۵٫۱ به‌جای `&&` از `;` استفاده کنید؛ فرمانِ cmd را این‌طور بدهید: `pc NAME run 'cmd /c "dir C:\"'`؛ مسیرِ دارای فاصله در نقل‌قول؛ در `pc NAME put/get` مسیرِ ویندوز با اسلشِ رو به جلو (`C:/Users/…`). (نصب‌های ۲.۱ که `ssh-prior.json` ندارند: `remove` پوستهٔ PowerShell را همان‌طور می‌گذارد.)
- **ثبتِ دوباره روی کامپیوترِ ثبت‌شده** (نصبِ دوباره بعد از `remove`، یا ثبتِ دستیِ قبلی با همان کلیدِ میزبان): خطِ قدیمیِ تونل — با برچسبِ `pc:NAME` یا (ثبتِ دستی) فقط با `permitlisten` ِ همان پورت — **جایگزین** می‌شود، هیچ خطِ تکراری نمی‌ماند، اگر کلید عوض شده نشستِ قدیمی بسته می‌شود تا کلیدِ تازه پورت را بگیرد، و به کاربر گفته می‌شود (`PCR-E042`، اطلاعاتی). کلیدِ میزبانِ دیگر همچنان رد می‌شود.
- **به‌روزرسانیِ خودکارِ عامل:** پاسخِ `health` نسخه و SHA-256 ِ عاملِ سرور را می‌دهد. عاملِ ≥ ۲٫۲ اگر نسخهٔ سرور جدیدتر باشد `agent-ps1` را از کانالِ خودش می‌گیرد، SHA-256 را می‌سنجد، با `selfcheck` (اجرایی بی‌اثر که فقط می‌گوید PowerShell ِ همان کامپیوتر فایل را می‌خواند) می‌آزماید، نسخهٔ قبلی را `agent.prev.ps1` می‌کند و جایگزین می‌کند (و `PC-Remote-Setup.bat` ِ پوشهٔ Public Desktop را هم تازه می‌کند)؛ شکست = `PCR-E062` و فایلِ سالم می‌ماند. برای عاملِ قدیمی‌تر (۲٫۱ که این منطق را ندارد) **سرور هل می‌دهد:** `pc-watch` هر ۲ دقیقه می‌بیند کدام کامپیوترِ آنلاین گزارشش نسخهٔ قدیمی‌تری دارد و `pc-agent-update.service` را (یک‌بار در هر لحظه) می‌زند که `pc NAME update-agent` را اجرا می‌کند: فقط `agent.ps1` با gzip و base64 در قطعه‌های کوچکِ تکرارپذیر (روی خطِ پرتلفات هم می‌رسد؛ قطعه‌ای که رسیده دوباره نمی‌رود و تلاشِ بعدی از همان‌جا ادامه می‌دهد) می‌رود و با SHA-256 + `selfcheck` + پشتیبان جایگزین می‌شود — **Setup دوباره اجرا نمی‌شود** و تونل/RustDesk/کلیدها دست نمی‌خورند. فاصلهٔ تلاش‌ها ۰، ۳۰ دقیقه، ۲، ۶، ۱۲ و ۲۴ ساعت؛ بعد از ۶ شکست (یا ۳ جایگزینیِ «موفق» که نسخه عوض نشد) می‌ایستد. دستی: `pc NAME update-agent`، `pc update-agents`. خاموش کردن: `touch /opt/pc-remote/out/no-auto-update`.
- **نامِ غلطِ کامپیوتر در کنترلر** کدِ خودش (`PCR-E118`) را دارد: نام‌های موجود و «منظورتان این بود؟» را می‌گوید و به `list` ارجاع می‌دهد (پیش‌تر `PCR-E190` ِ ناشناخته).
- **«از کی آفلاین»:** کامپیوتری که هیچ‌وقت بالا دیده نشده دیگر «از ساعتِ … آفلاین است» نمی‌شنود؛ می‌گوید «هیچ‌وقت آنلاین دیده نشده» (و آخرین تماسش با سرور). سطرِ «لاگ به سرور رفت ()» با پرانتزِ خالی هم درست شد.
- **راهنمای روی کامپیوتر** حالا فهرستِ کاملِ کدهای خطا را هم دارد (بازشدنی، آفلاین) و به `docs/ERRORS-fa.md` پیوند می‌دهد. `PC-Remote-Controller.bat` در اجرای اول کلاینتِ RustDesk را هم می‌گیرد (نه فقط با دکمهٔ «تصویر»). نصبِ RustDesk ممکن است قاعدهٔ فایروالِ ورودیِ خودش را بسازد؛ `diag` نامِ آن قاعده‌ها را هم می‌فرستد تا دیده شود.
- فایل‌های موقتِ `.tmp-*` ِ بازمانده از یک نوشتنِ قطع‌شده دیگر نمی‌مانند (`write_atomic` پاکشان می‌کند، `pc-watch` و `install.sh` قدیمی‌ها را جارو می‌کنند). آزمونِ `tests/win-protocol.ps1`: `PCR_FWD_PORT` را در سرآیند می‌گوید، ssh ِ تونلِ خودش را در پایان می‌بندد، و نامِ کامپیوتر را هر بار تازه می‌گیرد (و ثبتِ دوباره را هم می‌آزماید).

### اگر RustDesk از پیش روی آن کامپیوتر بود
همان نصب نگه داشته می‌شود؛ فقط تنظیمِ سرور/کلید و رمزِ دائمی عوض می‌شود (نسخهٔ قبلیِ `RustDesk2.toml` با پسوندِ `.before-pc-remote` کنارش می‌ماند). `remove` آن را برمی‌گرداند؛ و اگر RustDesk را همین ابزار نصب کرده باشد، برش می‌دارد.

## روی ویندوزِ مالک: کنترلر (`PC-Remote-Controller.bat`)

یک فایلِ `.bat` با PowerShell ِ WinForms (فارسی، راست‌به‌چپ، تیره). **بدونِ Administrator و بدونِ نصب**؛ حالتش در `%LOCALAPPDATA%\PCRemoteController` است (برداشتن = پاک کردنِ همان پوشه).

- **اجرای اول خودکار است:** ssh را پیدا می‌کند (نبود ⇒ نسخهٔ قابل‌حملِ سنجاق‌شده، بدونِ Administrator)، یک کلیدِ SSH مخصوصِ همین رایانه می‌سازد (کلیدِ خصوصی هرگز از این رایانه بیرون نمی‌آید) و بخشِ عمومیِ آن را با دعوتِ داخلِ فایل در سرور ثبت می‌کند. بعد کلیدش خودکار به همهٔ کامپیوترها می‌رسد، حتی آن‌هایی که آفلاین‌اند (هر کدام به‌محضِ روشن شدن و اولین گزارشِ عامل؛ `pc sync-keys` دستی لازم نیست).
- فهرستِ کامپیوترها (از سرور، با کاربرِ محدودِ `pcctl`): روشن/خاموش (و اگر خاموش است **از کی** و آخرین خطای گزارش‌شدهٔ خودش)، سلامت، وضعیتِ RustDesk، مسیرِ اتصال (مستقیم یا از راهِ سرور). سرور در دسترس نباشد آخرین فهرست با نشانهٔ «سرور در دسترس نیست» می‌ماند.
- «**عیب‌یابی**»: برای کامپیوترِ انتخاب‌شده از سرور می‌پرسد چه مشکلی هست و **به فارسی** می‌گوید: کد، چه شد، علت، چه کنید، چه نصب شود؛ و «تعمیر از راهِ دور» تعمیرهای امن را همان‌جا اجرا می‌کند. اگر سرور نرسد بررسی‌های محلی (ssh، کلید، اینترنت، سرور، پروکسی) را می‌گوید.
- «**تصویر (گرافیکی)**»: کلاینتِ RustDesk را (اگر روی این رایانه نیست، همان نسخهٔ سنجاق‌شده را از سرور با SHA-256 می‌گیرد و فقط در پوشهٔ خودش می‌گذارد) با «شناسه@سرورِ ما» و رمزِ آن کامپیوتر باز می‌کند. **تنظیماتِ RustDesk ِ خودِ شما بازنویسی نمی‌شود** (فقط یک پروندهٔ همتای جدا برای همین اتصال ساخته می‌شود). اگر RustDesk پیغامِ «Key mismatch» داد: دکمهٔ «RustDesk ِ من ← سرورِ ما» (یا `PC-Remote-Controller.bat rdsetup`، با RustDesk ِ بسته) فقط چهار گزینهٔ سرورِ ما را به RustDesk ِ شما می‌افزاید و نسخهٔ قبلی را پشتیبان می‌گیرد (`PCR-E114`).
- «**خط فرمان (SSH)**»: Windows Terminal (یا یک کنسول) با `ssh` از راهِ سرور به‌عنوانِ «پرش». **مسیرِ کامپیوترِ IP ثابت:** مستقیم فقط اگر خودِ همین رایانه هم به نشانیِ مستقیمِ آن برسد (یک اتصالِ TCP ِ ۳ ثانیه‌ای؛ سرور فقط می‌گوید «سرور می‌رسد»، که برای رایانهٔ شما کافی نیست)؛ وگرنه از تونل؛ و اگر تونل هم پایین بود، پرش از سرور به نشانیِ مستقیم (`pcr-NAME-via`). «وصل نشد» (مهلت/رد‌شدن) خودکار راهِ بعدی را امتحان می‌کند و فقط همان بار پیامِ `PCR-E117` را می‌دهد؛ «Permission denied» و خطای خودِ فرمان با راهِ دیگر امتحان نمی‌شود (فرمان هرگز دو بار اجرا نمی‌شود).
- «**انتقالِ فایل**» (scp، رفت و برگشت) و «**فرمانِ تکی**» (خروجی در همان پنجره) و «RDP» (ویندوزِ Pro، از تونل).
- بدونِ پنجره: `PC-Remote-Controller.bat list` ـ `screen NAME` ـ `run NAME فرمان` ـ `put NAME محلی راه‌دور` ـ `get NAME راه‌دور محلی` ـ `diagnose [NAME]` ـ `doctor NAME [--fix]` ـ `rdsetup` ـ `selftest [NAME]` ـ `dryrun` (بدونِ آرگومان: نمایشِ همهٔ دکمه‌ها؛ با `put|get|run|screen NAME …`: دقیقاً همان خطِ فرمانِ واقعی را فقط چاپ می‌کند، برای آزمودنِ مسیرِ دارای فاصله) ـ `shot FILE.png`؛ سوییچِ `nogui` هیچ پنجره/ترمینال/RustDesk ای باز نمی‌کند. مسیرِ دارای فاصله را در نقل‌قول بگذارید: `put NAME "C:\my files\a b.txt" "/tmp/my dir/x y.txt"`. اگر چند کامپیوتر روشن باشد `selftest` می‌گوید کدام را آزمود (برای انتخاب: `selftest NAME`). فهرست (با رمزِ RustDesk) روی دیسک فقط **رمزشده با DPAPI** ِ کاربرِ ویندوز (`computers.dat`) ذخیره می‌شود؛ هیچ‌جا متنِ ساده نیست.
- باطل کردنِ کنترلر: `pc ctl` و `pc ctl-remove ID` (کلید از سرور و از همهٔ کامپیوترهای آنلاین برداشته می‌شود).

## کار با کامپیوترها (روی سرور)

| دستور | کار |
|---|---|
| `pc` / `pc list [--gui] [--json]` | فهرستِ کامپیوترها (تونل، مسیرِ مستقیم، RustDesk: شناسه/آنلاین؛ `--gui` رمز را هم می‌گوید) و دعوت‌ها و کنترلرها |
| `pc NAME` | PowerShell ِ تعاملی با دسترسیِ Administrator (اول مستقیم اگر IP ثابت ثبت شده و جواب می‌دهد، وگرنه تونل) |
| `pc NAME run 'فرمان'` | اجرای یک فرمانِ PowerShell |
| `pc NAME put محلی راه‌دور` / `get راه‌دور محلی` | فرستادن/گرفتنِ فایل (راه‌دور مثلِ `C:/Users/USER/Desktop/x.txt`) |
| `pc NAME gui` | شناسه و رمزِ RustDesk ِ آن کامپیوتر و راهِ وصل شدن |
| `pc NAME rdp [پورت] [--enable] [--launch]` | فرمانِ `ssh -L` برای RDP از تونل (ویندوزِ Pro) |
| `pc NAME upgrade [ساعت]` | فایلِ راه‌اندازیِ تازه را روی کامپیوترِ قدیمی می‌فرستد و بی‌صدا اجرا می‌کند (RustDesk و… اضافه می‌شود) |
| `pc NAME update-agent` / `pc update-agents` | فقط «عامل» (`agent.ps1`) ِ نسخهٔ تازه را جایگزین می‌کند (SHA-256 + selfcheck + پشتیبان؛ Setup دوباره اجرا نمی‌شود). `pc-watch` همین را برای عاملِ قدیمیِ کامپیوترِ آنلاین خودکار می‌زند |
| `pc add-direct NAME HOST\|auto PORT [PORT_RUSTDESK]` / `pc del-direct NAME` | «حالتِ IP ثابت» را از سرور ثبت/برمی‌دارد |
| `pc invite [ساعت]` / `pc invite-ctl [ساعت]` | فایلِ راه‌اندازیِ تازه / فایلِ کنترلر |
| `pc revoke ID` | باطل کردنِ یک دعوت (کلید و فایلش) |
| `pc ctl` / `pc ctl-remove ID` / `pc sync-keys [NAME]` | کنترلرها؛ حذفِ یکی؛ رساندنِ کلیدها به کامپیوترها |
| `pc rd` | وضعیتِ سرورِ RustDesk: سرویس‌ها، کلید، پورت‌ها، ثبتِ شناسه، آنلاین‌پرسی، رلی |
| `pc doctor [NAME] [--fix] [--log] [--json]` | **تشخیصِ فارسی**: چه شده، علتِ احتمالی، چه باید کرد (با کد)؛ `--fix` تعمیرِ امنِ از راهِ دور؛ `--log` آخرین لاگِ فرستاده‌شدهٔ خودِ کامپیوتر؛ بدونِ نام: همهٔ کامپیوترها و نصب‌های ناقام |
| `pc errors [--md]` | فهرستِ کدهای خطا (`--md` = متنِ `docs/ERRORS-fa.md`) |
| `pc remove NAME` | فراموش کردنِ یک کامپیوتر (کلیدِ تونلش از کار می‌افتد؛ فقط تونلِ همان بسته می‌شود) |

## عیب‌یابی و کدهای خطا

هر مشکل یک **کد** دارد (`PCR-E0xx` روی کامپیوتر و عامل، `PCR-E1xx` در کنترلر، `PCR-E2xx` تشخیصِ سرور) و به فارسی می‌گوید: **چه شد، علتِ احتمالی، چه کنید، چه باید نصب شود (با لینک) و «درستش کن»** (تعمیری که برنامه خودش با یک کلیک انجام می‌دهد؛ بعضی‌ها بی‌پرسش هم اجرا می‌شوند). شبکه‌ای که قطع شود با صبرِ فزاینده دوباره امتحان می‌شود. خطای ناشناخته **مرحله + پیامِ اصلی + مسیرِ لاگ** را نشان می‌دهد (`PCR-E090` / `PCR-E190`).

- **فهرستِ کاملِ کدها:** [`docs/ERRORS-fa.md`](docs/ERRORS-fa.md) (کد ⇒ معنی ⇒ چه کنید ⇒ چه نصب شود)؛ روی سرور هم `pc errors`.
- **روی کامپیوتر:** پیام روی صفحه و در پنجره می‌آید؛ لاگ: `C:\ProgramData\PCRemote\logs\setup.log` / `agent.log` (چرخشی). «بررسی و تعمیر (همین الان)» یا `PC-Remote-Setup.bat repair`.
- **روی سرور:** `pc doctor NAME` تشخیصِ فارسی؛ `pc doctor NAME --fix` تعمیرِ از راهِ دور؛ `pc doctor NAME --log` لاگِ خودِ کامپیوتر؛ `pc` سلامت و آخرین خطای هر کامپیوتر را در فهرست دارد.
- **روی رایانهٔ مالک:** دکمهٔ «عیب‌یابی» در کنترلر (یا `diagnose NAME`). کامپیوترِ آفلاین «از کی» و آخرین خطایش را نشان می‌دهد.

متداول‌ترین‌ها:

| کد | یعنی | چه کنید |
|---|---|---|
| `PCR-E004` | دسترسیِ مدیر داده نشد | راست‌کلیک ▸ Run as administrator ▸ Yes (یا «درستش کن») |
| `PCR-E007` / `PCR-E009` | اینترنت یا سرور در دسترس نیست | اینترنت/VPN/پروکسی را ببینید، شبکهٔ دیگری (هات‌اسپات) امتحان کنید |
| `PCR-E011` | آنتی‌ویروس چیزی را مسدود کرد | «درستش کن» پوشه‌ها را در Defender مستثنی می‌کند |
| `PCR-E015` / `PCR-E016` | OpenSSH نیست / نصب نشد | «درستش کن»؛ دستی: تنظیمات ▸ ویژگی‌های اختیاری ▸ OpenSSH |
| `PCR-E019` | sshd بالا نمی‌آید | «درستش کن» (خودکار هم تعمیر می‌شود) |
| `PCR-E036` / `PCR-E037` | RustDesk در سرورِ ما آنلاین نیست / کلیدش نمی‌خواند | عامل خودش تنظیم و ثبتِ دوباره می‌کند؛ `pc doctor NAME --fix` |
| `PCR-E041` | IP از بیرون در دسترس نیست (پشتِ NAT) | کاری لازم نیست؛ تونل و رلی کار می‌کنند |
| `PCR-E108` / `PCR-E201` | کامپیوتر آفلاین است | روشن شدنش را صبر کنید؛ `pc doctor NAME` از کی (یا «هیچ‌وقت آنلاین دیده نشده») و آخرین خطا را می‌گوید |
| `PCR-E024` / `PCR-E029` | پورتِ تونل در دستِ نشستِ قدیمیِ سرور است / تونل همین الان وصل نیست | کاری لازم نیست؛ تونل خودش وصل می‌شود، سرور نشستِ گیرکرده را می‌بندد و عامل فقط در گیرکردنِ واقعی و با backoff ssh ِ خودش را دوباره می‌اندازد |
| `PCR-E051` | فایروالِ ویندوز خاموش است (قاعده ساخته نشد) | نگران نباشید؛ تونل کار می‌کند. «حالتِ IP ثابت» را بخواهید سرویسِ فایروال را روشن کنید |
| `PCR-E062` | به‌روزرسانیِ خودکارِ عامل شکست خورد | کاری لازم نیست (نسخهٔ فعلی می‌ماند)؛ `pc NAME update-agent` |
| `PCR-E118` | نامِ کامپیوتر در فهرست نیست | `PC-Remote-Controller.bat list` و نامِ دقیق |
| `PCR-E114` | RustDesk «Key mismatch» داد | کنترلر ▸ «RustDesk ِ من ← سرورِ ما» |

## آزمون‌ها

- **سرور:** `bash selftest.sh` ← یک «کامپیوترِ ساختگی» (sshd ِ موقت) و یک «کنترلرِ ساختگی» می‌سازد و می‌آزماید: hbbs/hbbr (پورت‌ها، ثبتِ شناسه، آنلاین‌پرسی، رلی)، دعوت، ثبت، تونل، `pc run/put/get`، ثبتِ RustDesk (شناسهٔ ساختگی با یک حلقهٔ «نبض» آنلاین می‌ماند؛ hbbs هر شناسه را فقط ≈۳۰ ثانیه آنلاین می‌داند و کلاینتِ واقعی هر چند ثانیه دوباره ثبت می‌کند)، حالتِ IP ثابت (مستقیم و بازگشت به تونل)، کنترلر (ثبت، list، پرش، scp، محدودیت‌ها)، آزمونِ زنده (هم حالتِ «ناقص» هم کامل) و نگهبانش، ردِّ درخواست‌های نابجا، کلیدِ میزبانِ جعلی. روی جعبهٔ آزمایش و سرورِ زنده بخشِ **۷c (نسخهٔ ۲.۲)** هم دارد: ثبتِ دوباره (با کلیدِ میزبانِ همان، ثبتِ دستیِ بی‌برچسب، کلیدِ عوض‌شده و بسته شدنِ نشستِ قدیمی)، فایل‌های عامل از کانالِ کامپیوتر، تونلِ گیرکرده در برابرِ سالم، به‌روزرسانیِ عامل (هل دادن، backoff، شکست، راهِ stdin، کلیدِ خاموشی)، «از کی آفلاین» و نوشتنِ اتمی (کلاً ≈۱۶۰ بررسی؛ دو بررسیِ فقط-زنده: کاربرِ `pcctl` و قاعدهٔ sudo) — شاملِ کانالِ خودِ کامپیوتر (`health/diag/probe`)، `pc doctor` و **`pc doctor --fix` (اجرای واقعیِ سه تعمیرِ از راهِ دور روی کامپیوترِ ساختگی)**، `pc errors`، ثبتِ نشانیِ کنترلر و `direct_allow`، پرش از سرور به نشانیِ مستقیم، و اینکه آزمون‌ها فایلی در `/tmp` باقی نمی‌گذارند.
- **جعبهٔ آزمایش** (بدونِ دست زدن به سرورِ زنده): `bash tests/sandbox.sh all` ـ کاربران و sshd و hbbs/hbbr ِ آزمایشی روی پورت‌های دیگر.
- **ویندوز، بی‌نصب و بی‌پنجره:** `powershell -File tests\check-windows.ps1 -Work C:\temp\pcr` (تجزیهٔ PowerShell ِ هر دو فایل + توضیحِ فارسی برای هر تابع)؛ `tests\unit-windows.ps1` (تابع‌های خالص: `Tunnel-Plan` با backoff، `Tunnel-LogSegment/LogState`، `Test-TunnelCmdline`، `Unconfigured-Text`، `Parse-Version`، …)؛ `tests\inject-windows.ps1 -Bat … -Area setup|controller` (**هر کدِ خطا تزریق می‌شود** و پیامِ فارسی/«چه نصب شود»/«درستش کن» سنجیده می‌شود، به‌علاوهٔ سناریوهای ۲.۲: تونلِ گیرکرده، خطِ قطع، backoff، فایروالِ خاموش، لاگِ BOM، به‌روزرسانیِ عامل، `remove`؛ نشانیِ سرور از خودِ فایل خوانده می‌شود؛ همه در `dryrun nogui`)؛ `tests\ctl-rdconfig.ps1`؛ `PC-Remote-Setup.bat dryrun nogui`؛ `tests\win-protocol.ps1` (پروتکلِ شبکهٔ فایلِ راه‌اندازی با `ssh.exe` ِ واقعیِ ویندوز علیه سرورِ آزمایشی `tests/standin.sh`). هیچ‌کدام چیزی نصب نمی‌کنند و هیچ پنجره‌ای باز نمی‌کنند.
- **زنده، دو ماشینه:** `bin/live-test.sh [NAME]` (پیش‌فرض: محتوای `out/live-test.target`، یا `PCR_LIVE_TARGET`، یا تنها کامپیوترِ ثبت‌شده؛ نامِ هیچ کامپیوتری در کد نیست): تونل، PowerShell/Administrator، انتقالِ فایل با SHA-256، کنترلرِ موقت از راهِ پرش، RustDesk (ثبت، آنلاین، سرویسِ ویندوز)، مسیرِ مستقیم، RDP، `pc rd`. `pc-live-test.timer` هر ۲ دقیقه می‌بیند تونلِ آن کامپیوتر بالا آمده یا نه و **یک بار** اجرایش می‌کند؛ نتیجه در `out/live-test.log`. اگر RustDesk هنوز روی آن کامپیوتر نیست، فقط وقتی فایلِ `out/live-test.upgrade` باشد خودش `pc NAME upgrade` را می‌زند؛ وگرنه فقط گزارش می‌کند (نصب روی کامپیوترِ مالک بی‌اجازه انجام نمی‌شود) و آزمون **«ناقص»** حساب می‌شود (کدِ خروج ۳؛ `INCOMPLETE` در لاگ): «تک‌نوبتی» مصرف نمی‌شود و نگهبان وقتی RustDesk روی آن کامپیوتر ثبت شد (یا `out/live-test.upgrade` ساخته شد، یا ۶ ساعت گذشت) دوباره اجرایش می‌کند؛ فقط اجرای کامل (کدِ ۰) `out/live-test.done` را می‌نویسد. برای اجرای دوباره از صفر: `rm out/live-test.done out/live-test.state`.

## برداشتن

- **روی کامپیوتر:** `PC-Remote-Setup.bat remove` (یا دکمهٔ «برداشتن» در پنجرهٔ کنترل). کارِ تونل، پردازشِ ssh ِ تونل (فقط خودِ ما)، خط‌های کلیدِ مدیر و کنترلر، قاعده‌های فایروالِ IP ثابت، و پوشهٔ `C:\ProgramData\PCRemote` را پاک می‌کند، بلوکِ ما را از `sshd_config` برمی‌دارد و `DefaultShell` ِ OpenSSH و قاعدهٔ پیش‌فرضِ `OpenSSH-Server-In-TCP` را به حالتِ قبل برمی‌گرداند، RustDesk را به حالتِ پیش از این برمی‌گرداند (اگر این ابزار نصبش کرده، حذفش می‌کند) و سرورِ OpenSSH را متوقف و «دستی» می‌کند. پوشهٔ **PC Remote** روی Public Desktop را اگر نخواستید خودتان پاک کنید.
- **روی رایانهٔ مالک:** پوشهٔ `%LOCALAPPDATA%\PCRemoteController` را پاک کنید و روی سرور `pc ctl-remove ID`.
- **روی سرور:** `pc remove NAME`.
- **کلِ ابزار از سرور:**
  ```
  systemctl disable --now pc-hbbs pc-hbbr pc-live-test.timer pc-watch.timer
  rm /etc/systemd/system/pc-hbbs.service /etc/systemd/system/pc-hbbr.service /etc/systemd/system/pc-live-test.service /etc/systemd/system/pc-live-test.timer /etc/systemd/system/pc-watch.service /etc/systemd/system/pc-watch.timer /etc/systemd/system/pc-agent-update.service
  ufw delete allow 21115:21117/tcp; ufw delete allow 21116/udp
  rm /etc/ssh/sshd_config.d/61-pc-remote.conf /etc/sudoers.d/pc-remote /usr/local/bin/pc; systemctl reload ssh
  userdel -r pcremote; userdel -r pcenroll; userdel -r pcctl; userdel pcrd; rm -r /var/lib/pc-rustdesk
  ```

## امنیت، خلاصه

- کامپیوتر هیچ پورتی باز نمی‌کند (مگر «حالتِ IP ثابت» را خودتان روشن کنید: آن‌وقت فقط همان پورت، فقط کلید، و در صورتِ تمایل فقط از آدرس‌های داده‌شده). تونل از خودِ کامپیوتر شروع می‌شود و sshd ِ ویندوز پیش‌فرض فقط روی `127.0.0.1` است، فقط با کلید.
- کلیدِ تونلِ هر کامپیوتر فقط پورتِ خودش را روی `127.0.0.1` ِ سرور می‌تواند باز کند و شِل ندارد.
- کلیدِ دعوتِ کامپیوتر فقط این کارها را می‌تواند: ثبتِ یک کامپیوتر، بررسیِ تونل، ثبتِ شناسه/رمزِ RustDesk ِ یک کامپیوترِ ثبت‌شده، اعلامِ حالتِ IP ثابت، و گرفتنِ بسته‌های ویندوز. کامپیوترِ ثبت‌شده را فقط خودش (همان کلیدِ میزبان) می‌تواند دوباره ثبت کند؛ فایلِ کپی‌شده جایش را نمی‌گیرد.
- کلیدِ دعوتِ کنترلر فقط می‌تواند یک کنترلر ثبت کند. کلیدِ کنترلر فقط `list/ping/rustdesk-exe` را اجرا می‌کند و فقط به پورتِ تونلِ کامپیوترهای ثبت‌شده «پرش» می‌کند؛ نه شِل، نه forwardِ معکوس. توجه: چون کلیدِ کنترلر روی کامپیوترها Administrator است، رایانهٔ مالک هم باید امن بماند؛ هر وقت لازم شد `pc ctl-remove`.
- RustDesk فقط به سرورِ خودمان وصل است و سرورِ ما فقط کلاینتی را می‌پذیرد که کلیدش را دارد (`-k _`)؛ دسترسی فقط با رمزِ دائمیِ ۱۶ حرفیِ تصادفی (روی خودِ کامپیوتر ساخته می‌شود، در سرور فقط نزدِ root در `nodes/` و با `pc list --gui` دیده می‌شود)؛ اتصال در پنجرهٔ RustDesk ِ کامپیوتر دیده می‌شود. پیمایشِ شبکهٔ محلی و ثبت در سرورِ عمومیِ RustDesk خاموش است.
- کلیدِ میزبانِ هر کامپیوتر در `/root/.ssh/pc_known_hosts` سنجاق می‌شود (هرگز `accept-new`)؛ کنترلر هم کلیدِ سرور و کامپیوترها را سنجاق می‌کند.
- پوشه‌های `nodes/`، `invites/`، `ctl/`، `out/` و فایلِ `invites.json` (وضعیتِ زنده، کلیدها و رمزها) فقط روی سرور می‌مانند و در `.gitignore` هستند؛ `bin/check-public.sh` جلوی هر رازی را در گیت می‌گیرد.
- ⚠ مدیرِ (root) ِ سرور روی هر کامپیوترِ ثبت‌شده Administrator است و رمزِ RustDesk ِ همه را می‌بیند؛ پس سرور را امن نگه دارید.

### اگر فایلِ راه‌اندازی لو رفت یا جایی عمومی گذاشته شد

۱. `pc` را بزنید و ببینید کامپیوترِ (یا کنترلرِ) ناشناسی ثبت نشده باشد (اگر بود: `pc remove NAME` / `pc ctl-remove ID`).
۲. `pc revoke <شناسه>` ← کلیدِ دعوت و فایلِ آن همان لحظه از کار می‌افتد. کامپیوترهایی که پیش‌تر ثبت شده‌اند ادامه می‌دهند (آن‌ها کلیدِ تونلِ خودشان را دارند، نه کلیدِ دعوت).
۳. با `pc invite` یک فایلِ تازه بسازید. توجه: پاک کردنِ فایل از آخرینِ نسخهٔ یک مخزن آن را از **تاریخچهٔ** مخزن پاک نمی‌کند؛ کلیدی که یک بار عمومی شده را همیشه لو‌رفته بدانید.

### محدودیت‌های شناخته‌شده

- جلسهٔ کاملِ RustDesk (دو سرِ واقعی) روی ویندوزِ واقعی باید با `bin/live-test.sh` ببینید؛ روی یک رایانه با یک کاربرِ ویندوز نمی‌شود دو RustDesk ِ مستقل اجرا کرد (پیکربندیِ کاربر مشترک است). به همین دلیل «تصویر» در کنترلر با پروندهٔ همتای جدا وصل می‌شود؛ اینکه RustDesk ِ مالک آن را می‌خواند فقط روی ویندوزِ واقعی با پنجره دیده می‌شود (وگرنه `rdsetup`).
- پنجره‌های فارسیِ خطا/خلاصه/کنترل در آزمونِ خودکار فقط چاپ می‌شوند (رایانهٔ مالک مزاحم نمی‌شود)؛ ظاهرشان را آزمونِ زنده روی کامپیوترِ هدف نشان می‌دهد.
- «حالتِ IP ثابت» به IPِ عمومیِ واقعی و پورتِ بازِ مودم/فایروالِ شبکه نیاز دارد (ما فقط فایروالِ ویندوز را تنظیم می‌کنیم).

### یادداشتِ جدا شدن از NMarketing

تا ۱۴۰۵/۰۸/۲۶ یک نسخه از فایلِ راه‌اندازی همراهِ بستهٔ به‌روزرسانیِ NMarketing و مخزنِ عمومیِ آن هم می‌رفت. حالا از NMarketing جدا شده و فقط از همین مخزن + دستِ مدیر می‌آید؛ آن نسخه‌های قدیمی در تاریخچهٔ آن مخزن می‌مانند؛ به همین دلیل دعوتِ آن‌ها در همان روز (۱۴۰۵/۰۸/۲۶) باطل شد (`pc revoke`) و یک فایلِ تازه ساخته شد. کلیدِ دعوتِ باطل‌شده دیگر هیچ کاری نمی‌کند.

مستنداتِ فنی: `docs/ARCHITECTURE-fa.md` (معماری) و `docs/FILES-fa.md` (فهرستِ فایل‌ها).

</div>

---

<a id="english"></a>

## English

### What it is

PC Remote is a **standalone** tool (independent of NMarketing, InstAI or any other project) that puts the owner's Windows computers within reach of the server administrator as if they were servers: **a full graphical desktop and a command line, each both with a fixed IP and with a changing IP**.

| | Changing IP (the default, no configuration) | Fixed IP (optional, off by default) |
|---|---|---|
| **Command line (SSH, PowerShell as Administrator) + files** | a reverse SSH tunnel: the computer connects out to the server; `pc NAME` goes through it | the computer's sshd also listens on a port of your choice (keys only; the firewall rule is for that port only and optionally for a few source addresses). `pc NAME` goes direct when it answers, otherwise through the tunnel |
| **Graphical desktop** | RustDesk connected to **our own server** (hbbs/hbbr on this VPS): the computer connects out, the picture is relayed by the server | RustDesk's own "direct IP access" on a port of your choice (with a firewall rule); otherwise the relay again |

Nothing is opened to the internet or to the computer's LAN unless you switch the fixed-IP mode on.

### Quick owner guide

1. **On the server**, once: `git clone https://github.com/maniUZqqz/Remote-d.git /opt/pc-remote && cd /opt/pc-remote && sudo bash install.sh`.
2. `pc invite 720` makes the computers' setup file (30 days); `pc invite-ctl 720` makes the *controller* file for your own PC. Fetch both **privately** (`scp`); never put them on GitHub.
3. **On each computer** run `PC-Remote-Setup.bat` ("Yes"). **One double-click does everything:** it first checks the computer (Windows, PowerShell, disk, clock, internet, the server, antivirus, proxy/VPN, other SSH servers), installs what is missing (OpenSSH, RustDesk) with fall-backs, makes the permanent RustDesk password on the computer itself, detects whether the IP is fixed or changing, runs an end-to-end self-test and prints a **Persian summary**; it also installs a self-repair agent that checks and repairs everything every 5 minutes. A problem is explained in Persian with a **code (`PCR-Exxx`)**, what happened, the likely cause, what to do, what to install and a "fix it" button. `PC-Remote-Setup.bat dryrun` shows what it would do (nothing is changed).
4. **On your own PC** run `PC-Remote-Controller.bat` (no Administrator, nothing installed): the computers with online/offline and the buttons "Screen (graphical)", "Command line (SSH)", "File transfer", "One command" (and RDP for Windows Pro).
5. **From the server:** `pc` (list, with health, last error and since-when-offline per computer), `pc NAME` (PowerShell as Administrator), `pc NAME gui` (RustDesk ID + password), `pc list --gui`, **`pc doctor NAME`** (Persian diagnosis: what is wrong, the cause, what to do; `--fix` repairs remotely).
6. **Fixed IP:** on the computer `PC-Remote-Setup.bat direct ssh=2222 rd=21118 from=ADDR1,ADDR2` (or the control window's "fixed-IP mode"); or from the server `pc add-direct NAME HOST 2222 21118`. Back: `PC-Remote-Setup.bat direct off` or `pc del-direct NAME`.
   **The direct-mode firewall** admits only the server by default; the computer's agent also takes the last addresses of the owner's own computers (the controllers the server knows) from the `health` reply every 5 minutes and adds them to the same rules (SSH and direct RustDesk), so the owner's PC can connect directly too. An explicit `from=...` list stays as typed; `ctl=off` switches the automatic addition off. Until it is added the controller simply goes through the tunnel (or, if the tunnel is down, jumps through the server to the direct address): nothing to do.
7. **Live test** when the real computer comes online: `bin/live-test.sh NAME` (it also runs once by itself, see below).

### Server install

Needs Ubuntu 22.04+, root, and `openssh-server`, `python3`, `sudo`, `curl`, `unzip`, `systemd` (and `ufw` if you use a firewall).

```bash
git clone https://github.com/maniUZqqz/Remote-d.git /opt/pc-remote
cd /opt/pc-remote && sudo bash install.sh
```

`install.sh` is idempotent. It sets up: user `pcremote` (tunnel only, no shell; each computer's key may only open ITS port on the server's `127.0.0.1`); user `pcenroll` (the invitation keys inside the files log in as it and may only run `bin/pc-enroll`, through one narrow sudo rule); user `pcctl` (the owner's controller keys: only `bin/pc-ctl` - list / ping / fetch the RustDesk client - and jumping to the computers' tunnel ports, no shell); user `pcrd` (runs the RustDesk servers; data in `/var/lib/pc-rustdesk`, mode 700); **the RustDesk server** (`pc-hbbs` + `pc-hbbr`, systemd services with a 96 MB memory cap each, key-only `-k _`; the unmodified official `rustdesk-server 1.1.16`, AGPL-3.0, SHA-256 pinned in `bin/pins.env`; its public key goes into the files); **ufw** rules `21115:21117/tcp` and `21116/udp` (the web-client ports 21118/21119 stay closed); the sshd drop-in `/etc/ssh/sshd_config.d/61-pc-remote.conf` and `/etc/sudoers.d/pc-remote`; the admin key `/root/.ssh/pc_admin` that `pc` uses and `/root/.ssh/pc_known_hosts` where each computer's host key is pinned; the `pc` command; the Windows packages in `windows/` (not in git; downloaded once from the official releases and checked against the SHA-256 in `bin/pins.env`): OpenSSH for Windows and the RustDesk Windows client (mirrored on the server because GitHub is slow from Iran); the live-test timer (`pc-live-test.timer`); and a pre-commit hook (`bin/check-public.sh`) that refuses keys, passwords or invitation files.

The server address is `PCR_PUBLIC_HOST` (default in `bin/pcrlib.py`). Versions and SHA-256 of everything external are only in `bin/pins.env`.

### Making the files (`pc invite`, `pc invite-ctl`)

```bash
pc invite 720        # a computer's setup file, valid 720 h (30 days); no number = 72
pc invite-ctl 720    # the owner's controller file
# -> /opt/pc-remote/out/PC-Remote-Setup-<id>.bat   and   .../PC-Remote-Controller-<id>.bat
```

Run the setup file once on each computer (one file serves any number of computers until it expires). The controller file is for the owner's own PC and has its own invitation (it can only enrol a controller, never a computer).

> **These files are secrets.** Each embeds a *private invitation key*: whoever holds it can register a computer (or a controller) on your server until it expires.
> - **Never put them on GitHub (or any public repository), a public channel or a shared folder.** `out/` is root-only and in `.gitignore`, and the pre-commit hook refuses them.
> - **Hand them over privately:** `scp root@<server>:/opt/pc-remote/out/PC-Remote-Setup-<id>.bat .`, or, to an already enrolled computer, `pc NAME put /opt/pc-remote/out/PC-Remote-Setup-<id>.bat C:/Users/<user>/Desktop/PC-Remote-Setup.bat`.
> - Keep the validity short and revoke the invitation once your computers are registered: `pc revoke <id>`.

### On Windows: the computer (`PC-Remote-Setup.bat`)

1. Double-click it and answer "Yes" (Administrator rights are needed). Windows must have `ssh.exe` (Windows 10/11 usually does; otherwise Settings > Apps > Optional features > "OpenSSH Client").
2. It first runs a **pre-flight** [0] and then goes through nine steps, printing each: [1] OpenSSH server (the Windows feature, or the package from the server) - [2] only on `127.0.0.1`, keys only - [3] tunnel key - [4] registering with the server - [5] the administrator keys (the server's and the controllers') - [6] the tunnel as a scheduled task (`\PCRemote\PC Remote tunnel`, SYSTEM, from start-up, reconnects if it drops) - [7] **RustDesk** (silent install of the pinned client mirrored on the server, SHA-256 checked; configured for our server and key only; a random 16-character permanent password made on the computer; service mode, so it works before login and after a reboot; the ID and password are sent to the server) - [8] **IP type detection** (the server tests, with a short temporary listener, whether it can reach this computer from the internet: reachable => the direct mode is offered; behind a router => tunnel and relay, which work with any IP change; both routes always exist) and the fixed-IP mode (off by default) - [9] the self-repair agent. At the end an **end-to-end self-test** (tunnel up, sshd answers through the server, RustDesk registered with our server, unattended password set) and a Persian summary: what works, the computer's name on the server, where the password is, how to connect.
3. Afterwards a folder **PC Remote** and a Persian guide (`PC Remote - Guide.html`) appear on the Public Desktop. The folder holds a copy of the setup file and `PC Remote.bat`, which opens the control window: status (tunnel, service, RustDesk and its ID), connect now / disconnect now, start with Windows, **fixed-IP mode** (SSH port, RustDesk port, "only from these addresses"), show the guide, set up / repair, and remove.

   Note: that copy also contains the invitation key and is readable by every user of that computer. When you are done, revoke the invitation with `pc revoke` (the installed tunnel runs on the computer's own key; only "set up / repair" then needs a fresh file, and the computer can no longer announce the fixed-IP mode to the server - do that by hand with `pc add-direct NAME auto PORT`).
4. Command-line options of the file: `setup`, `silent`, `nogui` (no window/browser/UAC dialog ever; for tests), `user=NAME`, `direct ssh=2222 rd=21118 from=1.2.3.4,5.6.7.8`, `direct=auto`, `direct off`, `repair` (check and repair now), `health`, `diag` (send log + diagnostics to the server), `panel`, `guide`, `remove`, `selfcheck` (side-effect free: only prints `PCR-SELFCHECK-OK <version>`, to show that this computer's PowerShell can load the file; the agent update tests a new file with it before swapping), and **`dryrun`** (every action is only printed; nothing is installed or changed).
5. The tool's files live in `C:\ProgramData\PCRemote` (readable by Administrators and SYSTEM only); the (rotated) logs in `C:\ProgramData\PCRemote\logs`. On an error, and every 5 minutes while something is wrong, the log and diagnostics are also sent to the server so that `pc doctor NAME` can show them.

#### Self-repair (the "agent")

The task `\PCRemote\PC Remote health` (1 minute after start-up and every 5 minutes) checks the sshd service, the tunnel (and its task), the administrator login through the tunnel, the RustDesk service, its settings and its registration with our server, the fixed-IP firewall rule, the clock and the disk. It repairs what it can (restart services, re-create the tunnel, re-register RustDesk, resynchronise the clock ...) and reports to the server; the reply carries the controllers' keys (a newly enrolled controller reaches offline computers by itself). By hand: "check and repair now" in the control window, or `PC-Remote-Setup.bat repair`.

#### v2.2: what the first real install taught us (a home computer on a line with about 35% packet loss)

- **A healthy tunnel is never restarted.** The agent reads from `tunnel.log` only the lines **after the last "connecting"** (stale "remote port forwarding failed" lines used to produce a false `PCR-E024` and a restart every 5 minutes). Only when the tunnel is **really stuck** (our ssh process exists, is older than 3 minutes, has an established TCP connection, its log is quiet, yet the server cannot get through; two checks in a row) does it restart **only the PC Remote tunnel's own ssh**, waiting 10, 20, 40 and then 60 minutes between restarts (`PCR-E029`). "The line is down" (the server does not answer at all = `PCR-E009`), "the session ended" (`Timeout, server ... not responding`; the `tunnel.cmd` loop reconnects after 16 s) and "the port is still held by the server's old session" (`PCR-E024`) need no restart and cause none.
- **Only its own ssh:** our tunnel is recognised only by "our tunnel key after `-i` plus a `-R`" in the `ssh.exe` command line (`Test-TunnelCmdline`). No other ssh - the owner's own fallback tunnel, hand-made sessions - is killed any more, neither by the repair nor by `remove`. `sshd` is only rewritten when the administrator login was refused because of a **key/permission** problem; a network timeout (a lossy line) never restarts the sshd service (the owner's live sessions survive).
- **Server side:** if a tunnel-user sshd session holds the `-R` port but the SSH banner does not come back (forwarded connections are reset), `pc-watch` closes **only that session** after 3 checks in a row (about 6 minutes; the banner is retried with an 8 s timeout), at most once per 15 minutes (`PCR-E210` in `pc doctor`). Never a session that answers, never a process that is not a tunnel-user sshd.
- **Lossy line:** `tunnel.cmd` now has `ServerAliveInterval=20 x ServerAliveCountMax=15` (5 minutes) and `TCPKeepAlive` (it was 30 x 3 = 90 s and killed the session with "Timeout, server ... not responding"). Server: `ClientAliveInterval 30 x ClientAliveCountMax 10` for `pcremote` (`install.sh` now writes 10, not 3; the live server already had 10 and its file is byte-for-byte identical, so nothing is reloaded). The server's own ssh to the computers uses `ServerAliveCountMax=10`. An old agent rewrites `tunnel.cmd` once (stopping the tunnel task and only our own ssh); the setup does not have to be run again. The log + diagnostics for the same error go to the server at most once an hour.
- **Windows Firewall service off** (`MpsSvc` stopped): "There are no more endpoints available from the endpoint mapper" is no longer the unknown `PCR-E090`; it is `PCR-E051` with Persian guidance. The IP test goes on without its temporary firewall rule (nothing blocks it when the firewall is off); the fixed-IP mode is **not** switched on while the firewall is off (the direct port cannot be limited to the server without it) and `sshd_config` is left untouched first.
- **Logs are UTF-8 with BOM** (they had no BOM; Windows `Get-Content` read them as ANSI, so the Persian text - and the log sent to the server - became "Ø³Ø±ÙˆØ±..."; `Tail-File` now uses `-Encoding UTF8` and an old BOM-less log is rewritten with a BOM). The console is UTF-8 and, if the output is redirected to a **file** (`PC-Remote-Setup.bat setup > out.txt`), a UTF-8 BOM starts it so that Notepad shows the Persian text correctly (no BOM for pipes/ssh).
- **The OpenSSH default shell becomes PowerShell** (`HKLM:\SOFTWARE\OpenSSH\DefaultShell`): this used to happen silently. It is now said in the **final summary** and in the **HTML guide** (the card "default SSH shell..."), the previous value is kept in `ssh-prior.json`, and `remove` puts it back - together with our block in `sshd_config` (your own edits stay) and the stock `OpenSSH-Server-In-TCP` rule. **How to write remote commands:** everything sent with `pc NAME run '...'` is **PowerShell**, not cmd: `pc NAME run 'Get-Service sshd'`, `pc NAME run 'Get-ChildItem C:\Users'`; in PowerShell 5.1 use `;` instead of `&&`; give a cmd command as `pc NAME run 'cmd /c "dir C:\"'`; quote paths with spaces; in `pc NAME put/get` write Windows paths with forward slashes (`C:/Users/...`). (A 2.1 install has no `ssh-prior.json`: `remove` leaves the PowerShell shell as it is.)
- **A new computer never takes a port that another tunnel key line holds** (found on the first live integration: the stand-in of `selftest.sh` got port 22303, which is the owner's own fallback tunnel `gpu-fallback:...`, and the enrolment dropped that line). `pcrlib.alloc_tunnel_port` skips the ports of registered computers, the `permitlisten` port of EVERY key line of the tunnel user and any port something listens on; enrolment drops only the line of the computer being enrolled. `selftest.sh` section 4 and a pure allocator check cover it.
- **Enrolling again over a registered computer** (a reinstall after `remove`, or an earlier hand registration with the same host key): the old tunnel line - tagged `pc:NAME` or (hand registration) only carrying that port's `permitlisten` - is **replaced**, no duplicate remains, an old session of a changed key is closed so the new key can take the port, and the user is told (`PCR-E042`, informational). A different host key is still refused.
- **Automatic agent update:** the `health` reply carries the server's agent version and SHA-256. An agent >= 2.2 that sees a newer version fetches `agent-ps1` on its own channel, checks the SHA-256, tests it with `selfcheck` (a side-effect-free run that only says this computer's PowerShell can load the file), keeps the old one as `agent.prev.ps1` and swaps (it also refreshes `PC-Remote-Setup.bat` in the Public Desktop folder); a failure is `PCR-E062` and the working file stays. For an older agent (2.1, which has no such logic) **the server pushes:** every 2 minutes `pc-watch` sees which online computer reports an older agent and starts `pc-agent-update.service` (one at a time), which runs `pc NAME update-agent`: only `agent.ps1` goes over, **gzipped and base64-encoded in small pieces of about 12,000 characters, one short ssh each, every piece retried, pieces that already arrived are not sent again and the next attempt resumes from them** (the first version sent the 278 KB file in one go; on the real home line with about 35% packet loss three automatic pushes failed with `Broken pipe`) and is swapped with SHA-256 + `selfcheck` + a backup - **the setup is not run again** and the tunnel/RustDesk/keys are untouched. Attempts are 0, 30 minutes, 2, 6, 12 and 24 hours apart; it stops after 6 failures (or 3 "successful" swaps that did not change the version). By hand: `pc NAME update-agent`, `pc update-agents`. Switch off: `touch /opt/pc-remote/out/no-auto-update`.
- **A mistyped computer name in the controller** has its own code (`PCR-E118`): it lists the names that exist and a "did you mean" hint, and points to `list` (it used to be the unknown `PCR-E190`).
- **"Offline since":** a computer that was never seen up no longer reads "offline since <time>"; it says "never seen online" (and its last contact with the server). The empty parentheses after the log upload line are fixed too.
- **The guide on the computer** now holds the full error-code table (collapsible, offline) and links to `docs/ERRORS-fa.md`. The controller's first run also fetches the RustDesk client (not only when "Screen" is pressed). The RustDesk installer may add its own inbound firewall rule; `diag` now lists such rules so that it can be seen.
- Leftover `.tmp-*` files of an interrupted atomic write no longer stay (`write_atomic` removes them; `pc-watch` and `install.sh` sweep old ones). `tests/win-protocol.ps1` documents `PCR_FWD_PORT` in its header, stops its own tunnel ssh at the end and uses a fresh computer name per run (and tests re-enrolment).

If RustDesk is already on that computer, the install is kept; only the server/key settings and the permanent password change (the previous `RustDesk2.toml` stays next to it as `.before-pc-remote`; `remove` puts it back, and uninstalls RustDesk only if this tool installed it).

### On the owner's Windows: the controller (`PC-Remote-Controller.bat`)

One `.bat` with an embedded PowerShell WinForms window (Persian, right-to-left, dark). **No Administrator rights, nothing installed**; its state is in `%LOCALAPPDATA%\PCRemoteController` (remove = delete that folder).

- **The first run sets itself up:** finds `ssh` (else the pinned portable build, no Administrator needed), makes an SSH key for this PC only (the private key never leaves it) and registers the public part with the invitation inside the file. The key then reaches every computer by itself, offline ones as soon as they are on and report (no manual `pc sync-keys`).
- The list of computers (asked from the server as the restricted user `pcctl`): online/offline (and, if offline, **since when** and the computer's own last reported error), health, RustDesk state, route (direct or through the server). If the server cannot be reached the last list is shown, marked as such.
- **Diagnose:** asks the server what is wrong with the chosen computer and tells it **in Persian**: code, what happened, cause, what to do, what to install; "repair remotely" runs the safe repairs there. If the server cannot be reached it reports the local checks (ssh, key, internet, server, proxy).
- **Screen (graphical):** starts the RustDesk client (if this PC has none, it fetches the pinned build from the server, SHA-256 checked, into its own folder) with `ID@our-server` and the computer's password. **Your own RustDesk settings are not rewritten** (only a separate peer file is made for the connection). If RustDesk shows "Key mismatch": the button "My RustDesk -> our server" (or `PC-Remote-Controller.bat rdsetup`, with RustDesk closed) adds only our four server options to your RustDesk and backs up the previous file (`PCR-E114`).
- **Command line (SSH):** Windows Terminal (or a console) running `ssh` through the server as a jump host. **Fixed-IP computers:** straight only if THIS PC reaches the direct address too (a 3-second TCP probe; the server only says "the server reaches it", which is not enough for your PC); otherwise through the tunnel; and if the tunnel is down, a jump through the server to the direct address (`pcr-NAME-via`). "Could not connect" (timeout/refused) tries the next route by itself and reports `PCR-E117` once; "Permission denied" and errors of the command itself are not retried on another route (a command never runs twice).
- **File transfer** (scp, both ways), **One command** (output in the window) and RDP (Windows Pro, through the tunnel).
- Without a window: `PC-Remote-Controller.bat list` - `screen NAME` - `run NAME COMMAND` - `put NAME LOCAL REMOTE` - `get NAME REMOTE LOCAL` - `diagnose [NAME]` - `doctor NAME [--fix]` - `rdsetup` - `selftest [NAME]` - `dryrun` (alone: shows every button; with `put|get|run|screen NAME ...`: prints exactly the real command line and runs nothing, to check paths with spaces) - `shot FILE.png`; the `nogui` switch opens no window/terminal/RustDesk at all. Put a path with spaces in double quotes: `put NAME "C:\my files\a b.txt" "/tmp/my dir/x y.txt"`. With several computers online `selftest` says which one it tested (choose with `selftest NAME`). The computer list (with the RustDesk passwords) is stored on disk only **encrypted with the Windows user's DPAPI** (`computers.dat`); there is no plain-text copy.
- Revoke a controller: `pc ctl`, `pc ctl-remove ID` (the key is removed from the server and from every online computer).

### Working with the computers (on the server)

| Command | What it does |
|---|---|
| `pc` / `pc list [--gui] [--json]` | list the computers (tunnel, direct route, RustDesk ID/online; `--gui` also shows the password), the invitations and the controllers |
| `pc NAME` | interactive PowerShell as Administrator (direct first if a fixed address is registered and answers, otherwise the tunnel) |
| `pc NAME run 'COMMAND'` | run one PowerShell command |
| `pc NAME put LOCAL REMOTE` / `get REMOTE LOCAL` | copy a file (REMOTE like `C:/Users/USER/Desktop/x.txt`) |
| `pc NAME gui` | the computer's RustDesk ID and password and how to connect |
| `pc NAME rdp [PORT] [--enable] [--launch]` | the `ssh -L` command for RDP through the tunnel (Windows Pro) |
| `pc NAME upgrade [HOURS]` | sends a fresh setup file to an old computer and runs it silently (adds RustDesk etc.) |
| `pc NAME update-agent` / `pc update-agents` | replaces only the agent (`agent.ps1`) with the current version (SHA-256 + selfcheck + backup; the setup is not run again). `pc-watch` does the same by itself for an old agent on an online computer |
| `pc add-direct NAME HOST\|auto PORT [RUSTDESK_PORT]` / `pc del-direct NAME` | register / remove the fixed-IP mode from the server |
| `pc invite [HOURS]` / `pc invite-ctl [HOURS]` | a new setup file / the controller file |
| `pc revoke ID` | revoke an invitation (its key stops working and its file in `out/` is deleted) |
| `pc ctl` / `pc ctl-remove ID` / `pc sync-keys [NAME]` | the controllers; remove one; push the key list to the computers |
| `pc rd` | state of the RustDesk server: services, key, ports, ID registration, online query, relay |
| `pc doctor [NAME] [--fix] [--log] [--json]` | **Persian diagnosis**: what is wrong, the likely cause, what to do (with a code); `--fix` runs the safe remote repairs; `--log` shows the computer's last sent log; with no name: all computers plus failed installs of computers that never enrolled |
| `pc errors [--md]` | the error-code catalogue (`--md` = the text of `docs/ERRORS-fa.md`) |
| `pc remove NAME` | forget a computer (its tunnel key stops working; only its own tunnel is closed) |

### Troubleshooting and error codes

Every problem has a **code** (`PCR-E0xx` on the computer and agent, `PCR-E1xx` in the controller, `PCR-E2xx` server-side diagnosis) and says in Persian: **what happened, the likely cause, what to do, what to install (with a link) and a "fix it" action** (a repair the program performs with one click; some run without asking). Network steps retry with growing delays. An unknown error shows the **step + the raw message + the log path** (`PCR-E090` / `PCR-E190`).

- The full catalogue: [`docs/ERRORS-fa.md`](docs/ERRORS-fa.md) (code => meaning => what to do => what to install); on the server `pc errors`. It is generated from `windows/errors.json` (the single source, also embedded in both Windows files).
- On the computer: the message appears on screen and in a window; log: `C:\ProgramData\PCRemote\logs\setup.log` / `agent.log` (rotated). "Check and repair now" or `PC-Remote-Setup.bat repair`.
- On the server: `pc doctor NAME` (Persian diagnosis), `pc doctor NAME --fix` (remote repair), `pc doctor NAME --log` (the computer's own log); `pc` shows each computer's health and last error.
- On the owner's PC: the controller's "Diagnose" button (or `diagnose NAME`); an offline computer shows since when and its last error.

### Tests

- **Server:** `bash selftest.sh` builds a stand-in computer (a temporary sshd) and a stand-in controller and checks: hbbs/hbbr (ports, ID registration, online query, relay), invitations, enrolment, tunnel, `pc run/put/get`, RustDesk registration (the synthetic ID is kept alive by a heartbeat loop: hbbs counts an ID as online for only about 30 s, a real client re-registers every few seconds), the fixed-IP mode (direct and the fall-back to the tunnel), the controller (enrol, list, jump host, scp, restrictions), the live test (incomplete and complete runs) and its watcher, refusals and a forged host key. Section **7c (v2.2)** adds: re-enrolment (same host key, a hand registration without our tag, a changed key and the closing of the old session), the agent files over the computer's own channel, a stuck tunnel versus a healthy one, the agent update (push, backoff, failure, the stdin path, the kill switch), "offline since" wording and atomic writes (about 160 checks in all; the two live-only checks: the `pcctl` user and its sudo rule), including the computer's own channel `health/diag/probe`, `pc doctor` and **`pc doctor --fix` (the three remote repairs really run on the stand-in)**, `pc errors`, the controller address and `direct_allow`, the jump through the server to a direct address, and that the tests leave no file in `/tmp`.
- **Sandbox** (does not touch the live server): `bash tests/sandbox.sh all` - throw-away users, sshd and hbbs/hbbr on other ports.
- **Windows, no install, no windows:** `powershell -File tests\check-windows.ps1 -Work C:\temp\pcr` (PowerShell parse of both files + a Persian comment on every function); `tests\unit-windows.ps1` (pure functions: `Tunnel-Plan` with its backoff, `Tunnel-LogSegment/LogState`, `Test-TunnelCmdline`, `Unconfigured-Text`, `Parse-Version`, ...); `tests\inject-windows.ps1 -Bat ... -Area setup|controller` (**every error code is injected** and the Persian message / what to install / "fix it" are checked, plus the v2.2 scenarios: stuck tunnel, line down, backoff, firewall off, BOM logs, agent update, `remove`; the server address is read from the file itself; all in `dryrun nogui`); `tests\ctl-rdconfig.ps1`; `PC-Remote-Setup.bat dryrun nogui`; `tests\win-protocol.ps1` (the setup file's network protocol with the real Windows `ssh.exe` against the test server of `tests/standin.sh`); `tests\push-windows.ps1` with `tests/push-scripts.py` (the server's agent-push scripts on real Windows PowerShell exactly as the OpenSSH default shell runs them: pieces, damaged/missing piece, gunzip + SHA-256 + selfcheck + swap, repeat). None of them installs anything or opens a window.
- **Live, two machines:** `bin/live-test.sh [NAME]` (default: the content of `out/live-test.target`, else `PCR_LIVE_TARGET`, else the only enrolled computer; no computer name lives in the code): tunnel, PowerShell/Administrator, file transfer with SHA-256, a temporary controller through the jump host, RustDesk (registration, online, Windows service), the direct route, RDP, `pc rd`. `pc-live-test.timer` looks every 2 minutes whether that computer's tunnel is up and runs it **once**; the result is in `out/live-test.log`. If RustDesk is not on that computer yet, it runs `pc NAME upgrade` by itself only when the file `out/live-test.upgrade` exists; otherwise it just reports (nothing is installed on the owner's computer without a go-ahead) and the run counts as **incomplete** (exit code 3, `INCOMPLETE` in the log): the one-shot is not used up, and the watcher runs it again when RustDesk shows up on that computer (or `out/live-test.upgrade` is created, or 6 hours pass); only a complete run (exit 0) writes `out/live-test.done`. To run again from scratch: `rm out/live-test.done out/live-test.state`.

### Remove

- **On the computer:** `PC-Remote-Setup.bat remove` (or the control window's remove button). It stops and deletes the scheduled task, ends the tunnel's ssh process (only ours), deletes its lines from the administrator keys, removes the fixed-IP firewall rules, takes our block out of `sshd_config` and puts the OpenSSH `DefaultShell` and the stock `OpenSSH-Server-In-TCP` rule back as they were, puts RustDesk back as it was (uninstalls it if this tool installed it), stops the OpenSSH server (start-up: manual) and deletes `C:\ProgramData\PCRemote`. The **PC Remote** folder on the Public Desktop is left; delete it by hand if you want.
- **On the owner's PC:** delete `%LOCALAPPDATA%\PCRemoteController` and run `pc ctl-remove ID` on the server.
- **On the server:** `pc remove NAME`.
- **The whole tool from the server:**
  ```
  systemctl disable --now pc-hbbs pc-hbbr pc-live-test.timer pc-watch.timer
  rm /etc/systemd/system/pc-hbbs.service /etc/systemd/system/pc-hbbr.service /etc/systemd/system/pc-live-test.service /etc/systemd/system/pc-live-test.timer /etc/systemd/system/pc-watch.service /etc/systemd/system/pc-watch.timer /etc/systemd/system/pc-agent-update.service
  ufw delete allow 21115:21117/tcp; ufw delete allow 21116/udp
  rm /etc/ssh/sshd_config.d/61-pc-remote.conf /etc/sudoers.d/pc-remote /usr/local/bin/pc; systemctl reload ssh
  userdel -r pcremote; userdel -r pcenroll; userdel -r pcctl; userdel pcrd; rm -r /var/lib/pc-rustdesk
  ```

### Safety in short

- The computer opens no port (unless you switch the fixed-IP mode on: then only that port, keys only, and optionally only from the given addresses). The tunnel starts from the computer, and its sshd is on `127.0.0.1` with keys only by default.
- A computer's tunnel key can only open its own port on the server's `127.0.0.1` and has no shell.
- A computer's invitation key can do these things only: register a computer, check its tunnel, register a registered computer's RustDesk ID/password, announce the fixed-IP mode, and fetch the Windows packages. A registered computer can only be re-registered by itself (same host key); a copied setup file does not take its place.
- A controller's invitation key can only register a controller. A controller key can only run `list/ping/rustdesk-exe` and jump to the registered computers' tunnel ports - no shell, no reverse forwarding. Since a controller key is Administrator on the computers, keep the owner's PC safe; `pc ctl-remove` revokes it.
- RustDesk talks only to our own server, and our server accepts only clients that hold its key (`-k _`: a client with another key gets "Key mismatch"); access needs the random 16-character permanent password (made on the computer, stored root-only in `nodes/` on the server, shown by `pc list --gui`); a session shows in RustDesk's window on the computer. LAN discovery and the public RustDesk servers are off.
- Each computer's host key is pinned in `/root/.ssh/pc_known_hosts` (never `accept-new`); the controller pins the server's and the computers' keys too.
- `nodes/`, `invites/`, `ctl/`, `out/` and `invites.json` (live state, keys and passwords) stay on the server and are in `.gitignore`; `bin/check-public.sh` keeps every secret out of git. If the local file `check-public.deny` exists (not in git; one literal term per line: the owner's Windows login, the real computer names), none of its terms may appear in a tracked file either.
- The server's root is Administrator on every registered computer and sees every RustDesk password: keep the server safe.

**If a setup file leaked or was posted somewhere public:** (1) run `pc` and check that no unknown computer (or controller) enrolled (if one did: `pc remove NAME` / `pc ctl-remove ID`); (2) `pc revoke <id>` - the key and its file stop working at once, and computers already registered keep working (they hold their own tunnel keys, not the invitation key); (3) make a new one with `pc invite`. Deleting the file from the latest version of a repository does not delete it from its **history**: treat a key that was ever public as burned.

### Known limits

- A complete two-sided RustDesk session has to be watched on real Windows (`bin/live-test.sh`); two independent RustDesk instances cannot run for one Windows user on one machine (the per-user configuration is shared). For that reason the controller's "Screen" connects with a separate peer file; whether the owner's RustDesk reads it is only seen on real Windows with a window (otherwise `rdsetup`).
- The Persian error/summary/control windows are only printed in the automatic tests (so the owner's PC is never disturbed); their look is shown by the live test on the target computer.
- The fixed-IP mode needs a real public IP and an open port on the router/network firewall (we only configure the Windows firewall).

### Separated from NMarketing

Until 2026-11-16 a copy of the setup file also shipped inside NMarketing's node update package and its public repository. It is now separate and comes only from this repository plus the administrator's hand. The old copies remain in that repository's history; for that reason their invitation was revoked the same day (`pc revoke`) and a fresh setup file was made. The revoked invitation key no longer does anything.

Technical documentation: `docs/ARCHITECTURE-fa.md` (architecture) and `docs/FILES-fa.md` (file list), both in Persian.
