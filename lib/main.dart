import 'dart:async';
import 'package:flutter/material.dart';
import 'core.dart';

final darkN = ValueNotifier<bool>(false);
final tick = ValueNotifier<int>(0);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.init();
  await Notif.init();
  darkN.value = Store.p.getBool('dark') ?? false;
  runApp(const App());
}

ThemeData _theme(Brightness b) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00897B), brightness: b),
    );

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: darkN,
        builder: (_, d, __) => MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'منبه المذاكرة',
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          themeMode: d ? ThemeMode.dark : ThemeMode.light,
          builder: (ctx, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
          home: const Shell(),
        ),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int i = 0;
  static const titles = ['منبهات المذاكرة', 'وضع التركيز', 'إحصائياتي', 'الامتحانات'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => Notif.ask());
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[i], style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: () {
              darkN.value = !darkN.value;
              Store.p.setBool('dark', darkN.value);
            },
          ),
        ],
      ),
      body: IndexedStack(
        index: i,
        children: const [AlarmsPage(), FocusPage(), StatsPage(), ExamsPage()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: i,
        onDestinationSelected: (v) => setState(() => i = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.alarm), label: 'المنبهات'),
          NavigationDestination(icon: Icon(Icons.timer), label: 'التركيز'),
          NavigationDestination(icon: Icon(Icons.bar_chart), label: 'إحصائيات'),
          NavigationDestination(icon: Icon(Icons.event_note), label: 'امتحانات'),
        ],
      ),
    );
  }
}

// ======================= المنبهات =======================
class AlarmsPage extends StatefulWidget {
  const AlarmsPage({super.key});
  @override
  State<AlarmsPage> createState() => _AlarmsPageState();
}

class _AlarmsPageState extends State<AlarmsPage> with WidgetsBindingObserver {
  List<Alarm> list = [];
  Timer? t;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
    t = Timer.periodic(const Duration(seconds: 30), (_) => load());
  }

  @override
  void dispose() {
    t?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) load();
  }

  void load() {
    list = Store.alarms();
    var ch = false;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final a in list) {
      if (a.enabled && a.days.isEmpty && a.fireAt > 0 && a.fireAt <= now) {
        a.enabled = false;
        ch = true;
      }
    }
    if (ch) Store.saveAlarms(list);
    if (mounted) setState(() {});
  }

  Future<void> edit([Alarm? a]) async {
    final r = await showModalBottomSheet<Alarm>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AlarmEditor(alarm: a),
    );
    if (r == null) return;
    await Notif.ask();
    await Notif.schedule(r);
    final idx = list.indexWhere((e) => e.id == r.id);
    if (idx >= 0) {
      list[idx] = r;
    } else {
      list.add(r);
    }
    await Store.saveAlarms(list);
    if (mounted) setState(() {});
  }

  Future<void> toggle(Alarm a, bool v) async {
    a.enabled = v;
    await Notif.schedule(a);
    await Store.saveAlarms(list);
    setState(() {});
  }

  Widget header() {
    final cs = Theme.of(context).colorScheme;
    Alarm? b;
    DateTime? bt;
    for (final a in list) {
      if (!a.enabled) continue;
      final n = nextFire(a);
      if (bt == null || n.isBefore(bt)) {
        bt = n;
        b = a;
      }
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [cs.primary, Color.lerp(cs.primary, Colors.black, .4)!],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(bt == null ? 'مفيش منبه شغال' : 'أقرب منبه',
              style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 6),
          Text(
            bt == null ? 'اضغط "منبه جديد" وابدأ مذاكرتك 📚' : fmtDur(bt.difference(DateTime.now())),
            style: TextStyle(color: Colors.white, fontSize: bt == null ? 18 : 28, fontWeight: FontWeight.bold),
          ),
          if (b != null)
            Text('${fmtTime(b.hour, b.minute)}${b.label.isEmpty ? '' : ' • ${b.label}'}',
                style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 8),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: Notif.test,
            icon: const Icon(Icons.notifications_active),
            label: const Text('جرّب صوت المنبه'),
          ),
        ],
      ),
    );
  }

  Widget card(Alarm a) {
    final c = Color(a.color);
    final daysText = a.days.isEmpty
        ? 'مرة واحدة'
        : a.days.length == 7
            ? 'كل يوم'
            : (List<int>.from(a.days)..sort()).map((d) => dayNames[d - 1]).join('، ');
    return Dismissible(
      key: ValueKey(a.id),
      direction: DismissDirection.horizontal,
      background: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(20)),
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 24),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) async {
        list.removeWhere((e) => e.id == a.id);
        await Notif.cancel(a);
        await Store.saveAlarms(list);
        if (mounted) setState(() {});
      },
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: InkWell(
          onTap: () => edit(a),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 7, color: c),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(fmtTime(a.hour, a.minute),
                            style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.bold,
                                color: a.enabled ? null : Colors.grey)),
                        if (a.label.isNotEmpty) Text(a.label, style: TextStyle(color: c, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(daysText, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Switch(value: a.enabled, onChanged: (v) => toggle(a, v)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sorted = List<Alarm>.from(list)
      ..sort((x, y) => (x.hour * 60 + x.minute).compareTo(y.hour * 60 + y.minute));
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => edit(),
        icon: const Icon(Icons.add_alarm),
        label: const Text('منبه جديد'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          header(),
          if (sorted.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('لسه مضفتش أي منبه', style: TextStyle(color: Colors.grey))),
            ),
          ...sorted.map(card),
        ],
      ),
    );
  }
}

class AlarmEditor extends StatefulWidget {
  final Alarm? alarm;
  const AlarmEditor({super.key, this.alarm});
  @override
  State<AlarmEditor> createState() => _AlarmEditorState();
}

class _AlarmEditorState extends State<AlarmEditor> {
  late int h, m, color;
  late TextEditingController lc;
  late Set<int> days;
  static const colors = [0xFF00897B, 0xFF3949AB, 0xFFE53935, 0xFFF9A825, 0xFF8E24AA, 0xFF039BE5];

  @override
  void initState() {
    super.initState();
    final a = widget.alarm;
    final now = TimeOfDay.now();
    h = a?.hour ?? now.hour;
    m = a?.minute ?? now.minute;
    color = a?.color ?? colors[0];
    lc = TextEditingController(text: a?.label ?? '');
    days = Set<int>.from(a?.days ?? <int>[]);
  }

  @override
  void dispose() {
    lc.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    final r = await showTimePicker(context: context, initialTime: TimeOfDay(hour: h, minute: m));
    if (r != null) setState(() {
      h = r.hour;
      m = r.minute;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: pick,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  child: Text(fmtTime(h, m), style: const TextStyle(fontSize: 48, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: lc,
              decoration: InputDecoration(
                labelText: 'اسم المادة / الوصف (اختياري)',
                prefixIcon: const Icon(Icons.menu_book),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('التكرار', style: TextStyle(fontWeight: FontWeight.bold)),
                TextButton(
                  onPressed: () => setState(() => days = days.length == 7 ? <int>{} : {1, 2, 3, 4, 5, 6, 7}),
                  child: Text(days.length == 7 ? 'إلغاء الكل' : 'كل يوم'),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(dayNames[d - 1]),
                    selected: days.contains(d),
                    onSelected: (v) => setState(() => v ? days.add(d) : days.remove(d)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            const Text('اللون', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final c in colors)
                  GestureDetector(
                    onTap: () => setState(() => color = c),
                    child: Container(
                      width: 38,
                      height: 38,
                      margin: const EdgeInsetsDirectional.only(end: 10),
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: color == c ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(padding: const EdgeInsets.all(16)),
                icon: const Icon(Icons.check),
                label: const Text('حفظ المنبه', style: TextStyle(fontSize: 16)),
                onPressed: () {
                  final a = widget.alarm;
                  Navigator.pop(
                    context,
                    Alarm(
                      id: a?.id ?? Store.nextId(),
                      label: lc.text.trim(),
                      hour: h,
                      minute: m,
                      days: days.toList()..sort(),
                      enabled: true,
                      color: color,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ======================= التركيز =======================
class RingPainter extends CustomPainter {
  final double p;
  final Color c, bg;
  RingPainter(this.p, this.c, this.bg);

  @override
  void paint(Canvas cv, Size sz) {
    final r = Rect.fromLTWH(10, 10, sz.width - 20, sz.height - 20);
    final bgp = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..color = bg;
    cv.drawArc(r, 0, 6.2832, false, bgp);
    final pp = p < 0 ? 0.0 : (p > 1 ? 1.0 : p);
    final fp = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round
      ..color = c;
    cv.drawArc(r, -1.5708, 6.2832 * pp, false, fp);
  }

  @override
  bool shouldRepaint(RingPainter o) => o.p != p || o.c != c || o.bg != bg;
}

class FocusPage extends StatefulWidget {
  const FocusPage({super.key});
  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> with AutomaticKeepAliveClientMixin {
  bool isFocus = true;
  bool running = false;
  DateTime? end;
  int total = 25 * 60;
  int remain = 25 * 60;
  int fMin = 25, bMin = 5;
  Timer? t;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final p = Store.p;
    fMin = p.getInt('fmin') ?? 25;
    bMin = p.getInt('bmin') ?? 5;
    isFocus = p.getBool('f_isfocus') ?? true;
    total = remain = (isFocus ? fMin : bMin) * 60;
    final e = p.getInt('f_end') ?? 0;
    if (e > 0) {
      end = DateTime.fromMillisecondsSinceEpoch(e);
      total = p.getInt('f_total') ?? total;
      running = true;
      if (!end!.isAfter(DateTime.now())) {
        finish();
      } else {
        startTicker();
      }
    }
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  int get secondsLeft {
    if (!running || end == null) return remain;
    final s = (end!.difference(DateTime.now()).inMilliseconds / 1000).ceil();
    return s < 0 ? 0 : s;
  }

  void startTicker() {
    t?.cancel();
    t = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      if (secondsLeft <= 0) {
        finish();
      } else {
        setState(() {});
      }
    });
  }

  void start() {
    end = DateTime.now().add(Duration(seconds: remain));
    running = true;
    Store.p.setInt('f_end', end!.millisecondsSinceEpoch);
    Store.p.setInt('f_total', total);
    Notif.ask();
    Notif.pomo(end!, isFocus);
    startTicker();
    setState(() {});
  }

  void pause() {
    remain = secondsLeft;
    running = false;
    end = null;
    t?.cancel();
    Store.p.remove('f_end');
    Notif.cancelPomo();
    setState(() {});
  }

  void reset() {
    t?.cancel();
    running = false;
    end = null;
    Store.p.remove('f_end');
    Notif.cancelPomo();
    total = remain = (isFocus ? fMin : bMin) * 60;
    setState(() {});
  }

  void finish() {
    t?.cancel();
    running = false;
    end = null;
    Store.p.remove('f_end');
    if (isFocus) {
      Store.addMinutes(total ~/ 60).then((_) => tick.value++);
    }
    isFocus = !isFocus;
    Store.p.setBool('f_isfocus', isFocus);
    total = remain = (isFocus ? fMin : bMin) * 60;
    if (mounted) setState(() {});
  }

  void setDur(bool focus, int v) {
    if (running) return;
    setState(() {
      if (focus) {
        fMin = v;
        Store.p.setInt('fmin', v);
      } else {
        bMin = v;
        Store.p.setInt('bmin', v);
      }
      if (focus == isFocus) total = remain = v * 60;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    final s = secondsLeft;
    final col = isFocus ? cs.primary : Colors.orange;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(color: col.withOpacity(.12), borderRadius: BorderRadius.circular(30)),
            child: Text(isFocus ? '🎯 وقت التركيز' : '☕ وقت الاستراحة',
                style: TextStyle(color: col, fontWeight: FontWeight.bold, fontSize: 16)),
          ),
        ),
        const SizedBox(height: 24),
        Center(
          child: SizedBox(
            width: 270,
            height: 270,
            child: CustomPaint(
              painter: RingPainter(total == 0 ? 0 : s / total, col, cs.surfaceContainerHighest),
              child: Center(
                child: Text('${two(s ~/ 60)}:${two(s % 60)}',
                    style: const TextStyle(fontSize: 56, fontWeight: FontWeight.bold)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.filledTonal(
              iconSize: 28,
              onPressed: reset,
              icon: const Icon(Icons.refresh),
            ),
            const SizedBox(width: 20),
            SizedBox(
              width: 80,
              height: 80,
              child: FilledButton(
                style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero),
                onPressed: running ? pause : start,
                child: Icon(running ? Icons.pause : Icons.play_arrow, size: 42),
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        const Text('مدة التركيز (دقيقة)', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final v in [15, 25, 45, 60])
              ChoiceChip(
                label: Text('$v'),
                selected: fMin == v,
                onSelected: running ? null : (_) => setDur(true, v),
              ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('مدة الاستراحة (دقيقة)', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final v in [5, 10, 15])
              ChoiceChip(
                label: Text('$v'),
                selected: bMin == v,
                onSelected: running ? null : (_) => setDur(false, v),
              ),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          'هيرن عليك المنبه لما الوقت يخلص حتى لو التطبيق مقفول، وكل جلسة تركيز بتتسجل في إحصائياتك.',
          style: TextStyle(color: Colors.grey, fontSize: 12),
        ),
      ],
    );
  }
}

// ======================= الإحصائيات =======================
class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  int streak(Map<String, int> s) {
    var d = DateTime.now();
    if ((s[dayKey(d)] ?? 0) == 0) d = d.subtract(const Duration(days: 1));
    var c = 0;
    while ((s[dayKey(d)] ?? 0) > 0) {
      c++;
      d = d.subtract(const Duration(days: 1));
    }
    return c;
  }

  String hm(int m) => m >= 60 ? '${m ~/ 60}س ${m % 60}د' : '$mد';

  Future<void> manual(BuildContext c) async {
    final ctl = TextEditingController();
    final v = await showDialog<int>(
      context: c,
      builder: (d) => AlertDialog(
        title: const Text('سجّل وقت مذاكرة'),
        content: TextField(
          controller: ctl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'عدد الدقايق'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, int.tryParse(ctl.text.trim())), child: const Text('حفظ')),
        ],
      ),
    );
    if (v != null && v > 0) {
      await Store.addMinutes(v);
      tick.value++;
    }
  }

  Widget box(BuildContext c, String title, String val, IconData ic) {
    final cs = Theme.of(c).colorScheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(20)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(ic, color: cs.onPrimaryContainer),
            const SizedBox(height: 8),
            Text(val,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: cs.onPrimaryContainer)),
            Text(title, style: TextStyle(color: cs.onPrimaryContainer.withOpacity(.8))),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ValueListenableBuilder<int>(
      valueListenable: tick,
      builder: (_, __, ___) {
        final s = Store.stats();
        final now = DateTime.now();
        final today = s[dayKey(now)] ?? 0;
        final total = s.values.fold<int>(0, (a, b) => a + b);
        final week = [for (var i = 6; i >= 0; i--) now.subtract(Duration(days: i))];
        final vals = week.map((d) => s[dayKey(d)] ?? 0).toList();
        final weekSum = vals.fold<int>(0, (a, b) => a + b);
        final mx = vals.fold<int>(1, (a, b) => b > a ? b : a);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(children: [
              box(context, 'مذاكرة النهارده', hm(today), Icons.today),
              const SizedBox(width: 12),
              box(context, 'أيام متتالية', '${streak(s)} 🔥', Icons.local_fire_department),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              box(context, 'الأسبوع ده', hm(weekSum), Icons.date_range),
              const SizedBox(width: 12),
              box(context, 'الإجمالي', hm(total), Icons.emoji_events),
            ]),
            const SizedBox(height: 20),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('آخر 7 أيام', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 150,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var i = 0; i < 7; i++)
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(vals[i] > 0 ? '${vals[i]}' : '', style: const TextStyle(fontSize: 10)),
                                  const SizedBox(height: 4),
                                  Container(
                                    height: 4 + 100.0 * vals[i] / mx,
                                    margin: const EdgeInsets.symmetric(horizontal: 6),
                                    decoration: BoxDecoration(
                                      color: vals[i] > 0 ? cs.primary : cs.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(dayShort[week[i].weekday - 1], style: const TextStyle(fontSize: 12)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text('الأرقام بالدقايق', style: TextStyle(color: Colors.grey, fontSize: 11)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.all(14)),
              onPressed: () => manual(context),
              icon: const Icon(Icons.add),
              label: const Text('سجّل مذاكرة يدوي'),
            ),
          ],
        );
      },
    );
  }
}

// ======================= الامتحانات =======================
class ExamsPage extends StatefulWidget {
  const ExamsPage({super.key});
  @override
  State<ExamsPage> createState() => _ExamsPageState();
}

class _ExamsPageState extends State<ExamsPage> {
  List<Map<String, dynamic>> list = [];

  @override
  void initState() {
    super.initState();
    list = Store.exams();
  }

  int daysLeft(int ms) {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final ed = DateTime(d.year, d.month, d.day);
    return (ed.difference(today).inHours / 24).round();
  }

  Future<void> add() async {
    final ctl = TextEditingController();
    DateTime? date;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('امتحان جديد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: ctl, decoration: const InputDecoration(labelText: 'اسم المادة')),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text(date == null ? 'اختار التاريخ' : fmtDate(date!)),
                onPressed: () async {
                  final x = await showDatePicker(
                    context: d,
                    initialDate: DateTime.now().add(const Duration(days: 7)),
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 1500)),
                  );
                  if (x != null) set(() => date = x);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true || date == null || ctl.text.trim().isEmpty) return;
    list.add({'n': ctl.text.trim(), 'd': date!.millisecondsSinceEpoch});
    list.sort((a, b) => (a['d'] as int).compareTo(b['d'] as int));
    await Store.saveExams(list);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: add,
        icon: const Icon(Icons.add),
        label: const Text('امتحان جديد'),
      ),
      body: list.isEmpty
          ? const Center(child: Text('ضيف امتحاناتك وتابع العد التنازلي ⏳', style: TextStyle(color: Colors.grey)))
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final e = list[i];
                final dl = daysLeft(e['d'] as int);
                final col = dl < 0
                    ? Colors.grey
                    : dl <= 3
                        ? Colors.red
                        : dl <= 10
                            ? Colors.orange
                            : Colors.teal;
                final txt = dl < 0 ? 'خلص' : (dl == 0 ? 'النهارده' : 'فاضل $dl يوم');
                return Dismissible(
                  key: ValueKey('${e['n']}${e['d']}'),
                  onDismissed: (_) async {
                    list.removeAt(i);
                    await Store.saveExams(list);
                    if (mounted) setState(() {});
                  },
                  background: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(20)),
                    alignment: AlignmentDirectional.centerEnd,
                    padding: const EdgeInsetsDirectional.only(end: 24),
                    child: const Icon(Icons.delete, color: Colors.white),
                  ),
                  child: Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      leading: CircleAvatar(backgroundColor: col.withOpacity(.15), child: Icon(Icons.school, color: col)),
                      title: Text(e['n'] as String, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(fmtDate(DateTime.fromMillisecondsSinceEpoch(e['d'] as int))),
                      trailing: Text(txt, style: TextStyle(color: col, fontWeight: FontWeight.bold, fontSize: 16)),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
