<div align="center">

# BARANI CORE · Linux Edition

[![Stable](https://img.shields.io/github/v/release/sepahna/v2rayn-MB-Linux?label=Stable&color=35a871)](https://github.com/sepahna/v2rayn-MB-Linux/releases/latest)
[![Preview](https://img.shields.io/github/v/release/sepahna/v2rayn-MB-Linux?include_prereleases&label=Preview&color=ff434b)](https://github.com/sepahna/v2rayn-MB-Linux/releases)

**کلاینت اختصاصی بارانی برای لینوکس | x86_64 / amd64**

[دانلود پایدار](https://github.com/sepahna/v2rayn-MB-Linux/releases/latest) · [تمام نسخه‌ها / آزمایشی](https://github.com/sepahna/v2rayn-MB-Linux/releases) · [English guide](README.en.md) · [Windows](https://github.com/sepahna/v2rayn-MB)

</div>

## نسخه پایدار 7.25.17

همگام با سورس ویندوز 7.25.17: اصلاح تکثیر کانفیگ‌های رایگان، بهبود سایدبار و جایگاه اعلان آپدیت، حفظ چهار اسلایدر و آمار مصرف. تست‌های سرویس مشترک، اشتراک رایگان، آمار مصرف و اجرای اولیه گرافیکی موفق بوده‌اند. فایل‌های DEB و پرتابل نسخه آزمایشی تأییدشده بدون تغییر منتشر شده‌اند؛ عملکرد VPN/TUN و محیط‌های دسکتاپ مختلف همچنان به شرایط سیستم بستگی دارد.

[دانلود رسمی 7.25.17](https://github.com/sepahna/v2rayn-MB-Linux/releases/tag/7.25.17)

## نصب و آپدیت هوشمند — فقط یک دستور

برای Ubuntu، Debian، Mint، Zorin، Arch، CachyOS، Manjaro، Fedora و openSUSE روی x86_64، ترمینال را باز کنید و این دستور را با کاربر عادی اجرا کنید:

```bash
curl -fsSLo install.sh https://raw.githubusercontent.com/sepahna/v2rayn-MB-Linux/master/install.sh && bash install.sh
```

این دستور فایل نصب‌کننده رسمی را دانلود و اجرا می‌کند. در صورت تمایل پیش از اجرا محتوای فایل را با `less install.sh` بررسی کنید. اگر curl نصب نیست ابتدا آن را با مدیر بسته سیستم نصب کنید. رمز sudo فقط برای نصب بسته‌های سیستم درخواست می‌شود. نصب‌کننده توزیع را تشخیص می‌دهد، پیش‌نیازها و بسته مناسب را دریافت می‌کند، SHA-256 را بررسی می‌کند و پیش از جایگزینی از مسیرهای شناخته‌شده تنظیمات بکاپ می‌گیرد. بسته DEB از apt، آرچ از makepkg و Fedora/openSUSE از نسخه پرتابل با میانبر کاربری استفاده می‌کنند.


نصب‌کننده ۸ مرحله را نمایش می‌دهد؛ هنگام دانلود درصد، حجم دریافتی، سرعت متوسط و زمان تقریبی باقی‌مانده قابل مشاهده است. بعد از نصب موفق، از منوی Applications برنامه Barani Core را باز کنید یا در ترمینال دستور `barani-core` را اجرا کنید. در نصب پرتابل مسیر اجرایی دقیق در خروجی نمایش داده می‌شود. در صورت درخواست رمز sudo، هنگام تایپ رمز هیچ کاراکتری نمایش داده نمی‌شود.

**آپدیت:** ابتدا VPN را قطع و برنامه را کامل ببندید؛ سپس همان دستور بالا را دوباره اجرا کنید. نسخه نصب‌شده مقایسه می‌شود. برای بررسی نسخه بدون نصب برنامه: `bash install.sh --check`. برای نسخه آزمایشی: `bash install.sh --preview`. نسخه‌های پایدار و آزمایشی ممکن است شماره بسته یکسان داشته باشند؛ برای تغییر کانال در این حالت از راهنمای دستی استفاده کنید. پیش‌نیازهای نصب‌کننده ممکن است حتی در حالت check نصب شوند. نصب‌کننده جدید هنوز روی همه توزیع‌ها تست عملی نشده است؛ راهنمای دستی در ادامه موجود است.

## انتخاب نسخه و دانلود

نسخه پایدار برای استفاده عمومی است. نسخه آزمایشی فقط برای تست است و ممکن است اشکال داشته باشد. برنامه self-contained است و به نصب جداگانه .NET نیاز ندارد.

| توزیع | بسته |
|---|---|
| Ubuntu, Debian, Mint, Zorin, Pop!_OS | DEB |
| Arch, Manjaro, EndeavourOS, CachyOS | PKGBUILD |
| Fedora, openSUSE و سایر توزیع‌ها | TAR.GZ پرتابل |

## نصب پویا دستی (روش جایگزین)

ابتدا ابزارهای curl، python3 و sha256sum (coreutils) را با مدیر بسته توزیع خود نصب کنید. اسکریپت زیر را با حساب کاربری عادی دانلود و بررسی کنید؛ آن را با sudo اجرا نکنید.

```bash
curl -fsSLo download-linux.sh https://raw.githubusercontent.com/sepahna/v2rayn-MB-Linux/master/scripts/download-linux.sh
less download-linux.sh
```

این ابزار از API رسمی GitHub آخرین نسخه پایدار را پیدا می‌کند، فایل مناسب را در پوشه جدید دانلود می‌کند و SHA-256 ثبت‌شده در متادیتای GitHub را بررسی می‌کند. در صورت نبود هش یا عدم تطابق، متوقف می‌شود. نصب را خود کاربر انجام می‌دهد. مسیر پوشه و دستور نصب در پایان چاپ می‌شود.

### Ubuntu / Debian / Mint / Zorin / Pop!_OS

```bash
bash download-linux.sh --stable deb
```

به پوشه‌ای که اسکریپت چاپ کرده وارد شوید، سپس:

```bash
sudo apt install ./*.deb
barani-core
```

### Arch / CachyOS / Manjaro / EndeavourOS

```bash
sudo pacman -Syu --needed base-devel curl python
bash download-linux.sh --stable arch
```

به پوشه دانلود وارد شوید. ابتدا PKGBUILD را بررسی کنید و سپس با کاربر عادی اجرا کنید:

```bash
less PKGBUILD
makepkg -si
barani-core
```

بسته‌های قدیمی ممکن است در PKGBUILD دارای SKIP باشند؛ در این صورت صحت خود PKGBUILD بررسی می‌شود اما آرشیو دریافت‌شده توسط makepkg هش اجباری ندارد. برای بررسی مستقل، آرشیو همان ریلیز را با ابزار دانلود بررسی کنید. نسخه پایدار 7.25.17 در PKGBUILD هش آرشیو دارد.

### Fedora / openSUSE / نسخه پرتابل

در صورت نیاز کتابخانه‌های گرافیکی را نصب کنید: fontconfig، freetype، X11، Xrandr، Xi، Xcursor، Xext، ICE، SM، OpenGL، GTK3، DBus و xdg-utils (نام بسته‌ها بسته به توزیع متفاوت است).

```bash
bash download-linux.sh --stable portable
```

به پوشه دانلود وارد شوید و اجرا کنید:

```bash
tar -xzf barani-core-linux-x64.tar.gz
cd barani-core
./barani-core
```

## نصب نسخه آزمایشی (اختیاری)

همان مراحل نصب را انجام دهید اما در دستور دانلود، --stable را به --preview تغییر دهید:

```bash
bash download-linux.sh --preview deb
# یا برای آرچ:
bash download-linux.sh --preview arch
# یا نسخه پرتابل:
bash download-linux.sh --preview portable
```

نسخه آزمایشی در مسیر نصب بسته ممکن است نسخه پایدار را جایگزین کند؛ برای تست جداگانه ترجیحاً از نسخه پرتابل با پوشه داده مستقل استفاده کنید:

```bash
BARANI_DATA_DIR="$HOME/.local/share/barani-preview" ./barani-core
```

این متغیر از نسخه 7.25.16 و در نسخه 7.25.17 پشتیبانی می‌شود. برای نسخه‌های قدیمی فرض نکنید که پشتیبانی می‌شود.

## آموزش به‌روزرسانی (Update)

### ۱. بکاپ قبل از آپدیت

ابتدا VPN را قطع کنید و برنامه را کاملاً ببندید (از Tray هم خارج شوید). از بخش Backup & Restore برنامه نیز می‌توانید بکاپ بگیرید. تنظیمات ممکن است شامل اطلاعات حساس اتصال باشند؛ بکاپ را خصوصی نگه دارید.

```bash
umask 077
backup=$(mktemp -d "$HOME/barani-backup.XXXXXX")
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
if [ -d "$data/guiConfigs" ]; then
  cp -a "$data/guiConfigs" "$backup/new-guiConfigs"
fi
if [ -d /opt/barani-core/guiConfigs ]; then
  cp -a /opt/barani-core/guiConfigs "$backup/old-guiConfigs"
fi
if [ -d "$HOME/.local/share/v2rayN/guiConfigs" ]; then
  cp -a "$HOME/.local/share/v2rayN/guiConfigs" "$backup/legacy-guiConfigs"
fi
printf 'Backup folder: %s\n' "$backup"
ls -la "$backup"
```

اگر نسخه پرتابل دارید، پوشه guiConfigs کنار فایل اجرایی قدیمی را نیز جداگانه کپی کنید. اگر کپی به دلیل مجوز ناموفق بود، قبل از نصب مشکل را رفع کنید. در نسخه 7.25.16 داده‌ها به پوشه کاربر منتقل می‌شوند و تنظیمات قدیمی خواندنی از محل اجرا در اولین اجرا کپی می‌شوند؛ اصل داده حذف نمی‌شود. انتقال عملی همه حالت‌ها هنوز نیازمند تست است.

### ۲. دریافت و نصب نسخه جدید

| نوع نصب قبلی | روش آپدیت |
|---|---|
| DEB | اجرای دوباره دانلود پویا و sudo apt install ./*.deb در پوشه جدید |
| Arch | دانلود PKGBUILD جدید، بررسی و makepkg -si در پوشه جدید |
| Portable | استخراج نسخه جدید در پوشه جدا؛ حفظ پوشه قبلی تا تأیید تنظیمات |

قبل از نصب، شماره نسخه در خروجی را بررسی کنید؛ اگر از Preview استفاده می‌کنید، بازگشت به Stable قدیمی ممکن است ناسازگاری داده ایجاد کند. بدون بکاپ نسخه قدیمی را روی جدید نصب نکنید.

### ۳. بررسی بعد از آپدیت

برنامه را باز کنید؛ شماره نسخه، کانفیگ‌ها، اشتراک‌ها، دسته‌بندی‌ها و تنظیمات اتصال را بررسی کنید. سپس اتصال VPN را تست کنید. اگر داده‌ها منتقل نشدند، برنامه را ببندید و از بکاپ استفاده کنید. فایل بکاپ یا پوشه قدیمی را تا پایان تست حذف نکنید.

### آپدیت هسته‌ها و فایل‌های Geo

در نسخه 7.25.17، از Help / Check Update برای بررسی و آپدیت هسته‌های Xray، sing-box، mihomo و فایل‌های Geo استفاده کنید. برای آپدیت کامل رابط و برنامه از بسته لینوکس همین مخزن استفاده کنید؛ فایل Windows مناسب لینوکس نیست. آپدیت خودکار کامل داخل برنامه در این نسخه فعال نیست.

## حذف برنامه

Ubuntu / Debian: `sudo apt remove barani-core`

Arch: `sudo pacman -R barani-core`

پرتابل: پس از خروج از برنامه و بکاپ گرفتن، پوشه برنامه را حذف کنید. پوشه داده شخصی را تنها اگر قصد حذف کامل کانفیگ‌ها دارید، جداگانه حذف کنید.

## رفع مشکلات

- اگر برنامه باز نشد، از ترمینال `barani-core` را اجرا کنید تا خطا نمایش داده شود. برای نسخه پرتابل `ldd ./v2rayN | grep 'not found'` را بررسی کنید.
- پروکسی سیستم معمولاً به root نیاز ندارد. TUN نیازمند مجوز شبکه مناسب است و عملکرد آن به توزیع و تنظیمات بستگی دارد. برنامه را به‌طور معمول با sudo اجرا نکنید.
- [گزارش مشکل](https://github.com/sepahna/v2rayn-MB-Linux/issues)؛ قبل از ارسال لاگ، لینک اشتراک، کلیدها و اطلاعات خصوصی را حذف کنید.

## توسعه

سورس مشترک: [sepahna/v2rayn-MB](https://github.com/sepahna/v2rayn-MB). نسخه پایدار 7.25.17 در شاخه [linux-7.25.17](https://github.com/sepahna/v2rayn-MB-Linux/tree/linux-7.25.17) توسعه یافته است. AppImage و بسته باینری Arch هنوز عرضه نشده‌اند.
