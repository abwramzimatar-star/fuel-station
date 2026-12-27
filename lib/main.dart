import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

late Database db;
const fuels = ['بنزين', 'ديزل', 'كيروسين'];
const invoiceTypes = ['شراء', 'بيع', 'مرتجع شراء', 'مرتجع بيع'];
const brand = Color(0xFF0B5D4E);
Map<String, String> cfg = {};
String? warning;
String place(String id) =>
    cfg['name_$id'] ??
    (id == 'main' ? 'المخزن الرئيسي' : 'محطة ${id.substring(1)}');
Map<String, String> places() =>
    {for (final i in ['s1', 's2', 's3', 's4', 'main']) i: place(i)};

Future<void> upgrade(Database d, int from, int to) async {
  await d.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)');
  await d.execute(
      'CREATE TABLE stock_moves(id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT, from_loc TEXT, to_loc TEXT, fuel TEXT, qty REAL, note TEXT, created_at TEXT)');
  await d.execute('ALTER TABLE invoices ADD COLUMN loc TEXT');
  await d.execute('ALTER TABLE shifts ADD COLUMN fuel TEXT');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  db = await openDatabase(p.join(await getDatabasesPath(), 'fuel_v2.db'),
      version: 2, onUpgrade: upgrade, onCreate: (d, v) async {
    await createDb(d, v);
    await upgrade(d, 1, v);
  });
  for (final r in await db.query('settings')) {
    cfg['${r['k']}'] = '${r['v']}';
  }
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
        colorSchemeSeed: brand,
        scaffoldBackgroundColor: const Color(0xFFF2F6F5),
        appBarTheme: const AppBarTheme(
            backgroundColor: brand, foregroundColor: Colors.white)),
    builder: (c, child) =>
        Directionality(textDirection: TextDirection.rtl, child: child!),
    home: const Home(),
  ));
}

Future<void> createDb(Database d, int v) async {
  const id = 'id INTEGER PRIMARY KEY AUTOINCREMENT';
  for (final sql in [
    'CREATE TABLE cashboxes(id TEXT PRIMARY KEY, name TEXT, station_id TEXT, balance REAL DEFAULT 0, updated_at TEXT)',
    'CREATE TABLE nozzles($id, station_id TEXT, name TEXT, fuel TEXT, price REAL, last_reading REAL)',
    'CREATE TABLE stock(station_id TEXT, fuel TEXT, qty REAL, PRIMARY KEY(station_id, fuel))',
    'CREATE TABLE parties($id, name TEXT, kind TEXT, balance REAL DEFAULT 0)',
    'CREATE TABLE shifts($id, station_id TEXT, nozzle TEXT, worker TEXT, prev REAL, curr REAL, price REAL, total REAL, credit REAL, created_at TEXT)',
    'CREATE TABLE invoices($id, station_id TEXT, type TEXT, party TEXT, fuel TEXT, qty REAL, price REAL, total REAL, paid REAL, created_at TEXT)',
    'CREATE TABLE cash_movements($id, from_cashbox_id TEXT, to_cashbox_id TEXT, station_id TEXT, amount REAL, type TEXT, note TEXT, created_at TEXT)',
    'CREATE TABLE records($id, kind TEXT, name TEXT, amount REAL, note TEXT)',
  ]) {
    await d.execute(sql);
  }
  await d.insert('cashboxes', {'id': 'main', 'name': 'الصندوق الرئيسي'});
  for (var i = 1; i <= 4; i++) {
    await d.insert('cashboxes',
        {'id': 's$i', 'name': 'صندوق محطة $i', 'station_id': 's$i'});
  }
}

String now() => DateTime.now().toIso8601String();
String fmt(Object? v) => ((v ?? 0) as num).toStringAsFixed(2);

double number(String? s) {
  var t = (s ?? '').trim().replaceAll('٫', '.').replaceAll(RegExp('[,٬]'), '');
  for (var i = 0; i < 10; i++) {
    t = t.replaceAll('٠١٢٣٤٥٦٧٨٩'[i], '$i');
  }
  if (t.isEmpty) return 0;
  final n = double.tryParse(t);
  if (n == null || !n.isFinite || n < 0) throw StateError('رقم غير صالح: $s');
  return n;
}

Future<void> moveCash(Transaction t, String? from, String? to, double amount,
    String type, String note, String station) async {
  if (amount <= 0) return;
  if (from != null) {
    final n = await t.rawUpdate(
        'UPDATE cashboxes SET balance = balance - ?, updated_at = ? WHERE id = ? AND balance >= ?',
        [amount, now(), from, amount]);
    if (n == 0) throw StateError('رصيد الصندوق غير كافٍ');
  }
  if (to != null) {
    final n = await t.rawUpdate(
        'UPDATE cashboxes SET balance = balance + ?, updated_at = ? WHERE id = ?',
        [amount, now(), to]);
    if (n == 0) throw StateError('الصندوق المستهدف غير موجود');
  }
  await t.insert('cash_movements', {
    'from_cashbox_id': from,
    'to_cashbox_id': to,
    'station_id': station,
    'amount': amount,
    'type': type,
    'note': note,
    'created_at': now(),
  });
}

Future<void> addStock(
    Transaction t, String station, String fuel, double qty) async {
  await t.rawInsert(
      'INSERT OR IGNORE INTO stock VALUES(?, ?, 0)', [station, fuel]);
  await t.rawUpdate(
      'UPDATE stock SET qty = qty + ? WHERE station_id = ? AND fuel = ?',
      [qty, station, fuel]);
  if (qty >= 0) return;
  final r = await t.query('stock',
      where: 'station_id = ? AND fuel = ?', whereArgs: [station, fuel]);
  if ((r.first['qty'] as num) >= -0.001) return;
  if (cfg['neg'] != '1') {
    throw StateError(
        'الكمية غير كافية في ${place(station)}. يمكن السماح بالسالب من الإعدادات');
  }
  warning = 'تنبيه: رصيد $fuel في ${place(station)} أصبح بالسالب';
}

class Field {
  final String key, label;
  final Map<String, String>? options;
  final bool numeric;
  final String initial;
  Field(this.key, this.label,
      {this.options, this.numeric = false, this.initial = ''});
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String station = 's1';
  int tab = 0;

  void message(Object e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(e is StateError ? e.message : 'تعذر الحفظ: $e')));

  Future<void> form(String title, List<Field> fields,
      Future<void> Function(Map<String, String>) save) async {
    final values = {
      for (final f in fields)
        f.key: f.options == null || f.options!.containsKey(f.initial)
            ? f.initial
            : f.options!.keys.first
    };
    var busy = false;
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final f in fields)
              f.options != null
                  ? DropdownButtonFormField<String>(
                      initialValue: values[f.key],
                      isExpanded: true,
                      decoration: InputDecoration(labelText: f.label),
                      items: [
                        for (final o in f.options!.entries)
                          DropdownMenuItem(value: o.key, child: Text(o.value))
                      ],
                      onChanged: (v) => values[f.key] = v!,
                    )
                  : TextFormField(
                      initialValue: f.initial,
                      keyboardType: f.numeric
                          ? const TextInputType.numberWithOptions(decimal: true)
                          : TextInputType.text,
                      decoration: InputDecoration(labelText: f.label),
                      onChanged: (v) => values[f.key] = v,
                    ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(
              onPressed: () async {
                if (busy) return;
                busy = true;
                try {
                  warning = null;
                  await save(values);
                  if (c.mounted) Navigator.pop(c);
                  if (mounted) {
                    setState(() {});
                    if (warning != null) message(StateError(warning!));
                  }
                } catch (e) {
                  busy = false;
                  if (mounted) message(e);
                }
              },
              child: const Text('حفظ')),
        ],
      ),
    );
  }

  String need(Map<String, String> v, String key) {
    final s = (v[key] ?? '').trim();
    if (s.isEmpty) throw StateError('أكمل الحقول المطلوبة');
    return s;
  }

  double positive(Map<String, String> v, String key) {
    final n = number(v[key]);
    if (n <= 0) throw StateError('يجب إدخال رقم أكبر من صفر');
    return n;
  }

  Future<Map<String, String>> options(String table,
      {String? where, bool none = false}) async {
    final rows = await db.query(table, where: where);
    return {
      if (none) '': 'بدون',
      for (final r in rows) '${r['id']}': '${r['name']}'
    };
  }

  // الوردية والعدادات
  void addNozzle() => form('فوهة جديدة', [
        Field('name', 'اسم الفوهة'),
        Field('fuel', 'الوقود', options: {for (final f in fuels) f: f}),
        Field('price', 'سعر اللتر', numeric: true),
        Field('last', 'قراءة العداد الحالية', numeric: true),
      ], (v) async {
        await db.insert('nozzles', {
          'station_id': station,
          'name': need(v, 'name'),
          'fuel': v['fuel'],
          'price': positive(v, 'price'),
          'last_reading': number(v['last']),
        });
      });

  Future<void> closeShift(Map<String, Object?> n) async {
    final customers =
        await options('parties', where: "kind = 'عميل'", none: true);
    final sid = station;
    await form('${n['name']} - السابقة ${fmt(n['last_reading'])}', [
      Field('worker', 'اسم العامل'),
      Field('curr', 'القراءة الحالية', numeric: true),
      Field('credit', 'مبلغ البيع الآجل', numeric: true),
      Field('customer', 'عميل الآجل', options: customers),
    ], (v) async {
      await db.transaction((t) async {
        final fresh =
            (await t.query('nozzles', where: 'id = ?', whereArgs: [n['id']]))
                .first;
        final prev = (fresh['last_reading'] as num).toDouble();
        final price = (fresh['price'] as num).toDouble();
        final curr = positive(v, 'curr');
        if (curr <= prev) throw StateError('القراءة يجب أن تتجاوز السابقة');
        final total = (curr - prev) * price;
        final credit = number(v['credit']);
        if (credit > total) throw StateError('الآجل أكبر من قيمة المبيعات');
        if (credit > 0) {
          if (v['customer']!.isEmpty) throw StateError('حدد عميل الآجل');
          await t.rawUpdate(
              'UPDATE parties SET balance = balance + ? WHERE id = ?',
              [credit, v['customer']]);
        }
        await t.update('nozzles', {'last_reading': curr},
            where: 'id = ?', whereArgs: [n['id']]);
        await addStock(t, sid, '${fresh['fuel']}', prev - curr);
        await moveCash(t, null, sid, total - credit, 'مبيعات وردية',
            need(v, 'worker'), sid);
        await t.insert('shifts', {
          'station_id': sid,
          'nozzle': fresh['name'],
          'fuel': fresh['fuel'],
          'worker': need(v, 'worker'),
          'prev': prev,
          'curr': curr,
          'price': price,
          'total': total,
          'credit': credit,
          'created_at': now(),
        });
      });
    });
  }

  void editPrice(Map<String, Object?> n) => form('سعر ${n['name']}', [
        Field('price', 'سعر اللتر',
            numeric: true, initial: '${n['price']}'),
      ], (v) async {
        await db.update('nozzles', {'price': positive(v, 'price')},
            where: 'id = ?', whereArgs: [n['id']]);
      });

  // الفواتير
  Future<void> addInvoice() async {
    final parties = await db.query('parties');
    final boxes = await options('cashboxes',
        where: "station_id = '$station' OR station_id IS NULL");
    final sid = station;
    await form('فاتورة جديدة', [
      Field('type', 'النوع', options: {for (final x in invoiceTypes) x: x}),
      Field('party', 'المورد أو العميل', options: {
        '': 'نقدي',
        for (final r in parties) '${r['id']}': '${r['name']} (${r['kind']})'
      }),
      Field('loc', 'المخزن', options: places(), initial: sid),
      Field('fuel', 'الوقود', options: {for (final f in fuels) f: f}),
      Field('qty', 'الكمية باللتر', numeric: true),
      Field('price', 'سعر اللتر', numeric: true),
      Field('paid', 'المبلغ المدفوع', numeric: true),
      Field('box', 'الصندوق', options: boxes),
    ], (v) async {
      final type = v['type']!;
      final buying = type == 'شراء' || type == 'مرتجع شراء';
      final isReturn = type.startsWith('مرتجع');
      final stockSign = (type == 'شراء' || type == 'مرتجع بيع') ? 1 : -1;
      final qty = positive(v, 'qty');
      final total = qty * positive(v, 'price');
      final paid = number(v['paid']);
      if (paid > total + 0.001) throw StateError('المدفوع أكبر من الإجمالي');
      final rest = total - paid;
      var partyName = 'نقدي';
      if (v['party']!.isNotEmpty) {
        final party =
            parties.firstWhere((r) => '${r['id']}' == v['party']);
        if (party['kind'] != (buying ? 'مورد' : 'عميل')) {
          throw StateError(buying ? 'اختر مورداً' : 'اختر عميلاً');
        }
        partyName = '${party['name']}';
      } else if (rest > 0.001) {
        throw StateError('البيع أو الشراء الآجل يحتاج اسم الطرف');
      }
      await db.transaction((t) async {
        await addStock(t, v['loc']!, v['fuel']!, stockSign * qty);
        final box = v['box']!;
        await moveCash(t, stockSign > 0 ? box : null,
            stockSign < 0 ? box : null, paid, 'فاتورة $type', partyName, sid);
        if (v['party']!.isNotEmpty) {
          await t.rawUpdate(
              'UPDATE parties SET balance = balance + ? WHERE id = ?',
              [isReturn ? -rest : rest, v['party']]);
        }
        await t.insert('invoices', {
          'station_id': sid,
          'type': type,
          'loc': v['loc'],
          'party': partyName,
          'fuel': v['fuel'],
          'qty': qty,
          'price': number(v['price']),
          'total': total,
          'paid': paid,
          'created_at': now(),
        });
      });
    });
  }

  // الصناديق
  Future<void> cashAction(String kind) async {
    final boxes = await options('cashboxes');
    final parties = await db.query('parties');
    final sid = station;
    if (kind == 'سند' && parties.isEmpty) {
      message(StateError('أضف عميلاً أو مورداً أولاً'));
      return;
    }
    await form(kind, [
      if (kind == 'سند')
        Field('party', 'الطرف', options: {
          for (final r in parties)
            '${r['id']}':
                '${r['name']} (${r['kind']}: ${fmt(r['balance'])})'
        }),
      Field('box', kind == 'تحويل' ? 'من صندوق' : 'الصندوق', options: {
        if (boxes.containsKey(sid)) sid: boxes[sid]!,
        ...boxes
      }),
      if (kind == 'تحويل') Field('to', 'إلى صندوق', options: boxes),
      Field('amount', kind == 'جرد الصندوق' ? 'المبلغ الفعلي' : 'المبلغ',
          numeric: true),
      Field('note', 'البيان'),
    ], (v) async {
      final amount = kind == 'جرد الصندوق'
          ? number(need(v, 'amount'))
          : positive(v, 'amount');
      final box = v['box']!;
      final note = v['note'] ?? '';
      if (kind == 'تحويل' && box == v['to']) {
        throw StateError('لا يمكن التحويل إلى الصندوق نفسه');
      }
      await db.transaction((t) async {
        if (kind == 'جرد الصندوق') {
          final r = await t.query('cashboxes', where: 'id = ?', whereArgs: [box]);
          final diff = amount - (r.first['balance'] as num);
          await moveCash(t, diff < 0 ? box : null, diff > 0 ? box : null,
              diff.abs(), 'تسوية جرد صندوق', note, sid);
        } else if (kind == 'تحويل') {
          await moveCash(t, box, v['to'], amount, kind, note, sid);
        } else if (kind == 'مصروف') {
          await moveCash(t, box, null, amount, kind, need(v, 'note'), sid);
        } else if (kind == 'رأس مال') {
          await moveCash(t, null, box, amount, kind, note, sid);
        } else {
          final party =
              parties.firstWhere((r) => '${r['id']}' == v['party']);
          final customer = party['kind'] == 'عميل';
          await moveCash(
              t,
              customer ? null : box,
              customer ? box : null,
              amount,
              customer ? 'سند قبض' : 'سند صرف',
              '${party['name']} $note',
              sid);
          await t.rawUpdate(
              'UPDATE parties SET balance = balance - ? WHERE id = ?',
              [amount, v['party']]);
        }
      });
    });
  }

  void addBox() => form('صندوق أو بنك أو صراف', [Field('name', 'الاسم')],
          (v) async {
        await db.insert('cashboxes', {
          'id': 'b${DateTime.now().microsecondsSinceEpoch}',
          'name': need(v, 'name')
        });
      });

  // السجلات
  void addParty() => form('عميل أو مورد', [
        Field('name', 'الاسم'),
        Field('kind', 'النوع', options: {'عميل': 'عميل', 'مورد': 'مورد'}),
      ], (v) async {
        await db.insert(
            'parties', {'name': need(v, 'name'), 'kind': v['kind']});
      });

  void addRecord() => form('موظف أو أصل', [
        Field('kind', 'النوع', options: {'موظف': 'موظف', 'أصل': 'أصل'}),
        Field('name', 'الاسم'),
        Field('amount', 'الراتب أو قيمة الأصل', numeric: true),
        Field('note', 'ملاحظات'),
      ], (v) async {
        await db.insert('records', {
          'kind': v['kind'],
          'name': need(v, 'name'),
          'amount': number(v['amount']),
          'note': v['note'],
        });
      });

  Future<void> stockAction(String kind) async {
    final transfer = kind == 'تحويل مخزني';
    await form(kind, [
      Field('loc', transfer ? 'من مخزن' : 'المخزن',
          options: places(), initial: station),
      if (transfer) Field('to', 'إلى مخزن', options: places(), initial: 'main'),
      if (kind == 'تسوية')
        Field('dir', 'نوع التسوية',
            options: {'in': 'زيادة', 'out': 'عجز أو تالف'}),
      Field('fuel', 'الوقود', options: {for (final f in fuels) f: f}),
      Field('qty', kind == 'جرد' ? 'الكمية الفعلية' : 'الكمية باللتر',
          numeric: true),
      Field('note', 'البيان'),
    ], (v) async {
      final loc = v['loc']!, fuel = v['fuel']!;
      if (transfer && loc == v['to']) throw StateError('اختر مخزنين مختلفين');
      await db.transaction((t) async {
        var qty = kind == 'جرد' ? number(need(v, 'qty')) : positive(v, 'qty');
        if (kind == 'جرد') {
          final r = await t.query('stock',
              where: 'station_id = ? AND fuel = ?', whereArgs: [loc, fuel]);
          qty -= r.isEmpty ? 0 : r.first['qty'] as num;
        }
        if (v['dir'] == 'out') qty = -qty;
        await addStock(t, loc, fuel, transfer ? -qty : qty);
        if (transfer) await addStock(t, v['to']!, fuel, qty);
        await t.insert('stock_moves', {
          'type': kind,
          'from_loc': loc,
          'to_loc': transfer ? v['to'] : loc,
          'fuel': fuel,
          'qty': qty,
          'note': v['note'],
          'created_at': now(),
        });
      });
    });
  }

  void rename(Map<String, Object?> box) => form('تعديل اسم الصندوق', [
        Field('name', 'الاسم', initial: '${box['name']}'),
      ], (v) async {
        await db.update('cashboxes', {'name': need(v, 'name')},
            where: 'id = ?', whereArgs: [box['id']]);
      });

  void settings() => form('الإعدادات', [
        for (final e in places().entries)
          Field('name_${e.key}', 'اسم ${e.key == 'main' ? 'المخزن الرئيسي' : 'المحطة ${e.key.substring(1)}'}',
              initial: e.value),
        Field('neg', 'البيع بالسالب',
            options: {'0': 'ممنوع', '1': 'مسموح مع تنبيه'},
            initial: cfg['neg'] ?? '0'),
      ], (v) async {
        for (final e in v.entries) {
          if (e.value.trim().isEmpty) continue;
          await db.rawInsert('INSERT OR REPLACE INTO settings VALUES(?, ?)',
              [e.key, e.value.trim()]);
          cfg[e.key] = e.value.trim();
        }
      });

  Widget tile(String title, Object? value, IconData icon, Color color,
          [VoidCallback? tap, VoidCallback? hold]) =>
      GestureDetector(
        onTap: tap,
        onLongPress: hold,
        child: Container(
          width: (MediaQuery.sizeOf(context).width - 32) / 2,
          margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              gradient: LinearGradient(
                  colors: [color, Color.lerp(color, Colors.black, .3)!]),
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [
                BoxShadow(
                    color: Colors.black26, blurRadius: 6, offset: Offset(0, 3))
              ]),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: Colors.white70, size: 28),
            const SizedBox(height: 10),
            Text(title, style: const TextStyle(color: Colors.white)),
            FittedBox(
                child: Text(fmt(value),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold))),
          ]),
        ),
      );

  Future<List<Widget>> dashboard(
      Widget Function(String, String, [String?]) row,
      Widget Function(String) head) async {
    Future<num> one(String sql) async =>
        ((await db.rawQuery(sql)).first['x'] ?? 0) as num;
    final cost = {
      for (final r in await db.rawQuery(
          "SELECT fuel, SUM(total)/SUM(qty) c FROM invoices WHERE type = 'شراء' GROUP BY fuel"))
        r['fuel']: r['c'] as num
    };
    num value = 0, cogs = 0;
    for (final r in await db.query('stock')) {
      value += (r['qty'] as num) * (cost[r['fuel']] ?? 0);
    }
    for (final r in await db.rawQuery(
        "SELECT fuel, SUM(curr - prev) q FROM shifts GROUP BY fuel UNION ALL SELECT fuel, SUM(CASE type WHEN 'بيع' THEN qty ELSE -qty END) q FROM invoices WHERE type IN ('بيع', 'مرتجع بيع') GROUP BY fuel")) {
      cogs += (r['q'] as num) * (cost[r['fuel']] ?? 0);
    }
    final sales = await one('SELECT SUM(total) x FROM shifts') +
        await one(
            "SELECT SUM(CASE type WHEN 'بيع' THEN total ELSE -total END) x FROM invoices WHERE type IN ('بيع', 'مرتجع بيع')");
    final expenses = await one(
        "SELECT SUM(amount) x FROM cash_movements WHERE type = 'مصروف'");
    return [
      Wrap(children: [
        tile('المتبقي عند العملاء',
            await one("SELECT SUM(balance) x FROM parties WHERE kind = 'عميل'"),
            Icons.people, const Color(0xFF1565C0)),
        tile('المتبقي للموردين',
            await one("SELECT SUM(balance) x FROM parties WHERE kind = 'مورد'"),
            Icons.local_shipping, const Color(0xFFC62828)),
        tile('قيمة المخزون', value, Icons.oil_barrel, const Color(0xFFEF6C00)),
        tile('الصناديق والبنوك',
            await one('SELECT SUM(balance) x FROM cashboxes'),
            Icons.account_balance, brand, () => setState(() => tab = 3)),
      ]),
      head('قائمة الدخل المبسطة (كل المحطات)'),
      row('صافي المبيعات', '', fmt(sales)),
      row('تكلفة المبيعات (متوسط الشراء)', '', fmt(cogs)),
      row('المصروفات', '', fmt(expenses)),
      row('صافي الربح التقريبي', 'لا يشمل فروقات الجرد والتسويات',
          fmt(sales - cogs - expenses)),
    ];
  }

  Future<List<Widget>> content() async {
    Widget row(String title, String sub, [String? end, VoidCallback? tap,
            VoidCallback? hold]) =>
        Card(
            child: ListTile(
                title: Text(title),
                subtitle: Text(sub),
                trailing: end == null
                    ? null
                    : Text(end,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                onTap: tap,
                onLongPress: hold));
    Widget head(String s) => Padding(
        padding: const EdgeInsets.all(8),
        child: Text(s, style: Theme.of(context).textTheme.titleMedium));
    Widget button(String s, VoidCallback f) => Padding(
        padding: const EdgeInsets.all(4),
        child: FilledButton.tonal(onPressed: f, child: Text(s)));
    String day(Object? s) => '$s'.substring(0, 16).replaceFirst('T', ' ');
    Future<List<Map<String, Object?>>> mine(String table) => db.query(table,
        where: 'station_id = ?',
        whereArgs: [station],
        orderBy: table == 'nozzles' ? 'id' : 'id DESC',
        limit: 100);

    if (tab == 0) return dashboard(row, head);
    if (tab == 1) {
      final nozzles = await mine('nozzles');
      final shifts = await mine('shifts');
      return [
        Wrap(children: [button('إضافة فوهة', addNozzle)]),
        head('اضغط الفوهة لإغلاق الوردية، واضغط مطولاً لتعديل السعر'),
        for (final n in nozzles)
          row('${n['name']} - ${n['fuel']}', 'سعر اللتر ${fmt(n['price'])}',
              fmt(n['last_reading']), () => closeShift(n), () => editPrice(n)),
        head('سجل الورديات'),
        for (final s in shifts)
          row(
              '${s['worker']} - ${s['nozzle']}',
              '${day(s['created_at'])}\nمن ${fmt(s['prev'])} إلى ${fmt(s['curr'])}، آجل ${fmt(s['credit'])}',
              fmt(s['total'])),
      ];
    }
    if (tab == 2) {
      final invoices = await mine('invoices');
      final moves =
          await db.query('stock_moves', orderBy: 'id DESC', limit: 50);
      final all = await db.query('stock');
      return [
        Wrap(children: [
          button('فاتورة جديدة', addInvoice),
          for (final k in ['تحويل مخزني', 'توريد مخزني', 'تسوية', 'جرد'])
            button(k, () => stockAction(k)),
        ]),
        for (final loc in [station, 'main']) ...[
          head('مخزون ${place(loc)}'),
          for (final r in all.where((r) => r['station_id'] == loc))
            row('${r['fuel']}', 'لتر', fmt(r['qty'])),
        ],
        head('حركة المخازن'),
        for (final m in moves)
          row(
              '${m['type']} ${m['fuel']}',
              '${day(m['created_at'])}\n${place('${m['from_loc']}')} إلى ${place('${m['to_loc']}')} ${m['note'] ?? ''}',
              fmt(m['qty'])),
        head('الفواتير'),
        for (final i in invoices)
          row(
              '${i['type']} ${i['fuel']} - ${i['party']}',
              '${day(i['created_at'])}\n${fmt(i['qty'])} لتر، المدفوع ${fmt(i['paid'])}',
              fmt(i['total'])),
      ];
    }
    if (tab == 3) {
      final boxes = await db.query('cashboxes');
      final moves = await db.query('cash_movements',
          orderBy: 'id DESC', limit: 100);
      final names = {for (final b in boxes) b['id']: b['name']};
      return [
        Wrap(children: [
          button('إيداع وتحويل', () => cashAction('تحويل')),
          button('مصروف', () => cashAction('مصروف')),
          button('سند قبض أو صرف', () => cashAction('سند')),
          button('رأس مال', () => cashAction('رأس مال')),
          button('جرد الصندوق', () => cashAction('جرد الصندوق')),
          button('صندوق أو بنك جديد', addBox),
        ]),
        head('اضغط مطولاً على الصندوق لتعديل اسمه'),
        Wrap(children: [
          for (final b in boxes)
            tile('${b['name']}', b['balance'], Icons.account_balance_wallet,
                b['station_id'] == null ? const Color(0xFF4527A0) : brand,
                null, () => rename(b)),
        ]),
        head('حركة جميع الصناديق'),
        for (final m in moves)
          row(
              '${m['type']} ${m['note'] ?? ''}',
              '${day(m['created_at'])}\nمن ${names[m['from_cashbox_id']] ?? '-'} إلى ${names[m['to_cashbox_id']] ?? '-'}',
              fmt(m['amount'])),
      ];
    }
    Future<String> sum(String sql) async =>
        fmt((await db.rawQuery(sql, [station])).first['x']);
    final parties = await db.query('parties');
    final records = await db.query('records');
    return [
      head('ملخص المحطة (منذ البداية)'),
      row('مبيعات العدادات', '', await sum('SELECT SUM(total) x FROM shifts WHERE station_id = ?')),
      row('المشتريات', '', await sum("SELECT SUM(total) x FROM invoices WHERE type = 'شراء' AND station_id = ?")),
      row('المصروفات', '', await sum("SELECT SUM(amount) x FROM cash_movements WHERE type = 'مصروف' AND station_id = ?")),
      Wrap(children: [
        button('عميل أو مورد', addParty),
        button('موظف أو أصل', addRecord),
      ]),
      head('العملاء والموردون'),
      for (final r in parties)
        row('${r['name']}',
            r['kind'] == 'عميل' ? 'عميل، عليه' : 'مورد، له', fmt(r['balance'])),
      head('الموظفون والأصول'),
      for (final r in records)
        row('${r['name']}', '${r['kind']} ${r['note'] ?? ''}',
            fmt(r['amount'])),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('حسابات المحطات'),
          actions: [
            IconButton(
                onPressed: settings, icon: const Icon(Icons.settings)),
            DropdownButton<String>(
              value: station,
              dropdownColor: brand,
              style: const TextStyle(color: Colors.white, fontSize: 16),
              items: [
                for (var i = 1; i <= 4; i++)
                  DropdownMenuItem(value: 's$i', child: Text(place('s$i')))
              ],
              onChanged: (v) => setState(() => station = v!),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: FutureBuilder<List<Widget>>(
          key: ValueKey('$station-$tab'),
          future: content(),
          builder: (c, s) => s.hasError
              ? Center(child: Text('خطأ: ${s.error}'))
              : !s.hasData
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.all(8), children: s.data!),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.dashboard), label: 'الرئيسية'),
            NavigationDestination(
                icon: Icon(Icons.local_gas_station), label: 'الوردية'),
            NavigationDestination(
                icon: Icon(Icons.receipt_long), label: 'المخزون'),
            NavigationDestination(
                icon: Icon(Icons.account_balance_wallet), label: 'الصناديق'),
            NavigationDestination(icon: Icon(Icons.folder), label: 'السجلات'),
          ],
        ),
      );
}
