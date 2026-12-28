# صدى للمكالمات (Sada Call)

تطبيق أندرويد للمكالمات الصوتية والفيديو عبر الإنترنت (WebRTC) مع دردشة نصية فورية وقائمة المستخدمين المتصلين، مبني بواجهة عربية كاملة (RTL) باستخدام **Flutter** وخادم إشارات مرفق بـ **Node.js + WebSocket**.

## محتويات المشروع

- `server/`: خادم الإشارات (Signaling Server) لإدارة قائمة المتصلين، والدردشة النصية، وتبادل إشارات مكالمات WebRTC (SDP / ICE).
- `mobile/`: تطبيق الأندرويد المبني بـ Flutter (يدعم التشغيل على iOS لاحقاً).

## الميزات المتوفرة

- تسجيل الدخول باسم عرض ولون صورة رمزية وحفظ الإعدادات تلقائياً.
- قائمة بالمستخدمين المتصلين حالياً مع حالة التوفر (**متصل الآن / في مكالمة**) والبحث وعداد الرسائل غير المقروءة.
- دردشة نصية فورية مع علامات تأكيد الوصول (`✓` / `✓✓`) وأزرار اتصال سريع.
- مكالمات صوتية وفيديو عبر WebRTC مع شاشة مكالمة واردة (قبول/رفض)، ومعاينة فيديو مصغرة (PiP)، والتحكم بالكتم والكاميرا وتبديل الكاميرا ومكبر الصوت وإنهاء المكالمة.
- إعادة الاتصال التلقائي بخادم الإشارات عند انقطاع الشبكة.

## 1) تشغيل خادم الإشارات (Server)

تأكد من تثبيت Node.js، ثم نفّذ:

```bash
cd server
npm install
npm start
```

سيعمل الخادم افتراضياً على المنفذ `8080`:
- WebSocket: `ws://0.0.0.0:8080`
- فحص الحالة: `http://localhost:8080/health`

لاختبار بروتوكول الخادم:

```bash
npm test
```

## 2) تشغيل تطبيق الأندرويد (Flutter)

```bash
cd mobile
flutter pub get
flutter run
```

أو لبناء ملف APK:

```bash
flutter build apk --debug
```

### عنوان الخادم داخل التطبيق

- **على محاكي أندرويد (Android Emulator):** استخدم `ws://10.0.2.2:8080`
- **على هاتف حقيقي متصل بنفس شبكة Wi-Fi:** استخدم عنوان IP المحلي للجهاز الذي يشغل الخادم، مثل: `ws://192.168.1.15:8080`
- **عبر الإنترنت العام:** ارفع مجلد `server/` على أي استضافة Node.js تدعم WebSocket (مع HTTPS/WSS)، واستخدم الرابط الآمن مثل `wss://your-domain.com`.

## 3) النشر عبر الإنترنت مع Docker وTURN

لتشغيل خادم الإشارات عبر Docker:

```bash
cp server/.env.example server/.env
docker compose up -d
```

ولإضافة خادم **TURN** (مهم للمكالمات الموثوقة بين شبكات 4G/5G أو خلف جدران الحماية):

```bash
cp server/turnserver.conf.example server/turnserver.conf
# عدّل YOUR_PUBLIC_IP و YOUR_DOMAIN وكلمة المرور داخل turnserver.conf
# ثم فعّل TURN_URL و TURN_USER و TURN_PASS داخل server/.env
docker compose --profile turn up -d
```

يرسل خادم الإشارات قائمة `iceServers` تلقائياً إلى تطبيق أندرويد عند تسجيل الدخول، دون الحاجة إلى كتابة بيانات TURN داخل كود التطبيق.

## 4) بناء ملف APK تلقائياً عبر GitHub Actions

يحتوي المشروع على ملف `.github/workflows/build-android.yml` الذي يقوم تلقائياً بـ:
- تشغيل اختبارات خادم الإشارات (`npm test`).
- فحص واختبار تطبيق Flutter (`flutter analyze && flutter test`).
- بناء ملف `app-debug.apk` وإرفاقه كـ Artifact جاهز للتنزيل.

## الاختبارات والتحليل

- خادم الإشارات: `cd server && npm test`
- تطبيق Flutter: `cd mobile && flutter analyze && flutter test`
