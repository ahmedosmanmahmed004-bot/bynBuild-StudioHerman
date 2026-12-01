import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const quotes = [
  'ذاكر النهارده عشان تفرح بكرة 🌟',
  'خطوة صغيرة كل يوم بتوصلك للحلم 🚀',
  'التعب مؤقت والنجاح دايم 💪',
  'ابدأ دلوقتي، متستناش الوقت المناسب ⏰',
  'كل ساعة مذاكرة بتقربك من هدفك 🎯',
  'أنت أقوى من الكسل، قوم ذاكر! 🔥',
  'اللي بيتعب النهارده بيرتاح بكرة 😎',
  'ركّز شوية وهتفرق معاك كتير 📖',
];

const dayNames = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
const dayShort = ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'];

String two(int n) => n.toString().padLeft(2, '0');

String fmtTime(int h, int m) {
  final p = h >= 12 ? 'م' : 'ص';
  var hh = h % 12;
  if (hh == 0) hh = 12;
  return '$hh:${two(m)} $p';
}

String fmtDate(DateTime d) => '${d.day}/${d.month}/${d.year}';
String dayKey(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

String fmtDur(Duration d) {
  final tm = (d.inSeconds / 60).ceil();
  final days = tm ~/ 1440;
  final hours = (tm % 1440) ~/ 60;
  final mins = tm % 60;
  final parts = <String>[];
  if (days > 0) parts.add('$days يوم');
  if (hours > 0) parts.add('$hours ساعة');
  if (mins > 0 || parts.isEmpty) parts.add('$mins دقيقة');
  return 'بعد ${parts.join(' و ')}';
}

class Alarm {
  int id;
  String label;
  int hour;
  int minute;
  List<int> days;
  bool enabled;
  int color;
  int fireAt;

  Alarm({
    required this.id,
    required this.label,
    required this.hour,
    required this.minute,
    this.days = const [],
    this.enabled = true,
    this.color = 0xFF00897B,
    this.fireAt = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'hour': hour,
        'minute': minute,
        'days': days,
        'enabled': enabled,
        'color': color,
        'fireAt': fireAt,
      };

  factory Alarm.fromJson(Map<String, dynamic> j) => Alarm(
        id: j['id'] as int,
        label: j['label'] as String,
        hour: j['hour'] as int,
        minute: j['minute'] as int,
        days: List<int>.from(j['days'] as List),
        enabled: j['enabled'] as bool,
        color: j['color'] as int,
        fireAt: j['fireAt'] as int,
      );
}

DateTime nextFire(Alarm a) {
  final now = DateTime.now();
  DateTime at(DateTime d) => DateTime(d.year, d.month, d.day, a.hour, a.minute);
  for (var i = 0; i < 8; i++) {
    final d = at(now.add(Duration(days: i)));
    if (d.isAfter(now) && (a.days.isEmpty || a.days.contains(d.weekday))) return d;
  }
  return at(now.add(const Duration(days: 1)));
}

class Store {
  static late SharedPreferences p;

  static Future<void> init() async {
    p = await SharedPreferences.getInstance();
  }

  static List<Alarm> alarms() {
    final s = p.getString('alarms');
    if (s == null) return [];
    return (jsonDecode(s) as List).map((e) => Alarm.fromJson(e as Map<String, dynamic>)).toList();
  }

  static Future<void> saveAlarms(List<Alarm> l) =>
      p.setString('alarms', jsonEncode(l.map((e) => e.toJson()).toList()));

  static int nextId() {
    final n = (p.getInt('nid') ?? 0) + 1;
    p.setInt('nid', n);
    return n;
  }

  static Map<String, int> stats() {
    final s = p.getString('stats');
    if (s == null) return {};
    return (jsonDecode(s) as Map<String, dynamic>).map((k, v) => MapEntry(k, v as int));
  }

  static Future<void> addMinutes(int m) async {
    final s = stats();
    final k = dayKey(DateTime.now());
    s[k] = (s[k] ?? 0) + m;
    await p.setString('stats', jsonEncode(s));
  }

  static List<Map<String, dynamic>> exams() {
    final s = p.getString('exams');
    if (s == null) return [];
    return (jsonDecode(s) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> saveExams(List<Map<String, dynamic>> l) => p.setString('exams', jsonEncode(l));
}

class Notif {
  static final _pl = FlutterLocalNotificationsPlugin();
  static const _chId = 'study_alarm_v1';
  static const _sound = UriAndroidNotificationSound('content://settings/system/alarm_alert');
  static const _pomoId = 2000000000;

  static AndroidFlutterLocalNotificationsPlugin? get _a =>
      _pl.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  static Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      final name = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Africa/Cairo'));
    }
    await _pl.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ));
    await _a?.createNotificationChannel(const AndroidNotificationChannel(
      _chId,
      'منبه المذاكرة',
      description: 'تنبيهات المذاكرة والتركيز',
      importance: Importance.max,
      playSound: true,
      sound: _sound,
      enableVibration: true,
      audioAttributesUsage: AudioAttributesUsage.alarm,
    ));
  }

  static Future<void> ask() async {
    await _a?.requestNotificationsPermission();
    await _a?.requestExactAlarmsPermission();
  }

  static NotificationDetails _d(String body) => NotificationDetails(
        android: AndroidNotificationDetails(
          _chId,
          'منبه المذاكرة',
          channelDescription: 'تنبيهات المذاكرة والتركيز',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          fullScreenIntent: true,
          audioAttributesUsage: AudioAttributesUsage.alarm,
          playSound: true,
          sound: _sound,
          enableVibration: true,
          additionalFlags: Int32List.fromList(<int>[4]),
          visibility: NotificationVisibility.public,
          timeoutAfter: 120000,
          styleInformation: BigTextStyleInformation(body),
        ),
      );

  static tz.TZDateTime _next(int h, int m, {int? weekday}) {
    final now = tz.TZDateTime.now(tz.local);
    var t = tz.TZDateTime(tz.local, now.year, now.month, now.day, h, m);
    while (!t.isAfter(now) || (weekday != null && t.weekday != weekday)) {
      t = tz.TZDateTime(tz.local, t.year, t.month, t.day + 1, h, m);
    }
    return t;
  }

  static Future<void> _zs(int id, String title, String body, tz.TZDateTime when,
      {DateTimeComponents? match}) async {
    try {
      await _pl.zonedSchedule(id, title, body, when, _d(body),
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: match);
    } catch (_) {
      await _pl.zonedSchedule(id, title, body, when, _d(body),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: match);
    }
  }

  static Future<void> cancel(Alarm a) async {
    for (var i = 0; i < 8; i++) {
      await _pl.cancel(a.id * 10 + i);
    }
  }

  static Future<void> schedule(Alarm a) async {
    await cancel(a);
    if (!a.enabled) return;
    final body = quotes[Random().nextInt(quotes.length)];
    final title = a.label.isEmpty ? 'وقت المذاكرة 📚' : '📚 ${a.label}';
    if (a.days.isEmpty) {
      final t = _next(a.hour, a.minute);
      a.fireAt = t.millisecondsSinceEpoch;
      await _zs(a.id * 10, title, body, t);
    } else {
      a.fireAt = 0;
      for (final d in a.days) {
        await _zs(a.id * 10 + d, title, body, _next(a.hour, a.minute, weekday: d),
            match: DateTimeComponents.dayOfWeekAndTime);
      }
    }
  }

  static Future<void> pomo(DateTime end, bool wasFocus) async {
    final title = wasFocus ? 'خلصت جلسة التركيز 🎉' : 'الاستراحة خلصت ⏰';
    final body = wasFocus ? 'برافو عليك! خد استراحة قصيرة' : 'يلا نرجع نذاكر تاني 📖';
    await _zs(_pomoId, title, body, tz.TZDateTime.from(end, tz.local));
  }

  static Future<void> cancelPomo() => _pl.cancel(_pomoId);

  static Future<void> test() async {
    final body = quotes[Random().nextInt(quotes.length)];
    await _pl.show(1, 'تجربة المنبه 📚', body, _d(body));
  }
}
