# 3vpn — اپلیکیشن VPN اندروید (نسخه ۱٫۰٫۴)

اپلیکیشن اندروید شبیه Happ با برند **3vpn**: کاربر فقط **لینک اشتراک** را وارد
می‌کند و سرورها به‌صورت خودکار از اشتراک دریافت می‌شوند. امکان افزودن کانفیگ
دستی (vless:// و…) در رابط کاربری وجود ندارد و آدرس/کانفیگ سرورها به کاربر
نمایش داده نمی‌شود.

## قابلیت‌ها

- افزودن اشتراک فقط با لینک (https) + دکمه چسباندن از حافظه
- نمایش **حجم باقی‌مانده / مصرف‌شده / کل** و نوار پیشرفت
  (از هدر استاندارد `subscription-userinfo`)
- نمایش **زمان باقی‌مانده و تاریخ انقضا به شمسی**
- **تست پینگ همه سرورها** (پینگ واقعی از داخل پروکسی)، مرتب‌سازی بر اساس
  پینگ، نشان «بهترین» و انتخاب خودکار سریع‌ترین سرور پس از اولین وارد کردن
- **به‌روزرسانی دستی اشتراک** (دکمه + کشیدن صفحه به پایین) و به‌روزرسانی
  خودکار هر ۱۲ ساعت
- اتصال/قطع با دکمه بزرگ، تایمر جلسه، سرعت لحظه‌ای دانلود/آپلود و مجموع مصرف جلسه
- تعویض سرور هنگام اتصال بدون قطع شدن (instant switching)
- پشتیبانی از VLESS (Reality/Vision/XHTTP)، VMess، Trojan، Shadowsocks،
  Hysteria2، TUIC، WireGuard، AnyTLS و… (هسته sing-box-lx)
- فرمت‌های اشتراک: base64، متن ساده، sing-box JSON، SIP008، Clash/mihomo YAML
- نمایش اطلاعیه و لینک پشتیبانی/صفحه کاربری از هدرهای اشتراک
  (`announce`، `support-url`، `profile-web-page-url`) در صورت ارسال توسط پنل
- رابط فارسی راست‌چین با فونت وزیرمتن، تم تیره، لوگو و تصویر اختصاصی 3vpn
- ارسال هدر `x-hwid` (شناسه یکتای دستگاه) برای پنل‌هایی که محدودیت دستگاه دارند

> نکته: نمایش حجم و زمان به این بستگی دارد که پنل شما هدر
> `subscription-userinfo: upload=…; download=…; total=…; expire=…`
> را برگرداند (Marzban، 3x-ui/Sanaei، Remnawave و بیشتر پنل‌ها این کار را می‌کنند).
> اگر پنل این هدر را نفرستد، در برنامه «نامحدود/نامشخص» نمایش داده می‌شود.

## تنظیمات مالک (قبل از انتشار)

فایل `lib/app_config.dart`:

| تنظیم | توضیح |
|---|---|
| `allowedSubscriptionHosts` | فقط لینک‌های همین دامنه قبول می‌شوند (در این بیلد: `p2iran.mofidshim.ir`). خالی = هر لینک https قبول است |
| `supportUrl` | لینک پشتیبانی/فروشگاه (اگر خالی باشد از هدر `support-url` اشتراک استفاده می‌شود) |
| `subscriptionUserAgent` | بعضی پنل‌ها فرمت پاسخ را بر اساس User-Agent انتخاب می‌کنند |
| `autoUpdateInterval` | فاصله به‌روزرسانی خودکار (پیش‌فرض ۱۲ ساعت) |

شناسه برنامه (package): `com.threevpn.app` — اگر می‌خواهید تغییر دهید، قبل از
انتشار اول انجام دهید؛ بعد از انتشار قابل تغییر نیست.

## ساخت (Build)

پیش‌نیاز: Flutter پایدار (۳٫۲۹+) و JDK 17 یا 21 و Android SDK.

```bash
flutter pub get
flutter analyze
flutter test
# APK برای بیشتر گوشی‌ها (arm64):
flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64,android-x64
# یا App Bundle برای انتشار در مارکت:
flutter build appbundle --release --target-platform android-arm,android-arm64,android-x64
```

خروجی‌ها در `build/app/outputs/`.

### امضای نسخه انتشار

نسخه ۱٫۰٫۴ تحویل‌شده با یک کلید انتشار اختصاصی امضا شده است. فایل کلید
(`3vpn-release.jks`) و رمز آن **جداگانه و محرمانه** تحویل داده می‌شود و داخل
سورس‌کد نیست. برای بیلد نسخه‌های بعدی:

1. فایل `3vpn-release.jks` را در پوشه `android/` بگذارید.
2. فایل `android/key.properties` را از روی `android/key.properties.example`
   بسازید و رمزها را وارد کنید (این فایل در `.gitignore` است).
3. دستور بیلد بالا را اجرا کنید.

⚠️ کلید امضا را گم نکنید و به اشتراک نگذارید؛ بدون آن نمی‌توانید برای
کاربران فعلی آپدیت منتشر کنید.

## معماری

- **Flutter + Dart** — رابط کاربری (`lib/main.dart`)
- **sing_box** (پلاگین Flutter هسته sing-box / sing-box-lx) — موتور VPN،
  VpnService اندروید، پارس اشتراک و کانفیگ‌ها، پینگ، آمار ترافیک
- `lib/vpn_controller.dart` — منطق اشتراک/اتصال/پینگ و پیام‌های خطای فارسی
- `lib/format.dart` — قالب‌بندی فارسی حجم/زمان/تاریخ شمسی
- `lib/app_config.dart` — تنظیمات مالک

## مجوز

این برنامه از هسته sing-box و پلاگین sing_box با مجوز **GPL-3.0-or-later**
استفاده می‌کند؛ بنابراین خود برنامه نیز تحت GPL-3.0 منتشر می‌شود و سورس‌کد آن
باید در دسترس گیرندگان باشد (فایل `LICENSE`).
فونت وزیرمتن تحت مجوز SIL OFL 1.1 است (`assets/fonts/OFL.txt`).

## هسته سبک سفارشی (از نسخه ۱٫۰٫۴)

هسته sing-box-lx به‌صورت سفارشی و سبک کامپایل شده است تا حجم اپ کم شود:
VLESS/VMess/Trojan/Shadowsocks، Reality/uTLS، XHTTP و Clash API نگه داشته شده‌اند؛
gVisor، QUIC (Hysteria2/TUIC)، WireGuard/AmneziaWG، TrustTunnel و افزونه‌های lx حذف شده‌اند.
فایل هسته در `android/libs/libbox-lx-slim.aar` است و با اسکریپت `scripts/build-slim-core.sh`
دوباره ساخته می‌شود (در فایل زیپ سورس نیست). اسکن QR هم با ZXing انجام می‌شود، نه ML Kit.

## نسخه ویندوز

همان کد رابط Flutter روی ویندوز هم اجرا می‌شود (ورودی جداگانه
`lib/main_windows.dart`): هسته‌ی `sing-box.exe` کنار برنامه اجرا می‌شود،
حالت اتصال کامل (TUN، با اجازه‌ی مدیر سیستم) و حالت پروکسی سیستمی،
سینی سیستم، اجرای خودکار با ویندوز و انتخاب عکس کد QR دارد.

ساخت فایل نصبی `3vpn-Setup.exe` با GitHub Actions روی رانر ویندوزی انجام
می‌شود (`.github/workflows/windows.yml`): هسته از منبع پین‌شده‌ی
sing-box-lx ساخته، برنامه با
`flutter build windows --release -t lib/main_windows.dart` بیلد و با
Inno Setup (`windows/installer/3vpn.iss`) بسته‌بندی می‌شود. دارایی‌های
باینری (لوگو، تصویر، فونت‌ها، آیکون‌ها) به‌صورت فایل متنی `.b64` در
مخزن هستند و workflow قبل از بیلد آن‌ها را decode می‌کند.
