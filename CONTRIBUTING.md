# مشارکت در 3vpn (نسخه ویندوز)

از مشارکت شما ممنونیم.

## شروع

1. مخزن را کلون کنید.
2. فایل‌های باینری (آیکون، فونت، عکس) به‌صورت base64 ذخیره شده‌اند؛ یک بار اجرا کنید:
   `bash scripts/decode-assets.sh`
3. `flutter pub get && flutter analyze && flutter test`
4. برای ساخت برنامه روی ویندوز به Flutter پایدار و Visual Studio با
   workload «Desktop development with C++» نیاز دارید:
   `flutter build windows --release -t lib/main_windows.dart`
   ساخت کامل فایل نصب (`3vpn-Setup.exe`) در GitHub Actions انجام می‌شود؛
   جزئیات در `.github/workflows/windows.yml` است.

## نکات

- کلید امضای اندروید، `android/key.properties` و فایل باینری `sing-box.exe`
  هرگز نباید کامیت شوند.
- دامنه پنل در `lib/app_config.dart` تنظیم می‌شود؛ برای فورک خودتان آن را عوض کنید.
- AppId نصاب در `windows/installer/3vpn.iss` را تغییر ندهید؛ آپدیت روی
  نسخه قبلی به آن وابسته است.
- تغییرات را با توضیح کوتاه و تست همراه کنید.
