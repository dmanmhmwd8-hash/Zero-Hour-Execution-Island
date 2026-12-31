# سير عمل Git وGitHub

## المستودع
- الاسم: `Zero-Hour-Execution-Island`
- الرابط: https://github.com/dmanmhmwd8-hash/Zero-Hour-Execution-Island
- الظهور: Public
- الفرع الرئيسي: `main`

## قواعد الرفع
- `.godot/` والملفات المؤقتة ومفاتيح التوقيع والأسرار مستثناة عبر `.gitignore`.
- `assets/hd/` مستثنى من Git؛ يُولَّد داخل GitHub Actions وقت البناء.
- `assets/real/` مستثنى من Git؛ تُنزَّل الأصول الحقيقية CC0 داخل GitHub Actions عبر `tools/fetch_real_assets.py` من `tools/real_assets_lock.json` (روابط ثابتة + SHA-256) وقت البناء.
- ملفات APK لا تُضاف إلى Git؛ تُرفق في GitHub Releases (حد الأصل 2 جيجابايت).
- ملفات المصدر والمشاهد والموارد المطلوبة للتشغيل تبقى متتبعة.
- لا يُحفظ أي مفتاح توقيع في المستودع؛ مفتاح الإصدار يُنشأ مؤقتاً داخل بيئة CI.

## رسائل Commit المتبعة
- `feat: ...` / `fix: ...` / `docs: ...` / `test: ...` / `ci: ...` / `chore: ...` / `refactor: ...` / `perf: ...`

## دورة التطوير لكل مرحلة
1. تعديل الملفات المطلوبة فقط.
2. تشغيل الفحوص: تحميل المشروع في Godot (`--import`) ثم اختبارات المنطق (`tests/test_runner.tscn`) وفحص HD عند وجود الحزمة.
3. إصلاح الأخطاء قبل الرفع.
4. Commit برسالة واضحة.
5. Push إلى `origin main`.
6. تحديث `CHANGELOG.md` عند وجود تغيير مهم.

## بناء الإصدار (v1.1.0)
- `.github/workflows/build_apk.yml` يعمل بـ `workflow_dispatch` أو الدفع إلى `.ci_build/**`.
- الخطوات: تنزيل الأصول الحقيقية والتحقق منها (`fetch_real_assets.py` + `--check`) → توليد حزمة HD (530/620 ميجابايت) → استيراد → 137 اختباراً → فحص HD → فحص الأصول الحقيقية (`real_assets_check`) → إقلاع تجريبي → إنشاء مفتاح إصدار مؤقت وحقنه → `--export-release` → تحقق `apksigner`/`aapt2`/الحجم (400–800 ميجابايت) + تحقق من وجود الأصول الحقيقية داخل APK/PCK → نشر `build_info.txt` → إنشاء Release `v1.1.0` ورفع APK.
- ملاحظة: رمز `GITHUB_TOKEN` داخل Actions لا يملك صلاحية تعديل ملفات `.github/workflows`؛ لذلك تُرفع تغييرات سير العمل عبر واجهة GitHub مباشرة.
- مرجع النتائج: `build_info.txt` في جذر المستودع، وسجل التشغيل `52969858644`.

## الإصدارات
- الإصدار الحالي: `v1.1.0` مع أصل `ZeroHourExecutionIsland.apk` (الحجم النهائي في `build_info.txt`).
- الإصدار السابق: `v1.0.0` مع أصل `ZeroHourExecutionIsland.apk` (470.7 ميجابايت).
- الإصدار السابق: `v0.1.0-alpha` (24.4 ميجابايت، APK تجريبي موقّع بمفتاح Debug).
- لا يُوصف الإصدار بأنه مُختبر على جهاز Android حقيقي حتى يتم ذلك فعلياً.
