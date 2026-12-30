# تصدير Android APK

## الإعدادات المستخدمة
- **Godot**: 4.3-stable.
- **Export Preset**: `Android` في `export_presets.cfg`.
- **Package name**: `com.zerohour.executionisland`.
- **Application name**: `ساعة الصفر: جزيرة الإعدام`.
- **الأيقونة**: `res://assets/icons/icon.svg` (أيقونة رئيسية وواجهة تكيفية).
- **AAB/APK**: APK مباشر بدون Gradle build (`gradle_build/use_gradle_build=false`).
- **المعمارية**: ARM64 فقط (`arm64-v8a=true`) لتقليل الحجم.
- **الاتجاه**: الوضع الأفقي عبر `display/window/handheld/orientation=0` و`screen/immersive_mode=true`.
- **الصلاحيات**: الإنترنت، حالة الشبكة، الواي فاي، الاهتزاز، إبقاء الشاشة مضاءة.

## المتطلبات على جهاز المطور
1. Godot 4.3 مع **Export Templates** للإصدار 4.3.
2. **JDK 17** (مطلوب من قبل Godot لبناء Android).
3. **Android SDK** يحتوي على: `platform-tools`، `build-tools;34.0.0`، `platforms;android-34`.
4. في Godot: `Editor Settings → Export → Android` اضبط مسار Android SDK ومسار Java SDK.
5. مفتاح توقيع Debug: ينشئه Godot تلقائياً أو أنشئه يدوياً:
   ```bash
   keytool -keyalg RSA -genkeypair -alias androiddebugkey -keypass android \
     -keystore debug.keystore -storepass android -dname "CN=Android Debug,O=Android,C=US" \
     -validity 9999 -deststoretype pkcs12
   ```

## أمر التصدير (سطر الأوامر)
```bash
godot --headless --path . --export-debug "Android" build/ZeroHourExecutionIsland.apk
```

ملاحظات مهمة:
- لا ترفع `debug.keystore` أو `key.properties` أو أي مفتاح توقيع إلى GitHub؛ فهي مدرجة في `.gitignore`.
- لا تُرفع ملفات APK إلى سجل Git؛ تُرفق في **GitHub Releases**.
- المشروع المبني بهذه الطريقة يُوقَّع بمفتاح Debug ومناسب للتجربة وليس للنشر على Google Play.

## حالة التصدير في بيئة التطوير الحالية
راجع ملف README قسم «حالة التصدير» في آخر تحديث؛ تم بناء APK تجريبي موقّع بمفتاح Debug في بيئة التطوير، لكنه لم يُثبَّت ولم يُختبر على جهاز Android حقيقي بعد.
