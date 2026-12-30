# سير عمل Git وGitHub

## المستودع
- الاسم: `Zero-Hour-Execution-Island`
- الرابط: https://github.com/dmanmhmwd8-hash/Zero-Hour-Execution-Island
- الظهور: Public
- الفرع الرئيسي: `main`

## قواعد الرفع
- `.godot/` والملفات المؤقتة ومفاتيح التوقيع والأسرار مستثناة عبر `.gitignore`.
- ملفات APK لا تُضاف إلى Git؛ تُرفق في GitHub Releases.
- ملفات المصدر والمشاهد والموارد المطلوبة للتشغيل تبقى متتبعة.

## رسائل Commit المتبعة
- `chore: initialize Godot project`
- `feat: add Android touch controls`
- `feat: implement LAN multiplayer`
- `feat: add campaign day system`
- `feat: implement prison gameplay`
- `feat: add harbor escape sequence`
- `fix: synchronize multiplayer interactions`
- `perf: optimize Android rendering`
- `build: prepare Android APK`
- `docs: ...` / `test: ...`

## دورة التطوير لكل مرحلة
1. تعديل الملفات المطلوبة فقط.
2. تشغيل الفحوص: تحميل المشروع في Godot (`--import`) ثم اختبارات المنطق (`tests/test_runner.tscn`).
3. إصلاح الأخطاء قبل الرفع.
4. Commit برسالة واضحة.
5. Push إلى `origin main`.
6. تحديث `CHANGELOG.md` عند وجود تغيير مهم.

## الإصدارات
- إنشاء Release مثل `v0.1.0-alpha` مع ملاحظات الإصدار والمشكلات المعروفة والأجهزة المختبرة.
- لا يُنشر إصدار مستقر قبل اختباره على جهاز Android حقيقي.
