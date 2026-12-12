import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

late Database db;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  db = await openDatabase(
    p.join(await getDatabasesPath(), 'station.db'),
    version: 2,
    onUpgrade: (d, o, n) async {
      if (o < 2) {
        await d.execute(
            'ALTER TABLE nozzles ADD COLUMN active INTEGER DEFAULT 1');
        await d.execute(
            'CREATE TABLE IF NOT EXISTS fuel_prices(fuel TEXT PRIMARY KEY, retail REAL, wholesale REAL)');
        await d.execute(
            'INSERT OR IGNORE INTO fuel_prices(fuel, retail, wholesale) SELECT fuel, MAX(price), MAX(price) FROM nozzles GROUP BY fuel');
      }
    },
    onCreate: (d, v) async {
      await d.execute(
          'CREATE TABLE nozzles(id TEXT PRIMARY KEY, name TEXT, fuel TEXT, price REAL, last REAL, active INTEGER DEFAULT 1)');
      await d.execute(
          'CREATE TABLE fuel_prices(fuel TEXT PRIMARY KEY, retail REAL, wholesale REAL)');
      await d.insert('fuel_prices',
          {'fuel': 'بنزين', 'retail': 2.5, 'wholesale': 2.5});
      await d.insert('fuel_prices',
          {'fuel': 'ديزل', 'retail': 2.1, 'wholesale': 2.1});
      await d.execute(
          'CREATE TABLE shifts(id INTEGER PRIMARY KEY AUTOINCREMENT, worker TEXT, opened_at TEXT, closed_at TEXT, status TEXT, liters REAL, amount REAL, cash REAL, diff REAL, draft TEXT)');
      await d.execute(
          'CREATE TABLE meter_readings(id INTEGER PRIMARY KEY AUTOINCREMENT, shift_id INTEGER, nozzle_id TEXT, previous REAL, current REAL, returned REAL, price REAL, liters REAL, amount REAL)');
      final seed = <Map<String, Object?>>[
        {'id': 'n1', 'name': 'مضخة 1 – مسدس 1', 'fuel': 'بنزين', 'price': 2.5, 'last': 12500.0},
        {'id': 'n2', 'name': 'مضخة 1 – مسدس 2', 'fuel': 'بنزين', 'price': 2.5, 'last': 8300.0},
        {'id': 'n3', 'name': 'مضخة 2 – مسدس 1', 'fuel': 'ديزل', 'price': 2.1, 'last': 20100.0},
        {'id': 'n4', 'name': 'مضخة 2 – مسدس 2', 'fuel': 'ديزل', 'price': 2.1, 'last': 15750.0},
      ];
      for (final n in seed) {
        await d.insert('nozzles', n);
      }
    },
  );
  runApp(const App());
}

String fmt(num n) {
  final s = n.toStringAsFixed(2);
  return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
}

double? parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

Widget odo(String t) => Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
            color: const Color(0xFF0E1B26),
            borderRadius: BorderRadius.circular(4)),
        child: Text(t,
            style: const TextStyle(
                color: Color(0xFFF3C64A),
                fontFamily: 'monospace',
                fontSize: 22,
                fontWeight: FontWeight.w600,
                letterSpacing: 2)),
      ),
    );

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'محطة المحروقات',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B5C8A))),
      builder: (c, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const Home(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  List<Map<String, Object?>> nozzles = [];
  List<Map<String, Object?>> history = [];
  Map<String, Object?>? shift;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final n = await db.query('nozzles', where: 'active = 1', orderBy: 'id');
    final s = await db.query('shifts', where: "status = 'open'", limit: 1);
    final h = await db.query('shifts',
        where: "status = 'closed'", orderBy: 'id DESC', limit: 6);
    setState(() {
      nozzles = n;
      shift = s.isEmpty ? null : s.first;
      history = h;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (shift == null) {
      body = OpenView(nozzles: nozzles, history: history, onOpened: load);
    } else {
      body = ShiftView(
          key: ValueKey(shift!['id']),
          nozzles: nozzles,
          shift: shift!,
          onDone: load);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(shift == null ? 'محطة المحروقات' : 'وردية مفتوحة'),
        actions: shift == null && !loading
            ? [
                IconButton(
                  icon: const Icon(Icons.settings),
                  tooltip: 'الأسعار والمسدسات',
                  onPressed: () async {
                    await Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const SettingsPage()));
                    load();
                  },
                ),
              ]
            : null,
      ),
      body: body,
    );
  }
}

class OpenView extends StatefulWidget {
  final List<Map<String, Object?>> nozzles;
  final List<Map<String, Object?>> history;
  final Future<void> Function() onOpened;
  const OpenView(
      {super.key,
      required this.nozzles,
      required this.history,
      required this.onOpened});
  @override
  State<OpenView> createState() => _OpenViewState();
}

class _OpenViewState extends State<OpenView> {
  final worker = TextEditingController(text: 'عامل الوردية');

  @override
  void dispose() {
    worker.dispose();
    super.dispose();
  }

  Future<void> open() async {
    await db.insert('shifts', {
      'worker': worker.text.trim().isEmpty ? 'عامل الوردية' : worker.text.trim(),
      'opened_at': DateTime.now().toIso8601String(),
      'status': 'open',
      'draft': '{}',
    });
    await widget.onOpened();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text('آخر قراءة لكل مسدس (تُسحب تلقائيًا ولا تُعدَّل)',
            style: TextStyle(fontSize: 14)),
        const SizedBox(height: 8),
        for (final n in widget.nozzles)
          Card(
            child: ListTile(
              title: Text(n['name'] as String),
              subtitle: Text(n['fuel'] as String),
              trailing: odo(fmt(n['last'] as num)),
            ),
          ),
        const SizedBox(height: 10),
        TextField(
          controller: worker,
          decoration: const InputDecoration(
              labelText: 'اسم العامل', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: open, child: const Text('فتح وردية')),
        if (widget.history.isNotEmpty) ...[
          const SizedBox(height: 22),
          const Text('الورديات المغلقة',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          for (final h in widget.history)
            Card(
              child: ListTile(
                title: Text(h['worker'] as String),
                subtitle: Text(
                    '${(h['closed_at'] as String).substring(0, 16).replaceAll('T', ' ')}\n${fmt(h['liters'] as num)} لتر – ${fmt(h['amount'] as num)}'),
                isThreeLine: true,
                trailing: Text(
                  (h['diff'] as num).abs() < 0.005
                      ? 'مطابق'
                      : ((h['diff'] as num) < 0
                          ? 'عجز ${fmt(-(h['diff'] as num))}'
                          : 'زيادة ${fmt(h['diff'] as num)}'),
                  style: TextStyle(
                      color: (h['diff'] as num) < -0.005
                          ? Colors.red
                          : Colors.green[700]),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class R {
  final String? err;
  final double c, r, liters, amount;
  R(this.c, this.r, this.liters, this.amount) : err = null;
  R.err(this.err)
      : c = 0,
        r = 0,
        liters = 0,
        amount = 0;
}

class ShiftView extends StatefulWidget {
  final List<Map<String, Object?>> nozzles;
  final Map<String, Object?> shift;
  final Future<void> Function() onDone;
  const ShiftView(
      {super.key,
      required this.nozzles,
      required this.shift,
      required this.onDone});
  @override
  State<ShiftView> createState() => _ShiftViewState();
}

class _ShiftViewState extends State<ShiftView> {
  final Map<String, TextEditingController> cc = {};
  final Map<String, TextEditingController> rc = {};
  final cashC = TextEditingController();

  @override
  void initState() {
    super.initState();
    Map<String, dynamic> d = {};
    try {
      d = jsonDecode((widget.shift['draft'] as String?) ?? '{}')
          as Map<String, dynamic>;
    } catch (_) {}
    cashC.text = (d['cash'] as String?) ?? '';
    cashC.addListener(changed);
    for (final n in widget.nozzles) {
      final id = n['id'] as String;
      final x = d[id] as Map<String, dynamic>?;
      cc[id] = TextEditingController(text: (x?['c'] as String?) ?? '');
      rc[id] = TextEditingController(text: (x?['r'] as String?) ?? '');
      cc[id]!.addListener(changed);
      rc[id]!.addListener(changed);
    }
  }

  @override
  void dispose() {
    cashC.dispose();
    for (final c in cc.values) {
      c.dispose();
    }
    for (final c in rc.values) {
      c.dispose();
    }
    super.dispose();
  }

  void changed() {
    setState(() {});
    final d = <String, dynamic>{'cash': cashC.text};
    for (final n in widget.nozzles) {
      final id = n['id'] as String;
      d[id] = {'c': cc[id]!.text, 'r': rc[id]!.text};
    }
    db.update('shifts', {'draft': jsonEncode(d)},
        where: 'id = ?', whereArgs: [widget.shift['id']]);
  }

  R? calc(Map<String, Object?> n) {
    final id = n['id'] as String;
    if (cc[id]!.text.trim().isEmpty) return null;
    final c = parse(cc[id]!.text);
    if (c == null) return R.err('أدخل رقمًا صحيحًا');
    final last = (n['last'] as num).toDouble();
    final double r = parse(rc[id]!.text) ?? 0.0;
    if (c < last) return R.err('القراءة الحالية أقل من السابقة');
    if (r < 0 || r > c - last) return R.err('المرتجع أكبر من الكمية المباعة');
    final l = c - last - r;
    return R(c, r, l, l * (n['price'] as num).toDouble());
  }

  Future<void> closeShift(double tl, double tm, double cash) async {
    final batch = db.batch();
    for (final n in widget.nozzles) {
      final r = calc(n)!;
      batch.insert('meter_readings', {
        'shift_id': widget.shift['id'],
        'nozzle_id': n['id'],
        'previous': n['last'],
        'current': r.c,
        'returned': r.r,
        'price': n['price'],
        'liters': r.liters,
        'amount': r.amount,
      });
      batch.update('nozzles', {'last': r.c},
          where: 'id = ?', whereArgs: [n['id']]);
    }
    batch.update(
        'shifts',
        {
          'closed_at': DateTime.now().toIso8601String(),
          'status': 'closed',
          'liters': tl,
          'amount': tm,
          'cash': cash,
          'diff': cash - tm,
        },
        where: 'id = ?',
        whereArgs: [widget.shift['id']]);
    await batch.commit(noResult: true);
    await widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    double tl = 0, tm = 0;
    bool ok = true;
    final tiles = <Widget>[];
    for (final n in widget.nozzles) {
      final id = n['id'] as String;
      final r = calc(n);
      String res = '';
      Color col = Colors.green[800]!;
      if (r == null) {
        ok = false;
      } else if (r.err != null) {
        ok = false;
        res = r.err!;
        col = Colors.red;
      } else {
        tl += r.liters;
        tm += r.amount;
        res = '${fmt(r.liters)} لتر × ${fmt(n['price'] as num)} = ${fmt(r.amount)}';
      }
      tiles.add(Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(n['name'] as String,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('${n['fuel']} – ${fmt(n['price'] as num)} للتر'),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('القراءة السابقة'),
                  odo(fmt(n['last'] as num)),
                ],
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: cc[id],
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'القراءة الحالية',
                        border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: rc[id],
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'مرتجع للخزان',
                        border: OutlineInputBorder()),
                  ),
                ),
              ]),
              if (res.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(res, style: TextStyle(color: col)),
                ),
            ],
          ),
        ),
      ));
    }

    final cash = parse(cashC.text);
    String diffText = '';
    Color diffCol = Colors.green[800]!;
    if (cash == null) {
      ok = false;
    } else {
      final d = cash - tm;
      if (d.abs() < 0.005) {
        diffText = 'مطابق';
      } else if (d < 0) {
        diffText = 'عجز ${fmt(-d)}';
        diffCol = Colors.red;
      } else {
        diffText = 'زيادة ${fmt(d)}';
      }
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Text('${widget.shift['worker']} – منذ ${(widget.shift['opened_at'] as String).substring(0, 16).replaceAll('T', ' ')}'),
              const SizedBox(height: 8),
              ...tiles,
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('إجمالي مبيعات الوردية'),
                      Text(fmt(tm),
                          style: const TextStyle(
                              fontSize: 28, fontWeight: FontWeight.bold)),
                      Text('الكمية: ${fmt(tl)} لتر'),
                      const SizedBox(height: 12),
                      TextField(
                        controller: cashC,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'النقد المسلَّم للصندوق',
                            border: OutlineInputBorder()),
                      ),
                      if (diffText.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(diffText,
                              style: TextStyle(
                                  color: diffCol,
                                  fontWeight: FontWeight.bold)),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: ok ? () => closeShift(tl, tm, cash!) : null,
                child: const Padding(
                    padding: EdgeInsets.all(8), child: Text('إغلاق الوردية')),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<Map<String, Object?>> fuels = [];
  List<Map<String, Object?>> nozzles = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final f = await db.query('fuel_prices', orderBy: 'fuel');
    final n = await db.query('nozzles', where: 'active = 1', orderBy: 'id');
    setState(() {
      fuels = f;
      nozzles = n;
    });
  }

  void msg(String t) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  InputDecoration deco(String label) =>
      InputDecoration(labelText: label, border: const OutlineInputBorder());

  Future<void> fuelDialog({Map<String, Object?>? f}) async {
    final name = TextEditingController(text: f == null ? '' : f['fuel'] as String);
    final retail =
        TextEditingController(text: f == null ? '' : fmt(f['retail'] as num));
    final whole = TextEditingController(
        text: f == null ? '' : fmt(f['wholesale'] as num));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(f == null ? 'إضافة نوع وقود' : 'تعديل الأسعار'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: name, enabled: f == null, decoration: deco('اسم الوقود')),
            const SizedBox(height: 10),
            TextField(
                controller: retail,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: deco('سعر التجزئة للتر')),
            const SizedBox(height: 10),
            TextField(
                controller: whole,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: deco('سعر الجملة للتر')),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final nm = name.text.trim();
    final r = parse(retail.text);
    final w = parse(whole.text);
    if (nm.isEmpty || r == null || w == null || r < 0 || w < 0) {
      msg('أدخل اسمًا وأسعارًا صحيحة');
      return;
    }
    if (f == null) {
      await db.insert('fuel_prices', {'fuel': nm, 'retail': r, 'wholesale': w},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    } else {
      await db.update('fuel_prices', {'retail': r, 'wholesale': w},
          where: 'fuel = ?', whereArgs: [nm]);
    }
    await db.update('nozzles', {'price': r}, where: 'fuel = ?', whereArgs: [nm]);
    await load();
  }

  Future<void> nozzleDialog({Map<String, Object?>? n}) async {
    if (fuels.isEmpty) {
      msg('أضف نوع وقود أولًا');
      return;
    }
    final name = TextEditingController(text: n == null ? '' : n['name'] as String);
    final init = TextEditingController(text: '0');
    String? fuel =
        n == null ? fuels.first['fuel'] as String : n['fuel'] as String;
    final res = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(n == null ? 'إضافة مسدس' : 'تعديل المسدس'),
        content: StatefulBuilder(
          builder: (c2, setS) => SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: deco('اسم المسدس')),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: fuel,
                decoration: deco('نوع الوقود'),
                items: [
                  for (final f in fuels)
                    DropdownMenuItem(
                        value: f['fuel'] as String, child: Text(f['fuel'] as String)),
                ],
                onChanged: (v) => setS(() => fuel = v),
              ),
              if (n == null) ...[
                const SizedBox(height: 10),
                TextField(
                    controller: init,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: deco('قراءة العداد الحالية')),
              ],
            ]),
          ),
        ),
        actions: [
          if (n != null)
            TextButton(
                onPressed: () => Navigator.pop(c, 2),
                child: const Text('حذف', style: TextStyle(color: Colors.red))),
          TextButton(
              onPressed: () => Navigator.pop(c, 0), child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(c, 1), child: const Text('حفظ')),
        ],
      ),
    );
    if (res == null || res == 0) return;
    if (res == 2 && n != null) {
      await db.update('nozzles', {'active': 0},
          where: 'id = ?', whereArgs: [n['id']]);
      await load();
      return;
    }
    final nm = name.text.trim();
    if (nm.isEmpty || fuel == null) {
      msg('أدخل اسم المسدس');
      return;
    }
    final price = (fuels.firstWhere((x) => x['fuel'] == fuel)['retail'] as num)
        .toDouble();
    if (n == null) {
      final r0 = parse(init.text);
      if (r0 == null || r0 < 0) {
        msg('أدخل قراءة صحيحة');
        return;
      }
      await db.insert('nozzles', {
        'id': 'n${DateTime.now().millisecondsSinceEpoch}',
        'name': nm,
        'fuel': fuel,
        'price': price,
        'last': r0,
        'active': 1,
      });
    } else {
      await db.update('nozzles', {'name': nm, 'fuel': fuel, 'price': price},
          where: 'id = ?', whereArgs: [n['id']]);
    }
    await load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الأسعار والمسدسات')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const Text('أسعار الوقود',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          for (final f in fuels)
            Card(
              child: ListTile(
                title: Text(f['fuel'] as String),
                subtitle: Text(
                    'تجزئة: ${fmt(f['retail'] as num)} – جملة: ${fmt(f['wholesale'] as num)}'),
                trailing: const Icon(Icons.edit),
                onTap: () => fuelDialog(f: f),
              ),
            ),
          OutlinedButton(
              onPressed: () => fuelDialog(), child: const Text('إضافة نوع وقود')),
          const SizedBox(height: 22),
          const Text('المسدسات',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          for (final n in nozzles)
            Card(
              child: ListTile(
                title: Text(n['name'] as String),
                subtitle: Text(
                    '${n['fuel']} – ${fmt(n['price'] as num)} للتر – آخر قراءة ${fmt(n['last'] as num)}'),
                trailing: const Icon(Icons.edit),
                onTap: () => nozzleDialog(n: n),
              ),
            ),
          OutlinedButton(
              onPressed: () => nozzleDialog(), child: const Text('إضافة مسدس')),
          const SizedBox(height: 10),
          const Text(
              'تغيير الأسعار يسري على الورديات الجديدة فقط، والورديات المغلقة تحتفظ بأسعارها.',
              style: TextStyle(fontSize: 13)),
        ],
      ),
    );
  }
}
