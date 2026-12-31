# تصدير Android APK

## الإعدادات المستخدمة
- **Godot**: 4.3-stable.
- **Export Preset**: `Android` في `export_presets.cfg` (للإصدار النهائي يُستخدم `--export-release`).
- **Package name**: `com.zerohour.executionisland` (ثابت منذ v0.1.0-alpha).
- **Application name**: `ساعة الصفر: جزيرة الإعدام`.
- **الأيقونة**: `res://assets/icons/icon.svg` (أيقونة رئيسية وواجهة تكيفية).
- **AAB/APK**: APK مباشر بدون Gradle build (`gradle_build/use_gradle_build=false`).
- **المعمارية**: ARM64 فقط (`arm64-v8a=true`).
- **الاتجاه**: الوضع الأفقي عبر `display/window/handheld/orientation=0` و`screen/immersive_mode=true`.
- **الصلاحيات**: الإنترنت، حالة الشبكة، الواي فاي، الاهتزاز، إبقاء الشاشة مضاءة.

## حزمة أصول HD داخل APK
- تُولَّد الحزمة في CI عبر `python tools/generate_hd_assets.py` (المتطلبات: `numpy`, `pillow`, `soundfile`) إلى `assets/hd/`.
- `assets/hd/` مستثنى من Git؛ المستودع لا يحمل الأصول الكبيرة.
- الصور الخام (خامات 4K وسماء 8K) تحمل الامتداد `.pngraw` حتى لا يستوردها Godot، وتُقرأ وقت التشغيل عبر `FileAccess.get_file_as_bytes` + `Image.load_png_from_buffer`.
- التضمين في الحزمة يتم عبر `include_filter="assets/hd/manifest.json,assets/hd/textures/*,assets/hd/sky/*"` في `export_presets.cfg`.
- ملفات OGG (الموسيقى والبيئة) تُستورد كمصادر Godot عادية وتُحمَّل بـ `load()`.
- **درس من التصحيح**: استخدام `.gdignore` لمنع الاستيراد يمنع المصدر أيضاً من التضمين عبر `include_filter` (ظهر APK بحجم 34.7 ميجابايت فقط في أول بناء)، لذلك استُبدل بـ `.pngraw`.
- **درس ثانٍ**: PNG غير المضغوط يُضغط بشدة داخل ZIP إذا كانت بياناته ملساء (APK 56.8 ميجابايت)؛ أُضيفت حبيبات لكل بكسل (`GRAIN=40` في الخامات والسماء، `20` في النرمال) فأصبح APK بحجم 470.7 ميجابايت.
- إن غابت الحزمة تعمل اللعبة ببديل إجرائي كامل (تتحقق الاختبارات من ذلك).

## البناء الآلي (GitHub Actions)
الملف `.github/workflows/build_apk.yml` يعمل عند `workflow_dispatch` أو الدفع إلى `.ci_build/**`، وخطواته:
1. تثبيت Godot 4.3 + Export Templates + JDK 17 + Android SDK (build-tools 34، platform android-34).
2. تثبيت مكتبات Python وتوليد حزمة HD:
   - `ZH_HD_TARGET_MB=530`: 4 مجموعات خامات PBR 4K + سماء 8K + 8 موسيقى + 5 بيئة ≈ 533 ميجابايت خام (509 ميجابايت على القرص).
   - `ZH_HD_MAX_MB=620` سقف الحجم الخام.
3. استيراد headless، ثم اختبارات المنطق (119)، ثم فحص حزمة HD، ثم إقلاع تجريبي للقائمة الرئيسية.
4. إنشاء ملف مفتاح إصدار مؤقت `/tmp/release.keystore` داخل بيئة CI فقط، وحقن أسطر `keystore/release*` في `export_presets.cfg` قبل التصدير (لا تُحفظ في Git أبداً).
5. `--export-release "Android" build/ZeroHourExecutionIsland.apk`.
6. التحقق: `apksigner verify --verbose --print-certs`، `aapt2 dump badging`، فحص حجم APK بين 400 و800 ميجابايت (400,000,000–800,000,000 بايت).
7. نشر ملف `build_info.txt` (الحجم، SHA-256، نتيجة apksigner، الحزمة، ملخص الاختبارات) في جذر المستودع.
8. إنشاء/تحديث Release باسم `v1.0.0` ورفع APK عليه.

### التوقيع
- مفتاح الإصدار (alias `zerohour`) يُنشأ وقت البناء فقط، لذلك يتغير بصمة المفتاح بين كل بناءين. هذا مقبول للتوزيع المباشر عبر GitHub Releases، لكن تحديث تطبيق على Google Play أو فوق نسخة سابقة موقّعة بمفتاح مختلف يتطلب مفتاحاً ثابتاً محفوظاً في GitHub Secrets — لم نضفه لأن المستخدم لم يزوّد مفاتيح.
- للاختبار على جهاز: يجب إزالة نسخة v0.1.0-alpha (الموقّعة بمفتاح Debug) قبل تثبيت v1.0.0.

## أمر التصدير اليدوي
```bash
python tools/generate_hd_assets.py
godot --headless --path . --import
godot --headless --path . --export-release "Android" build/ZeroHourExecutionIsland.apk
```

ملاحظات:
- لا ترفع `debug.keystore` أو `release.keystore` أو `key.properties` إلى GitHub؛ مدرجة في `.gitignore`.
- لا تُرفع ملفات APK إلى Git؛ تُرفق في **GitHub Releases**.

## حالة التحقق
- التوقيع والحزمة والحجم فُحصت آلياً في CI وأظهرت النتيجة في `build_info.txt` وسجل البناء.
- **لم يُثبَّت APK ولم يُختبر على جهاز Android حقيقي** (التثبيت، اللمس، الأداء، LAN بين جهازين).
