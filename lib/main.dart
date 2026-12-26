import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

late Database db;
const fuels = ['بنزين', 'ديزل', 'كيروسين'];
const invoiceTypes = ['شراء', 'بيع', 'مرتجع شراء', 'مرتجع بيع'];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  db = await openDatabase(p.join(await getDatabasesPath(), 'fuel_v2.db'),
      version: 1, onCreate: createDb);
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF0B5D4E)),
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
        f.key: f.options?.keys.first ?? f.initial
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
                  await save(values);
                  if (c.mounted) Navigator.pop(c);
                  if (mounted) setState(() {});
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
        await addStock(t, sid, v['fuel']!, stockSign * qty);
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
      Field('amount', 'المبلغ', numeric: true),
      Field('note', 'البيان'),
    ], (v) async {
      final amount = positive(v, 'amount');
      final box = v['box']!;
      final note = v['note'] ?? '';
      if (kind == 'تحويل' && box == v['to']) {
        throw StateError('لا يمكن التحويل إلى الصندوق نفسه');
      }
      await db.transaction((t) async {
        if (kind == 'تحويل') {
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

  void count(String fuel, Object? qty) => form('جرد $fuel', [
        Field('qty', 'الكمية الفعلية باللتر',
            numeric: true, initial: fmt(qty)),
      ], (v) async {
        await db.rawInsert('INSERT OR REPLACE INTO stock VALUES(?, ?, ?)',
            [station, fuel, number(need(v, 'qty'))]);
      });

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

    if (tab == 0) {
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
    if (tab == 1) {
      final invoices = await mine('invoices');
      final stock = await db
          .query('stock', where: 'station_id = ?', whereArgs: [station]);
      return [
        Wrap(children: [button('فاتورة جديدة', addInvoice)]),
        head('المخزون (اضغط للجرد)'),
        for (final f in fuels)
          () {
            final q = stock
                    .where((r) => r['fuel'] == f)
                    .map((r) => r['qty'])
                    .firstOrNull ??
                0;
            return row(f, 'لتر', fmt(q), () => count(f, q));
          }(),
        head('الفواتير'),
        for (final i in invoices)
          row(
              '${i['type']} ${i['fuel']} - ${i['party']}',
              '${day(i['created_at'])}\n${fmt(i['qty'])} لتر، المدفوع ${fmt(i['paid'])}',
              fmt(i['total'])),
      ];
    }
    if (tab == 2) {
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
          button('صندوق جديد', addBox),
        ]),
        for (final b in boxes) row('${b['name']}', 'الرصيد', fmt(b['balance'])),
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
            DropdownButton<String>(
              value: station,
              items: [
                for (var i = 1; i <= 4; i++)
                  DropdownMenuItem(value: 's$i', child: Text('محطة $i'))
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
                icon: Icon(Icons.local_gas_station), label: 'الوردية'),
            NavigationDestination(
                icon: Icon(Icons.receipt_long), label: 'الفواتير'),
            NavigationDestination(
                icon: Icon(Icons.account_balance_wallet), label: 'الصناديق'),
            NavigationDestination(icon: Icon(Icons.folder), label: 'السجلات'),
          ],
        ),
      );
}
