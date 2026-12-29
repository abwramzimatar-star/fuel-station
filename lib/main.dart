import 'dart:io';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:excel_plus/excel_plus.dart' as xl;
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

late Database db;
const fuels = ['بترول', 'ديزل', 'كيروسين', 'زيوت'];
const invoiceTypes = ['شراء', 'بيع', 'مرتجع شراء', 'مرتجع بيع'];
const brand = Color(0xFF0B5D4E);
Map<String, String> cfg = {};
String? warning;
String place(String id) =>
    cfg['name_$id'] ??
    (id == 'main' ? 'المخزن الرئيسي' : 'محطة ${id.substring(1)}');
Map<String, String> places() =>
    {for (final i in ['s1', 's2', 's3', 's4', 'main']) i: place(i)};

const baseAccounts = [
  'المبيعات',
  'المشتريات',
  'المصروفات',
  'الرواتب',
  'الإيجار',
  'مصاريف مستحقة',
  'رأس المال',
  'الأصول الثابتة',
  'فروقات الصندوق',
  'أرصدة افتتاحية',
  'مخزون أول المدة'
];

Future<void> accountTables(Database d) async {
  await d.execute(
      'CREATE TABLE journal(id INTEGER PRIMARY KEY AUTOINCREMENT, dr TEXT, cr TEXT, amount REAL, note TEXT, created_at TEXT)');
  await d.execute('CREATE TABLE accounts(name TEXT PRIMARY KEY)');
}

Future<void> side(Transaction t, String key, double value) async {
  final id = key.substring(key.indexOf(':') + 1);
  if (key.startsWith('box:')) {
    final n = await t.rawUpdate(
        'UPDATE cashboxes SET balance = balance + ? WHERE id = ? AND balance + ? >= -0.001',
        [value, id, value]);
    if (n == 0) throw StateError('رصيد الصندوق غير كافٍ');
  } else if (key.startsWith('party:')) {
    await t.rawUpdate(
        "UPDATE parties SET balance = balance + CASE kind WHEN 'عميل' THEN ? ELSE -? END WHERE id = ?",
        [value, value, id]);
  }
}

Future<void> upgrade4(Database d) async {
  for (final c in [
    'shifts ADD COLUMN nozzle_id INTEGER',
    'shifts ADD COLUMN actual REAL',
    'shifts ADD COLUMN debts TEXT',
    'shifts ADD COLUMN move_id INTEGER',
    'cash_movements ADD COLUMN party_id INTEGER',
    'journal ADD COLUMN grp INTEGER',
    'accounts ADD COLUMN kind TEXT'
  ]) {
    await d.execute('ALTER TABLE $c');
  }
  for (var i = 1; i <= 4; i++) {
    final has = await d.query('nozzles', where: 'station_id = ?', whereArgs: ['s$i']);
    if (has.isNotEmpty) continue;
    for (final n in ['بترول أ', 'بترول ب', 'ديزل أ', 'ديزل ب']) {
      await d.insert('nozzles', {
        'station_id': 's$i',
        'name': n,
        'fuel': n.startsWith('ديزل') ? 'ديزل' : 'بترول',
        'price': 0,
        'last_reading': 0
      });
    }
  }
}

Color fuelColor(Object? f) => f == 'ديزل'
    ? const Color(0xFFE65100)
    : f == 'بترول'
        ? const Color(0xFF2E7D32)
        : const Color(0xFF1565C0);

double val(String s) {
  try {
    return number(s);
  } catch (_) {
    return 0;
  }
}

class Line {
  String? acc;
  String text;
  bool dr;
  Line({this.dr = true, this.text = ''});
}

List<(String, double)> debtsOf(Object? s) => [
      for (final x in '${s ?? ''}'.split(';'))
        if (x.contains('=')) (x.split('=')[0], double.parse(x.split('=')[1]))
    ];

Future<void> postLines(List<(String, double)> lines, String note) async {
  await db.transaction((t) async {
    final grp = DateTime.now().microsecondsSinceEpoch;
    for (final (k, v) in [
      ...lines.where((e) => e.$2 > 0),
      ...lines.where((e) => e.$2 < 0)
    ]) {
      await side(t, k, v);
      await t.insert('journal', {
        'dr': v > 0 ? k : '',
        'cr': v < 0 ? k : '',
        'amount': v.abs(),
        'note': note,
        'created_at': now(),
        'grp': grp
      });
    }
  });
}

Future<void> post(String dr, String cr, double amount, String note) async {
  if (dr == cr) throw StateError('اختر حسابين مختلفين');
  await postLines([(dr, amount), (cr, -amount)], note);
}

// موجب = مدين، سالب = دائن
Future<Map<String, num>> trialBalance() async {
  final res = <String, num>{};
  void add(String k, num v) => res[k] = (res[k] ?? 0) + v;
  for (final b in await db.query('cashboxes')) {
    add('${b['name']}', b['balance'] as num);
  }
  for (final r in await db.query('parties')) {
    final c = r['kind'] == 'عميل';
    add('${r['kind']}: ${r['name']}', (r['balance'] as num) * (c ? 1 : -1));
  }
  for (final r in await db.query('invoices')) {
    final total = r['total'] as num;
    final type = '${r['type']}';
    add(type.endsWith('شراء') ? 'المشتريات' : 'المبيعات',
        type == 'شراء' || type == 'مرتجع بيع' ? total : -total);
  }
  for (final r in await db.query('shifts')) {
    add('المبيعات', -(r['total'] as num));
    for (final (k, v) in debtsOf(r['debts'])) {
      if (!k.startsWith('party:')) {
        add(k.startsWith('fx:') ? fxName(k.substring(3)) : k, v);
      }
    }
    if (r['actual'] != null) {
      add('فروقات الصندوق',
          (r['total'] as num) - (r['credit'] as num) - (r['actual'] as num));
    }
  }
  for (final r in await db.query('fx', where: 'shift_id IS NULL')) {
    add(fxName('${r['cur']}'), r['local'] as num);
  }
  for (final m in await db.query('cash_movements')) {
    final a = m['amount'] as num;
    if (m['type'] == 'مصروف') add('المصروفات', a);
    if (m['type'] == 'رأس مال') add('رأس المال', -a);
    if (m['type'] == 'تسوية جرد صندوق') {
      add('فروقات الصندوق', m['from_cashbox_id'] != null ? a : -a);
    }
  }
  for (final j in await db.query('journal')) {
    for (final e in {'dr': 1, 'cr': -1}.entries) {
      final k = '${j[e.key]}';
      if (k.isNotEmpty && !k.startsWith('box:') && !k.startsWith('party:')) {
        add(k, (j['amount'] as num) * e.value);
      }
    }
  }
  for (final o in await db.query('openings')) {
    final a = o['amount'] as num;
    if (o['kind'] == 'stock') add('مخزون أول المدة', a);
    add('أرصدة افتتاحية', -a);
  }
  res.removeWhere((k, v) => v.abs() < 0.005);
  return res;
}

Future<void> shareReport(String title, List<String> headers,
    List<List<String>> rows, String format) async {
  final date = now().substring(0, 10);
  late Uint8List bytes;
  final amountAt = headers.indexOf('المبلغ');
  if (amountAt >= 0) {
    final moveAt = headers.indexOf('الحركة');
    final sums = <String, double>{};
    for (final r in rows) {
      final k = moveAt < 0 ? '' : r[moveAt];
      sums[k] = (sums[k] ?? 0) +
          (double.tryParse(r[amountAt].replaceAll(',', '')) ?? 0);
    }
    rows = [
      ...rows,
      for (final e in sums.entries)
        List.generate(
            headers.length,
            (i) => i == amountAt
                ? fmt(e.value)
                : i == 0
                    ? 'الإجمالي ${e.key}'
                    : '')
    ];
  }
  if (format == 'pdf') {
    final font = pw.Font.ttf(await rootBundle.load('assets/font.ttf'));
    final doc = pw.Document();
    final page =
        headers.length > 4 ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
    const margin = 24.0;
    double flex(String h) =>
        const {
          'م': 0.6,
          'الحالة': 0.9,
          'العملة': 1.1,
          'الوحدة': 1.1,
          'البيان': 3.4,
          'الحساب': 2.4,
          'الاسم': 2.4,
          'اسم الحساب': 2.6
        }[h] ??
        1.7;
    final all = headers.fold(0.0, (a, h) => a + flex(h));
    final number = RegExp(r'^-?[\d,]+(\.\d+)?$|^\d{4}-\d{2}-\d{2}$');
    pw.Widget cell(String text, int col, {bool head = false}) {
      final plain = !head && number.hasMatch(text);
      final room = (page.width - margin * 2) * flex(headers[col]) / all - 8;
      final size = plain && text.length * 5.6 > room
          ? room / (text.length * .62)
          : 9.0;
      return pw.Padding(
          padding: const pw.EdgeInsets.all(4),
          child: pw.Text(text,
              softWrap: !plain,
              textAlign: pw.TextAlign.center,
              textDirection:
                  plain ? pw.TextDirection.ltr : pw.TextDirection.rtl,
              style: pw.TextStyle(fontSize: size)));
    }

    // الأعمدة تُرتَّب من اليمين إلى اليسار
    final order = [for (var i = headers.length - 1; i >= 0; i--) i];
    doc.addPage(pw.MultiPage(
      maxPages: 500,
      pageFormat: page,
      margin: const pw.EdgeInsets.all(margin),
      theme: pw.ThemeData.withFont(base: font, bold: font),
      textDirection: pw.TextDirection.rtl,
      build: (c) => [
        pw.Text(title, style: const pw.TextStyle(fontSize: 18)),
        pw.Text('تاريخ الإصدار $date'),
        pw.SizedBox(height: 10),
        pw.Table(
          border: pw.TableBorder.all(width: .5, color: PdfColors.grey600),
          columnWidths: {
            for (var i = 0; i < order.length; i++)
              i: pw.FlexColumnWidth(flex(headers[order[i]]))
          },
          children: [
            pw.TableRow(
                repeat: true,
                decoration: const pw.BoxDecoration(color: PdfColors.teal100),
                children: [
                  for (final i in order) cell(headers[i], i, head: true)
                ]),
            for (final r in rows)
              pw.TableRow(
                  decoration: r.any((x) => x.startsWith('الإجمالي'))
                      ? const pw.BoxDecoration(color: PdfColors.grey300)
                      : null,
                  children: [for (final i in order) cell(r[i], i)]),
          ],
        ),
      ],
    ));
    bytes = await doc.save();
  } else {
    final book = xl.Excel.createExcel();
    final sheet = book['Sheet1'];
    sheet.isRTL = true;
    sheet.appendRow([xl.TextCellValue('$title - $date')]);
    for (final r in [headers, ...rows]) {
      sheet.appendRow([
        for (final x in r)
          double.tryParse(x.replaceAll(',', '')) == null
              ? xl.TextCellValue(x)
              : xl.DoubleCellValue(double.parse(x.replaceAll(',', '')))
      ]);
    }
    bytes = Uint8List.fromList(book.encode()!);
  }
  await SharePlus.instance.share(ShareParams(
    files: [
      XFile.fromData(bytes,
          mimeType: format == 'pdf'
              ? 'application/pdf'
              : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
    ],
    fileNameOverrides: ['report_$date.$format'],
  ));
}

// دليل الحسابات: [الرمز، المجموعة، الحساب]
Future<List<List<String>>> chart() async {
  final boxes = await db.query('cashboxes');
  final parties = await db.query('parties');
  final custom = await db.query('accounts');
  List<String> of(String kind) => [
        for (final r in parties.where((r) => r['kind'] == kind))
          '$kind: ${r['name']}'
      ];
  final groups = {
    'الأصول': [
      for (final b in boxes) '${b['name']}',
      ...of('عميل'),
      'الأصول الثابتة',
      'مخزون أول المدة',
      for (final c in currencies.keys) fxName(c)
    ],
    'الخصوم': [...of('مورد'), 'مصاريف مستحقة'],
    'حقوق الملكية': ['رأس المال', 'أرصدة افتتاحية'],
    'الإيرادات': ['المبيعات'],
    'المصروفات': [
      'المشتريات',
      'المصروفات',
      'الرواتب',
      'الإيجار',
      'فروقات الصندوق'
    ],
    'أخرى': [for (final a in custom) '${a['name']}'],
  };
  var g = 0;
  return [
    for (final e in groups.entries)
      ...() {
        g++;
        return [
          for (var i = 0; i < e.value.length; i++)
            ['$g${'${i + 1}'.padLeft(3, '0')}', e.key, e.value[i]]
        ];
      }()
  ];
}

const reports = [
  'ميزان المراجعة',
  'قائمة الدخل',
  'دليل الحسابات',
  'الورديات',
  'الفواتير',
  'المخزون',
  'حركة الصناديق',
  'العملاء والموردون',
  'العملاء',
  'الموردون',
  'مجموعات الحسابات',
  'حركة المخزون'
];

Future<void> upgrade(Database d, int from, int to) async {
  if (from < 3 && to >= 3) await accountTables(d);
  if (from >= 2) return;
  await d.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)');
  await d.execute(
      'CREATE TABLE stock_moves(id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT, from_loc TEXT, to_loc TEXT, fuel TEXT, qty REAL, note TEXT, created_at TEXT)');
  await d.execute('ALTER TABLE invoices ADD COLUMN loc TEXT');
  await d.execute('ALTER TABLE shifts ADD COLUMN fuel TEXT');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await openDb();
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

Future<void> openDb() async {
  db = await openDatabase(p.join(await getDatabasesPath(), 'fuel_v2.db'),
      version: 10, onUpgrade: (d, f, t) async {
    await upgrade(d, f, t);
    if (f < 4) await upgrade4(d);
    if (f < 5) await upgrade5(d);
    if (f < 6) await upgrade6(d);
    if (f < 7) await upgrade7(d);
    await upgrade8(d);
    await upgrade9(d);
    await upgrade10(d);
  }, onCreate: (d, v) async {
    await createDb(d, v);
    await upgrade(d, 1, v);
    await upgrade4(d);
    await upgrade5(d);
    await upgrade6(d);
    await upgrade7(d);
    await upgrade8(d);
    await upgrade9(d);
    await upgrade10(d);
  });
  for (final r in await db.query('settings')) {
    cfg['${r['k']}'] = '${r['v']}';
  }
  await loadSession();
}

Future<void> upgrade6(Database d) async {
  await d.execute('ALTER TABLE parties ADD COLUMN grp TEXT');
}

String groupName(Object? g) {
  final k = '${g ?? ''}';
  if (k.isEmpty) return 'بدون مجموعة';
  return places().containsKey(k) ? place(k) : k;
}

Future<void> upgrade5(Database d) async {
  await d.execute('ALTER TABLE invoices ADD COLUMN box TEXT');
  await d.execute('ALTER TABLE invoices ADD COLUMN party_id TEXT');
  await d.execute('ALTER TABLE invoices ADD COLUMN move_id INTEGER');
  for (final t in ['nozzles', 'stock', 'invoices', 'shifts', 'stock_moves']) {
    await d.execute("UPDATE $t SET fuel = 'بترول' WHERE fuel = 'بن' || 'زين'");
  }
}

const looks = [
  ('فاتورة', Icons.receipt_long, Color(0xFF1565C0)),
  ('تحويل', Icons.swap_horiz, Color(0xFF00897B)),
  ('توريد', Icons.download, Color(0xFF2E7D32)),
  ('تسوية', Icons.tune, Color(0xFFEF6C00)),
  ('جرد', Icons.fact_check, Color(0xFF6A1B9A)),
  ('قيد', Icons.balance, Color(0xFF4527A0)),
  ('كشف', Icons.description, Color(0xFF00838F)),
  ('مستحق', Icons.schedule, Color(0xFFAD1457)),
  ('مصروف', Icons.money_off, Color(0xFFC62828)),
  ('سند', Icons.payments, Color(0xFF5D4037)),
  ('رأس', Icons.savings, Color(0xFF283593)),
  ('صندوق', Icons.account_balance, brand),
  ('حساب', Icons.add_card, Color(0xFF37474F)),
  ('Excel', Icons.table_view, Color(0xFF1B5E20)),
  ('عميل', Icons.person_add, Color(0xFF1565C0)),
  ('موظف', Icons.badge, Color(0xFF6D4C41)),
  ('مسدس', Icons.local_gas_station, Color(0xFFE65100)),
  ('احتياطية', Icons.backup, Color(0xFF00695C)),
  ('استعادة', Icons.restore, Color(0xFFB71C1C)),
];

(IconData, Color) look(String s) {
  for (final (key, icon, color) in looks) {
    if (s.contains(key)) return (icon, color);
  }
  return (Icons.article, brand);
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

String? txDate;
String txDoc = '';
String now() {
  final n = DateTime.now().toIso8601String();
  return txDate == null ? n : '$txDate${n.substring(10)}';
}

const currencies = {
  'SAR': 'ريال سعودي',
  'USD': 'دولار أمريكي',
  'OMR': 'ريال عماني'
};
String fxName(String c) => 'عملة ${currencies[c]}';

const screens = {
  'home': 'ملخص المحطة',
  'shift': 'إغلاق وردية المسدسات',
  'daily': 'الوردية اليومية',
  'edit': 'تعديل وإلغاء الوردية',
  'jard': 'جرد الوردية',
  'buyfx': 'شراء العملات',
  'stock': 'مخزون المحطة',
  'invoice': 'فاتورة جديدة',
  'cash': 'صندوق المحطة',
  'receipt': 'سند قبض',
  'payment': 'سند صرف',
  'expense': 'مصروف',
  'statement': 'كشف عملاء المحطة',
};
const defaultRules =
    'لا تشارك رابط التطبيق مع أحد.\nالتثبيت: افتح ملف APK ووافق على التثبيت.\nلا تحذف التطبيق، وسلّم النسخة الاحتياطية للمدير يومياً.';
Map<String, Object?>? user; // null = المدير

bool can(String key) =>
    user == null || '${user!['perms']}'.split(',').contains(key);

Future<void> loadSession() async {
  user = null;
  final id = cfg['session'] ?? '';
  if (id.isEmpty) return;
  final r = await db
      .query('users', where: 'id = ? AND active = 1', whereArgs: [id]);
  user = r.isEmpty
      ? {'name': 'موقوف', 'station_id': 's1', 'perms': ''}
      : r.first;
}

// العامل لا يرى إلا عملاء ومورّدي محطته
Future<List<Map<String, Object?>>> people([String? kind]) {
  final where = [
    if (kind != null) "kind = '$kind'",
    if (user != null) "grp = '${user!['station_id']}'"
  ];
  return db.query('parties',
      where: where.isEmpty ? null : where.join(' AND '), orderBy: 'name');
}

Future<void> upgrade10(Database d) async {
  await d.execute(
      'CREATE TABLE IF NOT EXISTS openings(id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT, ref TEXT, item TEXT, qty REAL, cost REAL, amount REAL, cur TEXT, rate REAL, original REAL, doc TEXT, date TEXT, opening_posted INTEGER)');
  await d.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS openings_key ON openings(kind, ref, item)');
}

String openingText(Map<String, Object?> o) {
  final cur = '${o['cur']}';
  final doc = '${o['doc'] ?? ''}';
  return 'رصيد افتتاحي${doc.isEmpty ? '' : ' - مستند $doc'}${cur == 'YER' ? '' : ' (${fmt(o['original'])} ${currencies[cur]} بصرف ${fmt(o['rate'])})'}';
}

Future<void> upgrade9(Database d) async {
  await d.execute(
      'CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, station_id TEXT, pin TEXT, active INTEGER, perms TEXT)');
}

Future<void> upgrade8(Database d) async {
  await d.execute(
      'CREATE TABLE IF NOT EXISTS fx(id INTEGER PRIMARY KEY AUTOINCREMENT, box TEXT, cur TEXT, qty REAL, rate REAL, local REAL, shift_id INTEGER, created_at TEXT)');
}

Future<void> upgrade7(Database d) async {
  for (final c in [
    'invoices ADD COLUMN doc TEXT',
    'shifts ADD COLUMN doc TEXT',
    'shifts ADD COLUMN log TEXT',
    'parties ADD COLUMN note TEXT'
  ]) {
    await d.execute('ALTER TABLE $c');
  }
}

// يطبّق التاريخ ورقم المستند على كل ما تنشئه العملية
Future<void> stamped(
    Map<String, String> meta, Future<void> Function() save) async {
  const tables = {
    'cash_movements': 'note',
    'journal': 'note',
    'stock_moves': 'note',
    'invoices': 'doc',
    'shifts': 'doc'
  };
  final last = <String, Object?>{};
  for (final t in tables.keys) {
    last[t] =
        (await db.rawQuery('SELECT IFNULL(MAX(id), 0) x FROM $t')).first['x'];
  }
  txDate = meta['date'];
  txDoc = (meta['doc'] ?? '').trim();
  try {
    await save();
  } finally {
    txDate = null;
  }
  final doc = (meta['doc'] ?? '').trim();
  if (doc.isEmpty) return;
  for (final e in tables.entries) {
    final value =
        e.value == 'note' ? "IFNULL(note, '') || ' - مستند ' || ?" : '?';
    await db.rawUpdate('UPDATE ${e.key} SET ${e.value} = $value WHERE id > ?',
        [doc, last[e.key]]);
  }
}
String fmt(Object? v) {
  final p = ((v ?? 0) as num).toStringAsFixed(2).split('.');
  final whole =
      p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return '$whole.${p[1]}';
}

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
  String station = '${user?['station_id'] ?? 's1'}';
  int tab = user == null ? 0 : 1;

  void message(Object e) {
    showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
              icon: const Icon(Icons.warning_amber,
                  size: 40, color: Colors.orange),
              content: Text(e is StateError ? e.message : 'تعذر الحفظ: $e',
                  textAlign: TextAlign.center),
              actions: [
                FilledButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('حسناً'))
              ],
            ));
  }

  Future<bool> confirm(String question) async =>
      await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(content: Text(question), actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('لا')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('موافق'))
              ])) ??
      false;

  Map<String, String> newMeta() =>
      {'date': DateTime.now().toIso8601String().substring(0, 10), 'doc': ''};

  Widget docFields(Map<String, String> meta) => StatefulBuilder(
      key: const ValueKey('meta'),
      builder: (c, redraw) => Column(children: [
            ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_month),
                title: Text('التاريخ ${meta['date']}'),
                onTap: () async {
                  final d = await showDatePicker(
                      context: c,
                      initialDate: DateTime.parse(meta['date']!),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100));
                  if (d != null) {
                    redraw(() =>
                        meta['date'] = d.toIso8601String().substring(0, 10));
                  }
                }),
            TextFormField(
                initialValue: meta['doc'],
                decoration: const InputDecoration(labelText: 'رقم المستند'),
                onChanged: (v) => meta['doc'] = v),
          ]));

  Future<void> form(String title, List<Field> fields,
      Future<void> Function(Map<String, String>) save,
      [Map<String, String>? start]) async {
    final values = {
      for (final f in fields)
        f.key: f.options == null || f.options!.containsKey(f.initial)
            ? f.initial
            : f.options!.keys.first
    };
    var busy = false;
    final meta = start ?? newMeta();
    final dated = fields.any((f) => f.key == 'amount' || f.key == 'qty');
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (dated) docFields(meta),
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
                  dated
                      ? await stamped(meta, () => save(values))
                      : await save(values);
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
    if (user != null && table == 'cashboxes') {
      where = "id = '${user!['station_id']}'";
    }
    final rows = await db.query(table, where: where);
    return {
      if (none) '': 'بدون',
      for (final r in rows) '${r['id']}': '${r['name']}'
    };
  }

  // الوردية والعدادات
  void addNozzle() => form('مسدس جديد', [
        Field('name', 'اسم المسدس'),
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

  Future<void> sheet(String title, List<Widget> Function(StateSetter) body,
      Future<void> Function() save) async {
    var busy = false;
    final meta = newMeta();
    await showDialog(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, redraw) => AlertDialog(
                  title: Text(title),
                  content: SizedBox(
                      width: double.maxFinite,
                      child: SingleChildScrollView(
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [docFields(meta), ...body(redraw)]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('إلغاء')),
                    FilledButton(
                        onPressed: () async {
                          if (busy) return;
                          busy = true;
                          warning = null;
                          try {
                            await stamped(meta, save);
                            if (c.mounted) Navigator.pop(c);
                            if (mounted) {
                              setState(() {});
                              if (warning != null) {
                                message(StateError(warning!));
                              }
                            }
                          } catch (e) {
                            busy = false;
                            if (mounted) message(e);
                          }
                        },
                        child: const Text('حفظ')),
                  ],
                )));
  }

  Widget input(String label, void Function(String) changed,
          {bool digits = true}) =>
      TextFormField(
          key: ValueKey(label),
          keyboardType: digits
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: InputDecoration(labelText: label),
          onChanged: changed);

  List<Widget> lineRows(List<Line> lines, Map<String, String> acc,
          StateSetter redraw, bool sides) =>
      [
        for (final l in lines)
          Column(key: ObjectKey(l), children: [
            DropdownButtonFormField<String>(
                initialValue: l.acc,
                isExpanded: true,
                decoration: InputDecoration(
                    labelText: 'الحساب'),
                items: [
                  for (final a in acc.entries)
                    DropdownMenuItem(value: a.key, child: Text(a.value))
                ],
                onChanged: (v) => l.acc = v),
            Row(children: [
              if (sides)
                ActionChip(
                    label: Text(l.dr ? 'مدين' : 'دائن'),
                    onPressed: () => redraw(() => l.dr = !l.dr)),
              const SizedBox(width: 8),
              Expanded(
                  child: TextFormField(
                      initialValue: l.text,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: const InputDecoration(labelText: 'المبلغ'),
                      onChanged: (v) => redraw(() => l.text = v))),
              IconButton(
                  onPressed: () => redraw(() => lines.remove(l)),
                  icon: const Icon(Icons.close)),
            ]),
          ])
      ];

  Future<void> closeShift(Map<String, Object?> n) async {
    if (deny('shift')) return;
    final prev = (n['last_reading'] as num).toDouble();
    final price = (n['price'] as num).toDouble();
    if (price <= 0) {
      message(StateError('حدد سعر اللتر أولاً بالضغط المطول على المسدس'));
      return;
    }
    final customers = {
      for (final r in await people('عميل'))
        'party:${r['id']}': '${r['name']}'
    };
    final sid = station;
    final workers = [
      for (final r in await db.rawQuery(
          'SELECT DISTINCT worker FROM shifts WHERE station_id = ?', [station]))
        '${r['worker']}'
    ];
    final stock = await db.query('stock',
        where: 'station_id = ? AND fuel = ?', whereArgs: [sid, n['fuel']]);
    final have = stock.isEmpty ? 0 : stock.first['qty'] as num;
    var rate = '$price';
    var curr = '', worker = '', cash = '';
    final debts = <Line>[];
    double total() => val(curr) > prev ? (val(curr) - prev) * val(rate) : 0;
    double credit() => debts.fold(0.0, (a, l) => a + val(l.text));
    await sheet('${n['name']} - السابقة ${fmt(prev)}', (redraw) {
      final due = total() - credit();
      final diff = val(cash) - due;
      return [
        Container(
            key: const ValueKey('stock'),
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            color: (val(curr) - prev > have ? Colors.red : Colors.green)
                .withAlpha(40),
            child: Text(val(curr) - prev > have
                ? 'المخزون لا يكفي، المتوفر ${fmt(have)} لتر'
                : 'المتوفر في الخزان ${fmt(have)} لتر')),
        Autocomplete<String>(
            key: const ValueKey('worker'),
            optionsBuilder: (e) => e.text.isEmpty
                ? const <String>[]
                : workers.where((w) => w.startsWith(e.text.trim())),
            onSelected: (w) => worker = w,
            fieldViewBuilder: (c, text, focus, submit) => TextField(
                controller: text,
                focusNode: focus,
                decoration: const InputDecoration(labelText: 'اسم العامل'),
                onChanged: (v) => worker = v)),
        input('القراءة الحالية', (v) => redraw(() => curr = v)),
        Padding(
            key: const ValueKey('liters'),
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(
                  child: InputDecorator(
                      decoration: const InputDecoration(
                          labelText: 'عدد اللترات',
                          border: OutlineInputBorder()),
                      child: Text(
                          fmt(val(curr) > prev ? val(curr) - prev : 0)))),
              const SizedBox(width: 8),
              SizedBox(
                  width: 100,
                  child: TextFormField(
                      initialValue: rate,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'سعر الوردية',
                          border: OutlineInputBorder()),
                      onChanged: (v) => redraw(() => rate = v))),
            ])),
        const SizedBox(height: 12),
        const Text('البيع الآجل (ديون العملاء)'),
        ...lineRows(debts, customers, redraw, false),
        TextButton.icon(
            onPressed: () => redraw(() => debts.add(Line())),
            icon: const Icon(Icons.person_add),
            label: const Text('إضافة دين')),
        input('النقد المسلَّم للصندوق', (v) => redraw(() => cash = v)),
        const SizedBox(height: 12),
        Text('المبيعات ${fmt(total())}  |  الآجل ${fmt(credit())}'),
        Text('النقد المطلوب ${fmt(due)}'),
        if (cash.isNotEmpty)
          Text(
              diff.abs() < 0.01
                  ? 'الصندوق مطابق'
                  : diff < 0
                      ? 'عجز ${fmt(-diff)}'
                      : 'فائض ${fmt(diff)}',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: diff < -0.01 ? Colors.red : Colors.green)),
      ];
    }, () async {
      if (worker.trim().isEmpty || cash.trim().isEmpty) {
        throw StateError('أدخل اسم العامل والنقد المسلَّم');
      }
      final reading = number(curr);
      if (reading <= prev) throw StateError('القراءة يجب أن تتجاوز السابقة');
      final actual = number(cash);
      if (val(rate) <= 0) throw StateError('أدخل سعر اللتر');
      if (debts.any((l) => l.acc == null || val(l.text) <= 0)) {
        throw StateError('أكمل اسم العميل ومبلغ كل دين');
      }
      if (credit() > total() + 0.001) {
        throw StateError('الآجل أكبر من قيمة المبيعات');
      }
      final diff = actual - (total() - credit());
      await db.transaction((t) async {
        final changed = await t.update('nozzles', {'last_reading': reading},
            where: 'id = ? AND last_reading = ?', whereArgs: [n['id'], prev]);
        if (changed == 0) throw StateError('تغيرت القراءة، أعد فتح المسدس');
        for (final l in debts) {
          await side(t, l.acc!, val(l.text));
        }
        await addStock(t, sid, '${n['fuel']}', prev - reading);
        await moveCash(
            t, null, sid, actual, 'مبيعات وردية', worker.trim(), sid);
        final move = actual > 0
            ? (await t.rawQuery('SELECT MAX(id) x FROM cash_movements'))
                .first['x']
            : null;
        await t.insert('shifts', {
          'station_id': sid,
          'nozzle': n['name'],
          'nozzle_id': n['id'],
          'fuel': n['fuel'],
          'worker': worker.trim(),
          'prev': prev,
          'curr': reading,
          'price': val(rate),
          'total': total(),
          'credit': credit(),
          'actual': actual,
          'debts': debts.map((l) => '${l.acc}=${val(l.text)}').join(';'),
          'move_id': move,
          'created_at': now(),
        });
      });
      if (diff.abs() >= 0.01) {
        warning = diff < 0
            ? 'يوجد عجز في الصندوق ${fmt(-diff)}'
            : 'يوجد فائض في الصندوق ${fmt(diff)}';
      }
    });
  }

  Future<String?> ask(String title, String initial) {
    var value = initial;
    return showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text(title),
              content: TextFormField(
                  initialValue: initial,
                  autofocus: true,
                  onChanged: (v) => value = v),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, value),
                    child: const Text('موافق')),
              ],
            ));
  }

  Future<void> buyCurrency() async {
    if (deny('buyfx')) return;
    final boxes = await options('cashboxes');
    final sid = station;
    await form('شراء عملة', [
      Field('cur', 'العملة', options: currencies),
      Field('amount', 'الكمية', numeric: true),
      Field('rate', 'سعر الصرف', numeric: true),
      Field('box', 'من صندوق', options: {sid: boxes[sid]!, ...boxes}),
      Field('note', 'البيان'),
    ], (v) async {
      final qty = positive(v, 'amount'), rate = positive(v, 'rate');
      await db.transaction((t) async {
        await moveCash(
            t,
            v['box'],
            null,
            qty * rate,
            'شراء عملة',
            '${currencies[v['cur']]} ${fmt(qty)} بسعر ${fmt(rate)} ${v['note']}',
            sid);
        await t.insert('fx', {
          'box': v['box'],
          'cur': v['cur'],
          'qty': qty,
          'rate': rate,
          'local': qty * rate,
          'created_at': now()
        });
      });
    });
  }

  Widget box(String label, String value, [Color color = brand]) => Container(
      margin: const EdgeInsets.all(3),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
          color: color.withAlpha(30), borderRadius: BorderRadius.circular(10)),
      child: Column(children: [
        Text(label, style: const TextStyle(fontSize: 11)),
        FittedBox(
            child: Text(value,
                style: TextStyle(color: color, fontWeight: FontWeight.bold))),
      ]));

  Future<void> dailyShift() async {
    if (deny('daily')) return;
    final sid = station;
    final nozzles = await db.query('nozzles',
        where: 'station_id = ?', whereArgs: [sid], orderBy: 'id');
    final workers = [
      for (final r in await db.rawQuery(
          'SELECT DISTINCT worker FROM shifts WHERE station_id = ?', [station]))
        '${r['worker']}'
    ];
    final stock = {
      for (final r in await db
          .query('stock', where: 'station_id = ?', whereArgs: [sid]))
        r['fuel']: r['qty'] as num
    };
    final customers = {
      for (final r in await people('عميل'))
        'party:${r['id']}': '${r['name']}'
    };
    final meta = newMeta();
    final curr = <Object?, String>{};
    final rates = <Object?, String>{
      for (final n in nozzles) n['id']: '${n['price']}'
    };
    final fxQty = <String, String>{};
    final fxRate = {for (final c in currencies.keys) c: cfg['rate_$c'] ?? ''};
    final debts = <Line>[];
    var worker = '', cash = '', busy = false;

    double prev(Map<String, Object?> n) =>
        (n['last_reading'] as num).toDouble();
    double liters(Map<String, Object?> n) {
      final c = val(curr[n['id']] ?? '');
      return c > prev(n) ? c - prev(n) : 0;
    }

    double total(Map<String, Object?> n) => liters(n) * val(rates[n['id']]!);
    double sales() => nozzles.fold(0.0, (a, n) => a + total(n));
    double credit() => debts.fold(0.0, (a, l) => a + val(l.text));
    double fx(String c) => val(fxQty[c] ?? '') * val(fxRate[c] ?? '');
    double foreign() => currencies.keys.fold(0.0, (a, c) => a + fx(c));
    double due() => sales() - credit() - foreign();

    Future<void> creditLines() => showDialog<void>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, draw) => AlertDialog(
                  title: const Text('المبيعات الآجل'),
                  content: SizedBox(
                      width: double.maxFinite,
                      child: SingleChildScrollView(
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                            ...lineRows(debts, customers, draw, false),
                            Wrap(children: [
                              TextButton(
                                  onPressed: () =>
                                      draw(() => debts.add(Line())),
                                  child: const Text('سطر جديد')),
                              TextButton(
                                  onPressed: () async {
                                    final name = (await ask(
                                                'اسم العميل الجديد', ''))
                                            ?.trim() ??
                                        '';
                                    if (name.isEmpty) return;
                                    final same = await db.query('parties',
                                        where: 'name = ?', whereArgs: [name]);
                                    if (same.isNotEmpty) {
                                      message(StateError('الاسم مسجل من قبل'));
                                      return;
                                    }
                                    if (!await confirm(
                                        'عميل جديد: $name\nهل توافق على إضافته؟')) {
                                      return;
                                    }
                                    final id = await db.insert('parties', {
                                      'name': name,
                                      'kind': 'عميل',
                                      'grp': sid
                                    });
                                    customers['party:$id'] = name;
                                    draw(() => debts
                                        .add(Line()..acc = 'party:$id'));
                                  },
                                  child: const Text('عميل جديد')),
                            ]),
                            Text('إجمالي المبلغ ${fmt(credit())}'),
                          ]))),
                  actions: [
                    FilledButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('تم'))
                  ],
                )));

    Future<void> save() async {
      final used = nozzles
          .where((n) => (curr[n['id']] ?? '').trim().isNotEmpty)
          .toList();
      if (worker.trim().isEmpty || cash.trim().isEmpty || used.isEmpty) {
        throw StateError('أدخل العامل والنقد وقراءة مسدس واحد على الأقل');
      }
      for (final n in used) {
        if (number(curr[n['id']]) <= prev(n) || val(rates[n['id']]!) <= 0) {
          throw StateError('راجع القراءة والسعر في ${n['name']}');
        }
      }
      if (debts.any((l) => l.acc == null || val(l.text) <= 0)) {
        throw StateError('أكمل العميل والمبلغ في كل سطر آجل');
      }
      for (final c in currencies.keys) {
        if (number(fxQty[c]) > 0 && number(fxRate[c]) <= 0) {
          throw StateError('أدخل سعر صرف ${currencies[c]}');
        }
      }
      if (credit() + foreign() > sales() + 0.001) {
        throw StateError('الآجل والعملات أكبر من قيمة المبيعات');
      }
      final actual = number(cash);
      final diff = actual - due();
      await stamped(
          meta,
          () => db.transaction((t) async {
                final pool = <(String, double)>[
                  for (final l in debts) (l.acc!, val(l.text)),
                  for (final c in currencies.keys)
                    if (fx(c) > 0) ('fx:$c', fx(c))
                ];
                var cashLeft = actual;
                for (var i = 0; i < used.length; i++) {
                  final n = used[i];
                  final value = total(n);
                  var room = value;
                  final parts = <(String, double)>[];
                  while (pool.isNotEmpty && room > 0.001) {
                    final (k, v) = pool.first;
                    final take = v < room ? v : room;
                    parts.add((k, take));
                    room -= take;
                    if (v - take > 0.001) {
                      pool[0] = (k, v - take);
                    } else {
                      pool.removeAt(0);
                    }
                  }
                  final got = i == used.length - 1 || cashLeft < room
                      ? cashLeft
                      : room;
                  cashLeft -= got;
                  final reading = number(curr[n['id']]);
                  final changed = await t.update(
                      'nozzles', {'last_reading': reading},
                      where: 'id = ? AND last_reading = ?',
                      whereArgs: [n['id'], prev(n)]);
                  if (changed == 0) throw StateError('تغيرت قراءة ${n['name']}');
                  await addStock(t, sid, '${n['fuel']}', -liters(n));
                  for (final (k, v) in parts) {
                    await side(t, k, v);
                  }
                  await moveCash(t, null, sid, got, 'مبيعات وردية',
                      worker.trim(), sid);
                  final move = got > 0
                      ? (await t.rawQuery(
                              'SELECT MAX(id) x FROM cash_movements'))
                          .first['x']
                      : null;
                  final shift = await t.insert('shifts', {
                    'station_id': sid,
                    'nozzle': n['name'],
                    'nozzle_id': n['id'],
                    'fuel': n['fuel'],
                    'worker': worker.trim(),
                    'prev': prev(n),
                    'curr': reading,
                    'price': val(rates[n['id']]!),
                    'total': value,
                    'credit': value - room,
                    'actual': got,
                    'debts': parts.map((e) => '${e.$1}=${e.$2}').join(';'),
                    'move_id': move,
                    'created_at': now(),
                  });
                  for (final (k, v) in parts) {
                    if (!k.startsWith('fx:')) continue;
                    final c = k.substring(3);
                    await t.insert('fx', {
                      'box': sid,
                      'cur': c,
                      'qty': v / number(fxRate[c]),
                      'rate': number(fxRate[c]),
                      'local': v,
                      'shift_id': shift,
                      'created_at': now()
                    });
                  }
                }
              }));
      for (final c in currencies.keys) {
        if (val(fxRate[c]!) <= 0) continue;
        await db.rawInsert('INSERT OR REPLACE INTO settings VALUES(?, ?)',
            ['rate_$c', fxRate[c]]);
        cfg['rate_$c'] = fxRate[c]!;
      }
      if (diff.abs() >= 0.01) {
        warning = '${warning ?? ''}\n${diff < 0 ? 'عجز' : 'فائض'} ${fmt(diff.abs())}';
      }
    }

    InputDecoration deco(String label) => InputDecoration(
        labelText: label, isDense: true, border: const OutlineInputBorder());
    const digits = TextInputType.numberWithOptions(decimal: true);

    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (page) => StatefulBuilder(
                builder: (page, redraw) => Scaffold(
                      appBar: AppBar(
                          title: Text('الوردية اليومية - ${place(sid)}')),
                      body: SingleChildScrollView(
                          padding: const EdgeInsets.all(10),
                          child: Column(children: [
                            Autocomplete<String>(
                                optionsBuilder: (e) => e.text.isEmpty
                                    ? const <String>[]
                                    : workers.where(
                                        (w) => w.startsWith(e.text.trim())),
                                onSelected: (w) => worker = w,
                                fieldViewBuilder: (c, text, focus, submit) =>
                                    TextField(
                                        controller: text,
                                        focusNode: focus,
                                        decoration: deco('اسم عامل الوردية'),
                                        onChanged: (v) => worker = v)),
                            docFields(meta),
                            for (final n in nozzles)
                              Card(
                                  key: ValueKey('n${n['id']}'),
                                  child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Column(children: [
                                        Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(6),
                                            color: fuelColor(n['fuel']),
                                            child: Text(
                                                '${n['name']} - ${n['fuel']}',
                                                style: const TextStyle(
                                                    color: Colors.white))),
                                        const SizedBox(height: 6),
                                        Row(children: [
                                          Expanded(
                                              child: box('القراءة السابقة',
                                                  fmt(prev(n)))),
                                          Expanded(
                                              child: TextFormField(
                                                  keyboardType: digits,
                                                  decoration:
                                                      deco('القراءة الحالية'),
                                                  onChanged: (v) => redraw(() =>
                                                      curr[n['id']] = v))),
                                        ]),
                                        Row(children: [
                                          Expanded(
                                              child: box(
                                                  'اللترات', fmt(liters(n)))),
                                          Expanded(
                                              child: GestureDetector(
                                                  onLongPress: () async {
                                                    final v = await ask(
                                                        'سعر هذه الوردية فقط',
                                                        rates[n['id']]!);
                                                    if (v != null &&
                                                        val(v) > 0) {
                                                      redraw(() =>
                                                          rates[n['id']] = v);
                                                    }
                                                  },
                                                  child: box(
                                                      'السعر (ضغط مطول)',
                                                      fmt(val(rates[n['id']]!)),
                                                      val(rates[n['id']]!) !=
                                                              n['price']
                                                          ? Colors.deepOrange
                                                          : brand))),
                                          Expanded(
                                              child: box(
                                                  'الإجمالي', fmt(total(n)))),
                                        ]),
                                        if ((curr[n['id']] ?? '').isNotEmpty &&
                                            val(curr[n['id']]!) <= prev(n))
                                          const Text(
                                              'القراءة أقل من السابقة أو تساويها',
                                              style:
                                                  TextStyle(color: Colors.red)),
                                        if (nozzles
                                                .where((m) =>
                                                    m['fuel'] == n['fuel'])
                                                .fold(0.0,
                                                    (a, m) => a + liters(m)) >
                                            (stock[n['fuel']] ?? 0))
                                          Text(
                                              'الخزان لا يكفي، المتوفر ${fmt(stock[n['fuel']])}',
                                              style: const TextStyle(
                                                  color: Colors.red)),
                                      ]))),
                            box('إجمالي مبيعات الوردية', fmt(sales())),
                            for (final c in currencies.entries)
                              Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Row(children: [
                                    Expanded(
                                        child: TextFormField(
                                            keyboardType: digits,
                                            decoration: deco(c.value),
                                            onChanged: (v) => redraw(
                                                () => fxQty[c.key] = v))),
                                    const SizedBox(width: 6),
                                    SizedBox(
                                        width: 80,
                                        child: TextFormField(
                                            initialValue: fxRate[c.key],
                                            keyboardType: digits,
                                            decoration: deco('الصرف'),
                                            onChanged: (v) => redraw(
                                                () => fxRate[c.key] = v))),
                                    SizedBox(
                                        width: 110,
                                        child:
                                            box('بالمحلي', fmt(fx(c.key)))),
                                  ])),
                            Row(children: [
                              Expanded(
                                  child: box('المطلوب نقداً', fmt(due()))),
                              Expanded(
                                  child: GestureDetector(
                                      onTap: () async {
                                        await creditLines();
                                        redraw(() {});
                                      },
                                      child: box('المبيعات آجل (اضغط)',
                                          fmt(credit()), Colors.deepPurple))),
                            ]),
                            TextFormField(
                                keyboardType: digits,
                                decoration: deco('النقد المسلَّم للصندوق'),
                                onChanged: (v) => redraw(() => cash = v)),
                            if (cash.isNotEmpty)
                              box(
                                  val(cash) < due() - 0.01
                                      ? 'عجز'
                                      : val(cash) > due() + 0.01
                                          ? 'فائض'
                                          : 'مطابق',
                                  fmt((val(cash) - due()).abs()),
                                  val(cash) < due() - 0.01
                                      ? Colors.red
                                      : brand),
                            const SizedBox(height: 8),
                            SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                    onPressed: () async {
                                      if (busy) return;
                                      busy = true;
                                      warning = null;
                                      try {
                                        await save();
                                        if (page.mounted) Navigator.pop(page);
                                        if (mounted) {
                                          setState(() {});
                                          if (warning != null) {
                                            message(StateError(warning!));
                                          }
                                        }
                                      } catch (e) {
                                        busy = false;
                                        message(e);
                                      }
                                    },
                                    child: const Text('حفظ الوردية'))),
                            TextButton.icon(
                                onPressed: buyCurrency,
                                icon: Icon(
                                    can('buyfx')
                                        ? Icons.currency_exchange
                                        : Icons.lock,
                                    size: 18),
                                label: const Text('شراء عملة')),
                          ])),
                    ))));
  }

  Future<void> coverShift(Map<String, Object?> r) async {
    if (deny('edit')) return;
    if (r['actual'] == null) return;
    final all = {
      for (final a in ['المصروفات', 'الرواتب', 'الإيجار']) a: a,
      for (final a in await db.query('accounts', where: "kind = 'مصروف'"))
        '${a['name']}': '${a['name']}',
      for (final p in await people('عميل'))
        'party:${p['id']}': '${p['name']}'
    };
    final lines = [Line()];
    var note = '';
    final diff = (r['actual'] as num) -
        ((r['total'] as num) - (r['credit'] as num));
    await sheet(
        'تعديل وردية ${r['worker']}',
        (redraw) => [
              Text(diff < 0
                  ? 'العجز الحالي ${fmt(-diff)}'
                  : 'الفائض الحالي ${fmt(diff)}'),
              ...lineRows(lines, all, redraw, false),
              TextButton(
                  onPressed: () => redraw(() => lines.add(Line())),
                  child: const Text('إضافة دين أو مصروف')),
              input('سبب التعديل', (v) => note = v, digits: false),
            ], () async {
      if (note.trim().isEmpty ||
          lines.isEmpty ||
          lines.any((l) => l.acc == null || val(l.text) <= 0)) {
        throw StateError('أكمل الحساب والمبلغ وسبب التعديل');
      }
      final sum = lines.fold(0.0, (a, l) => a + val(l.text));
      if ((r['credit'] as num) + sum > (r['total'] as num) + 0.001) {
        throw StateError('المجموع أكبر من قيمة مبيعات الوردية');
      }
      await db.transaction((t) async {
        for (final l in lines) {
          await side(t, l.acc!, val(l.text));
        }
        await t.rawUpdate(
            "UPDATE shifts SET credit = credit + ?, debts = IFNULL(debts, '') || ?, log = IFNULL(log, '') || ? WHERE id = ?",
            [
              sum,
              lines.map((l) => ';${l.acc}=${val(l.text)}').join(),
              '\nتعديل ${now().substring(0, 10)}: ${fmt(sum)} ${note.trim()}',
              r['id']
            ]);
      });
    });
  }

  void cancelShift(Map<String, Object?> r) =>
      form('إلغاء الوردية لإعادة إدخالها؟', [], (_) async {
        if (r['nozzle_id'] == null) {
          throw StateError('لا يمكن إلغاء وردية من النسخة القديمة');
        }
        await db.transaction((t) async {
          final changed = await t.update('nozzles', {'last_reading': r['prev']},
              where: 'id = ? AND last_reading = ?',
              whereArgs: [r['nozzle_id'], r['curr']]);
          if (changed == 0) {
            throw StateError(
                'ألغِ الوردية الأحدث لهذا المسدس أولاً، أو راجع قراءته');
          }
          final sid = '${r['station_id']}';
          await side(t, 'box:$sid', -(r['actual'] as num).toDouble());
          for (final (k, v) in debtsOf(r['debts'])) {
            await side(t, k, -v);
          }
          await addStock(
              t, sid, '${r['fuel']}', (r['curr'] as num) - (r['prev'] as num) + 0.0);
          await t.delete('cash_movements',
              where: 'id = ?', whereArgs: [r['move_id'] ?? -1]);
          await t.delete('fx', where: 'shift_id = ?', whereArgs: [r['id']]);
          await t.delete('shifts', where: 'id = ?', whereArgs: [r['id']]);
        });
      });

  void editNozzle(Map<String, Object?> n) => form('تعديل المسدس', [
        Field('name', 'الاسم', initial: '${n['name']}'),
        Field('fuel', 'الوقود',
            options: {for (final f in fuels) f: f}, initial: '${n['fuel']}'),
        Field('price', 'سعر اللتر', numeric: true, initial: '${n['price']}'),
        Field('last', 'قراءة العداد',
            numeric: true, initial: '${n['last_reading']}'),
      ], (v) async {
        await db.update(
            'nozzles',
            {
              'name': need(v, 'name'),
              'fuel': v['fuel'],
              'price': positive(v, 'price'),
              'last_reading': number(need(v, 'last'))
            },
            where: 'id = ?',
            whereArgs: [n['id']]);
      });

  // الفواتير
  Future<void> addInvoice() async {
    if (deny('invoice')) return;
    final parties = [...await people()];
    final boxes = await options('cashboxes',
        where: "station_id = '$station' OR station_id IS NULL");
    final sid = station;
    await form('فاتورة جديدة', [
      Field('type', 'النوع', options: {for (final x in invoiceTypes) x: x}),
      Field('party', 'المورد أو العميل', options: {
        '': 'نقدي',
        for (final r in parties) '${r['id']}': '${r['name']} (${r['kind']})'
      }),
      Field('newName', 'أو اسم عميل/مورد جديد'),
      Field('phone', 'جوال أو ملاحظة للجديد'),
      Field('loc', 'المخزن',
          options: user == null ? places() : {sid: place(sid)}, initial: sid),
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
      final added = (v['newName'] ?? '').trim();
      if (added.isNotEmpty) {
        final kind = buying ? 'مورد' : 'عميل';
        final found =
            await db.query('parties', where: 'name = ?', whereArgs: [added]);
        if (found.isNotEmpty) {
          if (user != null && found.first['grp'] != sid) {
            throw StateError('الاسم مسجل في محطة أخرى');
          }
          v['party'] = '${found.first['id']}';
        } else {
          if (!await confirm(
              '$kind جديد: $added\nهل توافق على إضافته إلى الدليل؟')) {
            throw StateError('لم تتم الإضافة');
          }
          final id = await db.insert('parties', {
            'name': added,
            'kind': kind,
            'grp': sid,
            'note': v['phone']
          });
          v['party'] = '$id';
          parties.add({'id': id, 'name': added, 'kind': kind});
        }
      }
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
          'box': box,
          'party_id': v['party'],
          'move_id': paid > 0
              ? (await t.rawQuery('SELECT MAX(id) x FROM cash_movements'))
                  .first['x']
              : null,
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
    if (deny(const {'سند قبض': 'receipt', 'سند صرف': 'payment', 'مصروف': 'expense'}[kind] ?? 'admin')) return;
    final boxes = await options('cashboxes');
    final parties = await people();
    final sid = station;
    if (kind.startsWith('سند') && parties.isEmpty) {
      message(StateError('أضف عميلاً أو مورداً أولاً'));
      return;
    }
    await form(kind, [
      if (kind.startsWith('سند'))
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
          final receipt = kind == 'سند قبض';
          await moveCash(t, receipt ? null : box, receipt ? box : null, amount,
              kind, '${party['name']} $note', sid);
          await t.rawUpdate(
              'UPDATE cash_movements SET party_id = ? WHERE id = (SELECT MAX(id) FROM cash_movements)',
              [v['party']]);
          await side(t, 'party:${v['party']}', receipt ? -amount : amount);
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
  Future<void> partyForm([Map<String, Object?>? party]) async {
    final used = await db.rawQuery('SELECT DISTINCT grp FROM parties');
    final groups = {
      for (var i = 1; i <= 4; i++) 's$i': place('s$i'),
      for (final r in used)
        if ('${r['grp'] ?? ''}'.isNotEmpty) '${r['grp']}': groupName(r['grp']),
      '': 'بدون مجموعة'
    };
    await form(party == null ? 'عميل أو مورد' : 'تعديل الحساب', [
      Field('name', 'الاسم', initial: '${party?['name'] ?? ''}'),
      if (party == null)
        Field('kind', 'النوع', options: {'عميل': 'عميل', 'مورد': 'مورد'}),
      Field('grp', 'المجموعة',
          options: groups,
          initial: party == null ? station : '${party['grp'] ?? ''}'),
      Field('new', 'أو اكتب مجموعة جديدة'),
    ], (v) async {
      final name = need(v, 'name');
      final added = (v['new'] ?? '').trim();
      final grp = added.isEmpty ? v['grp'] : added;
      final same = await db.query('parties',
          where: 'name = ? AND id != ?',
          whereArgs: [name, party?['id'] ?? -1]);
      if (same.isNotEmpty) throw StateError('الاسم مسجل من قبل');
      if (party == null) {
        await db.insert(
            'parties', {'name': name, 'kind': v['kind'], 'grp': grp});
        return;
      }
      await db.transaction((t) async {
        await t.update('parties', {'name': name, 'grp': grp},
            where: 'id = ?', whereArgs: [party['id']]);
        await t.update('invoices', {'party': name},
            where: 'party = ? AND type LIKE ?',
            whereArgs: [
              party['name'],
              party['kind'] == 'عميل' ? '%بيع' : '%شراء'
            ]);
      });
    });
  }

  Future<void> showGroup(Object? grp) async {
    if (user != null && (grp != station || deny('statement'))) return;
    final list = await db.query('parties',
        where: "IFNULL(grp, '') = ?",
        whereArgs: ['${grp ?? ''}'],
        orderBy: 'name');
    num debit = 0, credit = 0;
    final rows = <List<String>>[];
    for (final r in list) {
      final v = (r['balance'] as num) * (r['kind'] == 'عميل' ? 1 : -1);
      v > 0 ? debit += v : credit -= v;
      rows.add([
        '${rows.length + 1}',
        '${r['name']}',
        fmt(v > 0 ? v : 0),
        fmt(v < 0 ? -v : 0)
      ]);
    }
    if (!mounted) return;
    final title = 'كشف ${groupName(grp)}';
    const headers = ['م', 'اسم الحساب', 'مدين', 'دائن'];
    final all = [
      ...rows,
      ['', 'الإجمالي', fmt(debit), fmt(credit)]
    ];
    Future<void> send(String format) async {
      try {
        await shareReport(title, headers, all, format);
      } catch (e) {
        message(e);
      }
    }

    await showDialog(
        context: context,
        builder: (c) => AlertDialog(
              title: Text(title),
              content: SizedBox(
                  width: double.maxFinite,
                  child: ListView(shrinkWrap: true, children: [
                    for (var i = 0; i < list.length; i++)
                      ListTile(
                          title: Text(rows[i][1]),
                          subtitle:
                              Text('مدين ${rows[i][2]} | دائن ${rows[i][3]}'),
                          onTap: () {
                            Navigator.pop(c);
                            statementForm('party:${list[i]['id']}');
                          }),
                    const Divider(),
                    Text('إجمالي المدين ${fmt(debit)}'),
                    Text('إجمالي الدائن ${fmt(credit)}'),
                  ])),
              actions: [
                TextButton(
                    onPressed: () => send('pdf'), child: const Text('PDF')),
                TextButton(
                    onPressed: () => send('xlsx'), child: const Text('Excel')),
                TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('إغلاق')),
              ],
            ));
  }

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
          [VoidCallback? tap, VoidCallback? hold, bool wide = false]) =>
      GestureDetector(
        onTap: tap,
        onLongPress: hold,
        child: Container(
          width: wide
              ? MediaQuery.sizeOf(context).width - 24
              : (MediaQuery.sizeOf(context).width - 32) / 2,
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

  Future<num> shiftExpenses() async {
    num sum = 0;
    for (final r in await db.query('shifts')) {
      for (final (k, v) in debtsOf(r['debts'])) {
        if (!k.startsWith('party:') && !k.startsWith('fx:')) sum += v;
      }
    }
    return sum;
  }

  Future<Map<String, num>> figures() async {
    Future<num> one(String sql) async =>
        ((await db.rawQuery(sql)).first['x'] ?? 0) as num;
    final cost = {
      for (final r in await db.rawQuery(
          "SELECT fuel, SUM(total)/SUM(qty) c FROM (SELECT fuel, total, qty FROM invoices WHERE type = 'شراء' UNION ALL SELECT item AS fuel, amount AS total, qty FROM openings WHERE kind = 'stock' AND amount > 0) GROUP BY fuel"))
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
    const exp = "('المصروفات', 'الرواتب', 'الإيجار')";
    final expenses = await one(
            "SELECT SUM(amount) x FROM cash_movements WHERE type = 'مصروف'") +
        await one(
            "SELECT SUM(CASE WHEN (dr IN $exp OR dr IN (SELECT name FROM accounts WHERE kind = 'مصروف')) THEN amount ELSE 0 END) - SUM(CASE WHEN (cr IN $exp OR cr IN (SELECT name FROM accounts WHERE kind = 'مصروف')) THEN amount ELSE 0 END) x FROM journal");
    final due = -((await trialBalance())['مصاريف مستحقة'] ?? 0);
    return {
      'sales': sales,
      'cogs': cogs,
      'expenses': expenses + await shiftExpenses(),
      'value': value,
      'due': due
    };
  }

  Future<(List<String>, List<List<String>>)> report(String name) async {
    Future<(List<String>, List<List<String>>)> table(String source,
        List<String> headers, List<String> Function(Map<String, Object?>) map) async {
      final rows = await db.query(source);
      return (headers, [for (final r in rows) map(r)]);
    }

    String day(Map<String, Object?> r) => '${r['created_at']}'.substring(0, 10);
    switch (name) {
      case 'ميزان المراجعة':
        final t = await trialBalance();
        num dr = 0, cr = 0;
        for (final x in t.values) {
          x > 0 ? dr += x : cr -= x;
        }
        return (
          ['الحساب', 'مدين', 'دائن'],
          [
            for (final e in t.entries)
              [e.key, fmt(e.value > 0 ? e.value : 0), fmt(e.value < 0 ? -e.value : 0)],
            ['الإجمالي', fmt(dr), fmt(cr)]
          ]
        );
      case 'قائمة الدخل':
        final f = await figures();
        return (
          ['البند', 'المبلغ'],
          [
            ['صافي المبيعات', fmt(f['sales'])],
            ['تكلفة المبيعات', fmt(f['cogs'])],
            ['المصروفات', fmt(f['expenses'])],
            ['صافي الربح التقريبي', fmt(f['sales']! - f['cogs']! - f['expenses']!)]
          ]
        );
      case 'دليل الحسابات':
        return (['الرمز', 'المجموعة', 'الحساب'], await chart());
      case 'الورديات':
        return table(
            'shifts',
            ['التاريخ', 'المحطة', 'الفوهة', 'العامل', 'من', 'إلى', 'القيمة', 'آجل وعملات'],
            (r) => [day(r), place('${r['station_id']}'), '${r['nozzle']}', '${r['worker']}', fmt(r['prev']), fmt(r['curr']), fmt(r['total']), fmt(r['credit'])]);
      case 'الفواتير':
        return table(
            'invoices',
            ['التاريخ', 'النوع', 'الطرف', 'الوقود', 'الكمية', 'السعر', 'الإجمالي', 'المدفوع'],
            (r) => [day(r), '${r['type']}', '${r['party']}', '${r['fuel']}', fmt(r['qty']), fmt(r['price']), fmt(r['total']), fmt(r['paid'])]);
      case 'المخزون':
        return table('stock', ['المخزن', 'الوقود', 'الكمية'],
            (r) => [place('${r['station_id']}'), '${r['fuel']}', fmt(r['qty'])]);
      case 'حركة الصناديق':
        final names = {
          for (final b in await db.query('cashboxes')) b['id']: '${b['name']}'
        };
        return table(
            'cash_movements',
            ['التاريخ', 'الحركة', 'النوع', 'البيان', 'من', 'إلى', 'المبلغ'],
            (r) => [day(r), r['from_cashbox_id'] == null ? 'وارد' : r['to_cashbox_id'] == null ? 'منصرف' : 'تحويل', '${r['type']}', '${r['note'] ?? ''}', names[r['from_cashbox_id']] ?? '-', names[r['to_cashbox_id']] ?? '-', fmt(r['amount'])]);
      case 'العملاء':
      case 'الموردون':
      case 'مجموعات الحسابات':
        final list = await db.query('parties', orderBy: 'grp, name');
        final kind = name == 'العملاء' ? 'عميل' : name == 'الموردون' ? 'مورد' : null;
        return (
          ['المجموعة', 'الاسم', 'النوع', 'الرصيد'],
          [
            for (final r in list)
              if (kind == null || r['kind'] == kind)
                [groupName(r['grp']), '${r['name']}', '${r['kind']}', fmt(r['balance'])]
          ]
        );
      case 'حركة المخزون':
        final rows = <List<String>>[];
        void put(Map<String, Object?> r, String move, String text, Object? loc, Object? qty) =>
            rows.add([day(r), move, text, place('$loc'), '${r['fuel']}', fmt(qty)]);
        for (final r in await db.query('stock_moves')) {
          final q = r['qty'] as num;
          final type = '${r['type']}';
          put(
              r,
              type == 'تحويل مخزني' ? 'تحويل' : type == 'توريد مخزني' ? 'وارد' : q >= 0 ? 'تسوية فائض' : 'تسوية عجز',
              '$type ${type == 'تحويل مخزني' ? 'إلى ${place('${r['to_loc']}')}' : ''} ${r['note'] ?? ''}',
              r['from_loc'],
              q.abs());
        }
        for (final r in await db.query('invoices')) {
          put(r, r['type'] == 'شراء' || r['type'] == 'مرتجع بيع' ? 'وارد' : 'منصرف', 'فاتورة ${r['type']} ${r['party']}', r['loc'], r['qty']);
        }
        for (final r in await db.query('shifts')) {
          put(r, 'منصرف', 'وردية ${r['worker']}', r['station_id'], (r['curr'] as num) - (r['prev'] as num));
        }
        for (final o
            in await db.query('openings', where: "kind = 'stock'")) {
          rows.add([
            '${o['date']}',
            'رصيد افتتاحي',
            openingText(o),
            place('${o['ref']}'),
            '${o['item']}',
            fmt(o['qty'])
          ]);
        }
        rows.sort((a, b) => b[0].compareTo(a[0]));
        return (['التاريخ', 'الحركة', 'البيان', 'المخزن', 'الوقود', 'الكمية'], rows);
      default:
        return table('parties', ['الاسم', 'النوع', 'الرصيد'],
            (r) => ['${r['name']}', '${r['kind']}', fmt(r['balance'])]);
    }
  }

  Future<void> view(String name,
      [(List<String>, List<List<String>>)? data]) async {
    if (data == null && deny('admin')) return;
    final (headers, rows) = data ?? await report(name);
    if (!mounted) return;
    Color tint(List<String> r) {
      final x = r.join(' ');
      if (x.contains('فائض')) return Colors.blue;
      if (x.contains('عجز')) return Colors.orange;
      if (x.contains('وارد')) return Colors.green;
      if (x.contains('منصرف')) return Colors.red;
      return brand;
    }

    Future<void> send(String format) async {
      try {
        await shareReport(name, headers, rows, format);
      } catch (e) {
        message(e);
      }
    }

    await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text(name),
              content: SizedBox(
                  width: double.maxFinite,
                  height: MediaQuery.sizeOf(c).height * .6,
                  child: rows.isEmpty
                      ? const Text('لا توجد بيانات')
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (c, i) => Card(
                              color: tint(rows[i]).withAlpha(35),
                              child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Text([
                                    for (var k = 0; k < headers.length; k++)
                                      '${headers[k]}: ${rows[i][k]}'
                                  ].join('\n')))))),
              actions: [
                TextButton(
                    onPressed: () => send('pdf'), child: const Text('PDF')),
                TextButton(
                    onPressed: () => send('xlsx'), child: const Text('Excel')),
                TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('إغلاق')),
              ],
            ));
  }

  Field get formatField => Field('format', 'الصيغة',
      options: {'pdf': 'PDF', 'xlsx': 'Excel'});

  void reportForm() => form('إصدار تقرير', [
        Field('name', 'التقرير', options: {for (final r in reports) r: r}),
        formatField,
      ], (v) async {
        final (headers, rows) = await report(v['name']!);
        await shareReport(v['name']!, headers, rows, v['format']!);
      });

  void invoiceForm(Map<String, Object?> i) =>
      form('إصدار الفاتورة ${i['id']}', [formatField], (v) async {
        await shareReport('فاتورة ${i['type']} رقم ${i['id']}', ['البيان', 'القيمة'], [
          ['التاريخ', '${i['created_at']}'.substring(0, 10)],
          ['المحطة', place('${i['station_id']}')],
          ['الطرف', '${i['party']}'],
          ['الوقود', '${i['fuel']}'],
          ['الكمية باللتر', fmt(i['qty'])],
          ['سعر اللتر', fmt(i['price'])],
          ['الإجمالي', fmt(i['total'])],
          ['المدفوع', fmt(i['paid'])],
          ['المتبقي', fmt((i['total'] as num) - (i['paid'] as num))],
        ], v['format']!);
      });

  Future<List<Widget>> dashboard(
      Widget Function(String, String, [String?]) row,
      Widget Function(String) head) async {
    final f = await figures();
    final sales = f['sales']!,
        cogs = f['cogs']!,
        expenses = f['expenses']!,
        value = f['value']!,
        due = f['due']!;
    Future<num> one(String sql) async =>
        ((await db.rawQuery(sql)).first['x'] ?? 0) as num;
    return [
      Padding(
          padding: const EdgeInsets.all(4),
          child: FilledButton.icon(
              onPressed: reportForm,
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('التقارير PDF و Excel'))),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        FilledButton.icon(
            onPressed: backup,
            icon: const Icon(Icons.backup),
            label: const Text('نسخة احتياطية')),
        const SizedBox(width: 8),
        OutlinedButton.icon(
            onPressed: restore,
            icon: const Icon(Icons.restore),
            label: const Text('استعادة')),
      ]),
      Wrap(children: [
        tile('المتبقي عند العملاء',
            await one("SELECT SUM(balance) x FROM parties WHERE kind = 'عميل'"),
            Icons.people, const Color(0xFF1565C0), () => view('العملاء')),
        tile('المتبقي للموردين',
            await one("SELECT SUM(balance) x FROM parties WHERE kind = 'مورد'"),
            Icons.local_shipping, const Color(0xFFC62828), () => view('الموردون')),
        tile('قيمة المخزون', value, Icons.oil_barrel, const Color(0xFFEF6C00),
            () => view('المخزون')),
        tile('الصناديق والبنوك',
            await one('SELECT SUM(balance) x FROM cashboxes'),
            Icons.account_balance, brand, () => setState(() => tab = 3)),
        tile('مصاريف مستحقة', due, Icons.schedule, const Color(0xFF6A1B9A),
            () => setState(() => tab = 4), null, true),
      ]),
      Wrap(children: [
        tile('قائمة الدخل: صافي الربح', sales - cogs - expenses,
            Icons.trending_up, const Color(0xFF2E7D32),
            () => view('قائمة الدخل'), null, true),
      ]),
    ];
  }

  Future<Map<String, String>> accounts() async => user != null
      ? {
          for (final a in ['المصروفات', 'الرواتب', 'الإيجار']) a: a,
          'box:$station': 'صندوق ${place(station)}',
          for (final r in await people('عميل'))
            'party:${r['id']}': '${r['name']}'
        }
      : {
        for (final a in baseAccounts) a: a,
        for (final r in await db.query('accounts'))
          '${r['name']}': '${r['name']}',
        for (final r in await db.query('cashboxes'))
          'box:${r['id']}': '${r['name']}',
        for (final r in await db.query('parties'))
          'party:${r['id']}': '${r['kind']}: ${r['name']}',
      };

  Future<void> simpleVoucher() async {
    final all = await accounts();
    await form('سند قيد بسيط', [
      Field('dr', 'المدين', options: all),
      Field('cr', 'الدائن', options: all),
      Field('amount', 'المبلغ', numeric: true),
      Field('note', 'البيان'),
    ], (v) => post(v['dr']!, v['cr']!, positive(v, 'amount'), need(v, 'note')));
  }

  Future<void> voucher({bool jard = false}) async {
    if (deny(jard ? 'jard' : 'admin')) return;
    final all = await accounts();
    final boxes = {
      if (user == null) '': 'بدون (قيد يدوي)',
      for (final b in await db.query('cashboxes',
          where: user == null ? null : "id = '$station'"))
        'box:${b['id']}': '${b['name']}'
    };
    var counter = jard ? 'box:$station' : '';
    var note = jard ? 'ديون وردية ${place(station)}' : '';
    final lines = [Line()];
    double sum(bool dr) =>
        lines.where((l) => l.dr == dr).fold(0.0, (a, l) => a + val(l.text));
    await sheet(jard ? 'جرد الوردية' : 'قيد متعدد الأطراف', (redraw) {
      final diff = sum(true) - sum(false);
      return [
        TextFormField(
            key: const ValueKey('note'),
            initialValue: note,
            decoration: const InputDecoration(labelText: 'البيان'),
            onChanged: (v) => note = v),
        DropdownButtonFormField<String>(
            key: const ValueKey('counter'),
            initialValue: counter,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: 'اعكس المجموع إلى صندوق'),
            items: [
              for (final b in boxes.entries)
                DropdownMenuItem(value: b.key, child: Text(b.value))
            ],
            onChanged: (v) => redraw(() => counter = v!)),
        ...lineRows(lines, all, redraw, true),
        TextButton(
            onPressed: () => redraw(() => lines.add(Line())),
            child: const Text('سطر جديد')),
        Text('مدين ${fmt(sum(true))}  |  دائن ${fmt(sum(false))}'),
        Text(counter.isEmpty
            ? 'الفرق ${fmt(diff.abs())}'
            : 'يُعكس إلى الصندوق ${fmt(diff)}'),
      ];
    }, () async {
      if (note.trim().isEmpty) throw StateError('اكتب البيان');
      if (lines.isEmpty ||
          lines.any((l) => l.acc == null || val(l.text) <= 0)) {
        throw StateError('أكمل الحساب والمبلغ في كل سطر');
      }
      final diff = sum(true) - sum(false);
      if (counter.isEmpty && diff.abs() >= 0.01) {
        throw StateError('القيد غير متوازن');
      }
      await postLines([
        for (final l in lines) (l.acc!, l.dr ? val(l.text) : -val(l.text)),
        if (counter.isNotEmpty && diff.abs() >= 0.01) (counter, -diff)
      ], note.trim());
    });
  }

  Future<List<(String, String, num)>> statement(String key) async {
    final items = <(String, String, num)>[];
    void add(Object? date, String text, num v) {
      if (v.abs() > 0.001) items.add(('${date ?? ''}', text, v));
    }

    final id = key.substring(key.indexOf(':') + 1);
    final isBox = key.startsWith('box:'), isParty = key.startsWith('party:');
    Map<String, Object?>? owner;
    if (isBox || isParty) {
      owner = (await db.query(isBox ? 'cashboxes' : 'parties',
              where: 'id = ?', whereArgs: [id]))
          .first;
    }
    final customer = owner?['kind'] == 'عميل';
    for (final m in await db.query('cash_movements')) {
      final a = m['amount'] as num;
      final text = '${m['type']} ${m['note'] ?? ''}';
      final at = m['created_at'];
      if (isBox) {
        if (m['to_cashbox_id'] == id) add(at, text, a);
        if (m['from_cashbox_id'] == id) add(at, text, -a);
      } else if (isParty) {
        if ('${m['party_id']}' == id) {
          add(at, text, m['type'] == 'سند قبض' ? -a : a);
        }
      } else {
        if (key == 'المصروفات' && m['type'] == 'مصروف') add(at, text, a);
        if (key == 'رأس المال' && m['type'] == 'رأس مال') add(at, text, -a);
        if (key == 'فروقات الصندوق' && m['type'] == 'تسوية جرد صندوق') {
          add(at, text, m['from_cashbox_id'] != null ? a : -a);
        }
      }
    }
    for (final r in await db.query('invoices')) {
      final type = '${r['type']}';
      final text =
          'فاتورة $type ${r['fuel']} رقم ${r['id']} ${r['doc'] == null ? '' : '- مستند ${r['doc']}'}';
      final plus = type == 'بيع' || type == 'مرتجع شراء';
      final rest = (r['total'] as num) - (r['paid'] as num);
      if (isParty &&
          r['party'] == owner!['name'] &&
          type.endsWith('بيع') == customer) {
        add(r['created_at'], text, plus ? rest : -rest);
      }
      if (key == (type.endsWith('شراء') ? 'المشتريات' : 'المبيعات')) {
        final total = r['total'] as num;
        add(r['created_at'], text,
            type == 'شراء' || type == 'مرتجع بيع' ? total : -total);
      }
    }
    for (final r in await db.query('shifts')) {
      final text =
          'وردية ${r['nozzle']} - ${r['worker']} ${r['doc'] == null ? '' : '- مستند ${r['doc']}'}';
      final at = r['created_at'];
      if (key == 'المبيعات') add(at, text, -(r['total'] as num));
      if (key == 'فروقات الصندوق' && r['actual'] != null) {
        add(at, text,
            (r['total'] as num) - (r['credit'] as num) - (r['actual'] as num));
      }
      for (final (k, v) in debtsOf(r['debts'])) {
        if (k == key) add(at, 'دين $text', v);
      }
    }
    for (final j in await db.query('journal')) {
      final a = j['amount'] as num;
      if (j['dr'] == key) add(j['created_at'], '${j['note']}', a);
      if (j['cr'] == key) add(j['created_at'], '${j['note']}', -a);
    }
    for (final o in await db.query('openings')) {
      final a = o['amount'] as num;
      final text = openingText(o);
      if (isParty && o['kind'] != 'stock' && '${o['ref']}' == id) {
        add(o['date'], text, a);
      }
      if (key == 'أرصدة افتتاحية') add(o['date'], text, -a);
      if (key == 'مخزون أول المدة' && o['kind'] == 'stock') {
        add(o['date'], text, a);
      }
    }
    items.sort((a, b) => a.$1.compareTo(b.$1));
    if (owner != null) {
      final real = (owner['balance'] as num) * (isParty && !customer ? -1 : 1);
      final other = real - items.fold<num>(0, (a, e) => a + e.$3);
      if (other.abs() > 0.01) items.insert(0, ('', 'رصيد سابق', other));
    }
    return [
      ...items.where((e) => e.$2.startsWith('رصيد افتتاحي')),
      ...items.where((e) => !e.$2.startsWith('رصيد افتتاحي'))
    ];
  }

  Future<List<(String, List<(String, String, num)>)>> ledgers(
      String key, String cur) async {
    final id = key.substring(key.indexOf(':') + 1);
    if (key.startsWith('stock:')) {
      final moves = <(String, String, String, num)>[];
      void add(Object? d, Object? fuel, String text, num q) =>
          moves.add(('${d ?? ''}', '$fuel', text, q));
      for (final m in await db.query('stock_moves')) {
        final q = m['qty'] as num;
        final transfer = m['type'] == 'تحويل مخزني';
        final text = '${m['type']} ${m['note'] ?? ''}';
        if (m['from_loc'] == id) {
          add(m['created_at'], m['fuel'], text, transfer ? -q : q);
        }
        if (transfer && m['to_loc'] == id) {
          add(m['created_at'], m['fuel'], text, q);
        }
      }
      for (final r in await db.query('invoices')) {
        if ((r['loc'] ?? r['station_id']) != id) continue;
        final q = r['qty'] as num;
        final inward = r['type'] == 'شراء' || r['type'] == 'مرتجع بيع';
        add(r['created_at'], r['fuel'], 'فاتورة ${r['type']} ${r['party']}',
            inward ? q : -q);
      }
      for (final r in await db.query('shifts')) {
        if (r['station_id'] != id || r['fuel'] == null) continue;
        add(r['created_at'], r['fuel'], 'وردية ${r['worker']}',
            (r['prev'] as num) - (r['curr'] as num));
      }
      for (final o in await db.query('openings',
          where: "kind = 'stock' AND ref = ?", whereArgs: [id])) {
        add(o['date'], o['item'], openingText(o), o['qty'] as num);
      }
      int rank(String t) => t.startsWith('رصيد افتتاحي') ? 0 : 1;
      moves.sort((a, b) => rank(a.$3) != rank(b.$3)
          ? rank(a.$3) - rank(b.$3)
          : a.$1.compareTo(b.$1));
      final stock =
          await db.query('stock', where: 'station_id = ?', whereArgs: [id]);
      final result = <(String, List<(String, String, num)>)>[];
      for (final f in fuels) {
        final items = [
          for (final m in moves)
            if (m.$2 == f) (m.$1, m.$3, m.$4)
        ];
        num real = 0;
        for (final r in stock.where((r) => r['fuel'] == f)) {
          real += r['qty'] as num;
        }
        final other = real - items.fold<num>(0, (a, e) => a + e.$3);
        if (other.abs() > 0.001) items.insert(0, ('', 'رصيد سابق', other));
        result.add((f, items));
      }
      return result;
    }
    return [
      if (cur == 'all' || cur == 'YER') ('يمني', await statement(key)),
      if (key.startsWith('box:'))
        for (final c in currencies.entries)
          if (cur == 'all' || cur == c.key)
            (
              c.value,
              [
                for (final r in await db.query('fx',
                    where: 'box = ? AND cur = ?',
                    whereArgs: [id, c.key],
                    orderBy: 'created_at'))
                  (
                    '${r['created_at']}',
                    '${r['shift_id'] == null ? 'شراء عملة' : 'بيع وقود'} بصرف ${fmt(r['rate'])}',
                    r['qty'] as num
                  )
              ]
            )
    ];
  }

  Future<(List<String>, List<List<String>>)> buildStatement(
      Map<String, String> labels,
      String? account,
      String mode,
      String cur,
      String from,
      String to) async {
    final total = mode == 'total';
    final isStock = account?.startsWith('stock:') ?? false;
    final keys = account != null
        ? [account]
        : labels.keys.where((k) => !k.startsWith('stock:')).toList();
    final lo = mode == 'range' ? from : '';
    final hi = mode == 'range'
        ? to
        : mode == 'today'
            ? now().substring(0, 10)
            : '9999';
    final rows = <List<String>>[];
    final grand = <String, (num, num, num)>{};
    String sideOf(num v) => v < 0
        ? (isStock ? 'سالب' : 'دائن')
        : (isStock ? '' : 'مدين');
    List<String> line(String date, String name, String text, String unit,
            num debit, num credit, num balance) =>
        [
          if (!total) date,
          if (total || account == null) name,
          if (!total) text,
          unit,
          fmt(debit),
          fmt(credit),
          fmt(balance.abs()),
          sideOf(balance)
        ];
    for (final k in keys) {
      for (final (unit, items) in await ledgers(k, cur)) {
        num opening = 0, debit = 0, credit = 0;
        final inside = <(String, String, num)>[];
        for (final (date, text, v) in items) {
          final day = date.length > 10 ? date.substring(0, 10) : date;
          if (day.compareTo(lo) < 0) {
            opening += v;
          } else if (day.compareTo(hi) <= 0) {
            inside.add((day, text, v));
          }
        }
        if (inside.isEmpty && opening == 0) continue;
        final name = labels[k]!;
        var balance = opening;
        if (!total && opening != 0) {
          rows.add(line(from, name, 'رصيد سابق', unit, 0, 0, opening));
        }
        for (final (day, text, v) in inside) {
          balance += v;
          v > 0 ? debit += v : credit -= v;
          if (!total) {
            rows.add(line(
                day, name, text, unit, v > 0 ? v : 0, v < 0 ? -v : 0, balance));
          }
        }
        rows.add(total
            ? line('', name, '', unit, debit, credit, balance)
            : line('', name, 'الإجمالي', unit, debit, credit, balance));
        final g = grand[unit] ?? (0, 0, 0);
        grand[unit] = (g.$1 + debit, g.$2 + credit, g.$3 + balance);
      }
    }
    if (account == null) {
      for (final e in grand.entries) {
        rows.add(total
            ? line('', 'الإجمالي العام', '', e.key, e.value.$1, e.value.$2,
                e.value.$3)
            : line('', '', 'الإجمالي العام', e.key, e.value.$1, e.value.$2,
                e.value.$3));
      }
    }
    return (
      [
        if (!total) 'التاريخ',
        if (total || account == null) 'الحساب',
        if (!total) 'البيان',
        isStock ? 'الوحدة' : 'العملة',
        isStock ? 'وارد' : 'مدين',
        isStock ? 'منصرف' : 'دائن',
        'الرصيد',
        'الحالة'
      ],
      rows
    );
  }

  Future<void> statementForm([String? key]) async {
    final labels = user == null
        ? {
            ...await accounts(),
            for (final l in places().entries)
              'stock:${l.key}': 'مخزون ${l.value}'
          }
        : {
            if (can('statement'))
              for (final r in await people('عميل'))
                'party:${r['id']}': '${r['name']}',
            if (can('cash')) 'box:$station': 'صندوق ${place(station)}',
            if (can('stock')) 'stock:$station': 'مخزون ${place(station)}'
          };
    if (labels.isEmpty || (key != null && !labels.containsKey(key))) {
      locked();
      return;
    }
    var account = key, mode = 'detail', cur = 'all', busy = false;
    final today = now().substring(0, 10);
    var from = '${today.substring(0, 8)}01', to = today;
    if (!mounted) return;
    await showDialog<void>(
        context: context,
        builder: (c) => StatefulBuilder(builder: (c, redraw) {
              Widget dateTile(
                      String label, String value, void Function(String) change) =>
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.calendar_month),
                      title: Text('$label $value'),
                      onTap: () async {
                        final d = await showDatePicker(
                            context: c,
                            initialDate: DateTime.parse(value),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2100));
                        if (d != null) {
                          redraw(
                              () => change(d.toIso8601String().substring(0, 10)));
                        }
                      });
              Widget choice(String label, Map<String, String> options,
                      String value, void Function(String) change) =>
                  DropdownButtonFormField<String>(
                      key: ValueKey(label),
                      initialValue: value,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: label),
                      items: [
                        for (final o in options.entries)
                          DropdownMenuItem(value: o.key, child: Text(o.value))
                      ],
                      onChanged: (v) => redraw(() => change(v!)));
              Future<void> issue(String output) async {
                if (busy) return;
                busy = true;
                try {
                  if (account == '') {
                    throw StateError('اختر الحساب من القائمة أو امسح البحث');
                  }
                  if (mode == 'range' && from.compareTo(to) > 0) {
                    throw StateError('تاريخ البداية بعد تاريخ النهاية');
                  }
                  final data = await buildStatement(
                      labels, account, mode, cur, from, to);
                  if (data.$2.isEmpty) {
                    throw StateError('لا توجد حركة مطابقة لهذا الاختيار');
                  }
                  final title =
                      'كشف ${account == null ? 'كل الحسابات' : labels[account]}${mode == 'range' ? ' من $from إلى $to' : mode == 'today' ? ' حتى $today' : ''}';
                  if (output == 'view') {
                    await view(title, data);
                  } else {
                    await shareReport(title, data.$1, data.$2, output);
                  }
                } catch (e) {
                  message(e);
                } finally {
                  busy = false;
                }
              }

              return AlertDialog(
                title: const Text('كشف حساب'),
                content: SizedBox(
                    width: double.maxFinite,
                    child: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      Autocomplete<String>(
                          initialValue: TextEditingValue(
                              text: key == null ? '' : labels[key] ?? ''),
                          displayStringForOption: (k) => labels[k]!,
                          optionsBuilder: (e) => labels.keys.where(
                              (k) => labels[k]!.contains(e.text.trim())),
                          onSelected: (k) => account = k,
                          fieldViewBuilder: (c, text, focus, submit) =>
                              TextField(
                                  controller: text,
                                  focusNode: focus,
                                  decoration: const InputDecoration(
                                      labelText: 'بحث باسم الحساب (فارغ = الكل)',
                                      prefixIcon: Icon(Icons.search)),
                                  onChanged: (v) => account =
                                      v.trim().isEmpty ? null : '')),
                      choice(
                          'نطاق التقرير',
                          {
                            'detail': 'الجميع تفصيلي',
                            'total': 'الجميع إجمالي',
                            'range': 'من تاريخ إلى تاريخ',
                            'today': 'حتى اليوم'
                          },
                          mode,
                          (v) => mode = v),
                      choice(
                          'العملة',
                          {
                            'all': 'الكل',
                            'YER': 'يمني',
                            'SAR': 'سعودي',
                            'USD': 'دولار',
                            'OMR': 'عماني'
                          },
                          cur,
                          (v) => cur = v),
                      if (mode == 'range') ...[
                        dateTile('من', from, (v) => from = v),
                        dateTile('إلى', to, (v) => to = v),
                      ],
                    ]))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('إغلاق')),
                  TextButton(
                      onPressed: () => issue('view'),
                      child: const Text('عرض')),
                  TextButton(
                      onPressed: () => issue('xlsx'),
                      child: const Text('Excel')),
                  FilledButton(
                      onPressed: () => issue('pdf'), child: const Text('PDF')),
                ],
              );
            }));
  }

  Future<void> accrued(bool paying) async {
    final boxes = await db.query('cashboxes');
    await form(paying ? 'سداد مصروف مستحق' : 'تسجيل مصروف مستحق', [
      paying
          ? Field('other', 'من صندوق', options: {
              for (final b in boxes) 'box:${b['id']}': '${b['name']}'
            })
          : Field('other', 'حساب المصروف', options: {
              for (final a in ['المصروفات', 'الرواتب', 'الإيجار']) a: a
            }),
      Field('amount', 'المبلغ', numeric: true),
      Field('note', 'البيان'),
    ], (v) async {
      final amount = positive(v, 'amount');
      if (paying) {
        final due = -((await trialBalance())['مصاريف مستحقة'] ?? 0);
        if (amount > due + 0.001) throw StateError('المبلغ أكبر من المستحق');
      }
      await post(paying ? 'مصاريف مستحقة' : v['other']!,
          paying ? v['other']! : 'مصاريف مستحقة', amount, need(v, 'note'));
    });
  }

  void addAccount() => form('حساب جديد', [
        Field('name', 'اسم الحساب'),
        Field('kind', 'النوع',
            options: {'مصروف': 'مصروف', 'أخرى': 'أخرى'}),
      ], (v) async {
        await db.insert(
            'accounts', {'name': need(v, 'name'), 'kind': v['kind']});
      });

  void reverse(List<Map<String, Object?>> group) => form('عكس القيد', [
        Field('note', 'سبب العكس'),
      ], (v) => postLines([
            for (final j in group)
              (
                '${j['dr']}' != '' && '${j['cr']}' != ''
                    ? '${j['dr']}'
                    : '${j['dr']}${j['cr']}',
                '${j['dr']}' != ''
                    ? -(j['amount'] as num).toDouble()
                    : (j['amount'] as num).toDouble()
              ),
            for (final j in group)
              if ('${j['dr']}' != '' && '${j['cr']}' != '')
                ('${j['cr']}', (j['amount'] as num).toDouble())
          ], 'عكس: ${need(v, 'note')}'));

  Future<void> copyTrial() async {
    final t = await trialBalance();
    await Clipboard.setData(ClipboardData(
        text: [
      'الحساب\tمدين\tدائن',
      for (final e in t.entries)
        '${e.key}\t${fmt(e.value > 0 ? e.value : 0)}\t${fmt(e.value < 0 ? -e.value : 0)}'
    ].join('\n')));
    if (mounted) message(StateError('تم النسخ، الصقه في Excel'));
  }

  void cancelInvoice(Map<String, Object?> i) =>
      form('إلغاء الفاتورة ${i['id']}؟', [], (_) async {
        if (i['box'] == null) {
          throw StateError('لا يمكن إلغاء فاتورة من النسخة القديمة');
        }
        final type = '${i['type']}';
        final sign = (type == 'شراء' || type == 'مرتجع بيع') ? 1 : -1;
        final paid = (i['paid'] as num).toDouble();
        final rest = (i['total'] as num) - paid;
        await db.transaction((t) async {
          await addStock(t, '${i['loc']}', '${i['fuel']}',
              -sign * (i['qty'] as num).toDouble());
          await side(t, 'box:${i['box']}', sign * paid);
          if ('${i['party_id']}'.isNotEmpty) {
            await t.rawUpdate(
                'UPDATE parties SET balance = balance - ? WHERE id = ?',
                [type.startsWith('مرتجع') ? -rest : rest, i['party_id']]);
          }
          await t.delete('cash_movements',
              where: 'id = ?', whereArgs: [i['move_id'] ?? -1]);
          await t.delete('invoices', where: 'id = ?', whereArgs: [i['id']]);
        });
      });

  Future<void> backup() async {
    try {
      final path = db.path;
      await db.close();
      final Uint8List bytes;
      try {
        bytes = await File(path).readAsBytes();
      } finally {
        await openDb();
      }
      final date = now().substring(0, 10);
      await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'application/octet-stream')],
          fileNameOverrides: ['fuel_backup_$date.db']));
    } catch (e) {
      message(e);
    }
  }

  void restore() =>
      form('استعادة نسخة؟ ستحل محل البيانات الحالية', [], (_) async {
        final file = await openFile();
        if (file == null) throw StateError('لم يتم اختيار ملف');
        final path = db.path;
        final temp = File('$path.new');
        await temp.writeAsBytes(await file.readAsBytes(), flush: true);
        final test = await openDatabase(temp.path,
            readOnly: true, singleInstance: false);
        final valid = (await test.query('sqlite_master',
                    where: "name = 'cashboxes'"))
                .isNotEmpty &&
            await test.getVersion() <= 10;
        await test.close();
        if (!valid) throw StateError('الملف ليس نسخة صالحة من هذا التطبيق');
        await db.close();
        await temp.rename(path);
        cfg.clear();
        await openDb();
      });

  void locked() => message(StateError('غير مفعّل لصلاحياتك'));

  bool deny(String key) {
    if (can(key)) return false;
    locked();
    return true;
  }

  bool tabOpen(int i) => const [
        ['home'],
        ['shift', 'daily', 'jard', 'buyfx', 'edit'],
        ['stock', 'invoice'],
        ['cash', 'receipt', 'payment', 'expense'],
        ['statement']
      ][i]
          .any(can);

  Widget action(String key, String title, IconData icon, Color color,
      VoidCallback run,
      [String sub = '']) {
    final ok = can(key);
    return Opacity(
        opacity: ok ? 1 : .4,
        child: Card(
            color: color.withAlpha(35),
            child: ListTile(
                leading: Icon(icon, color: color, size: 30),
                title: Text(title),
                subtitle: ok && sub.isNotEmpty ? Text(sub) : null,
                trailing: ok ? null : const Icon(Icons.lock),
                onTap: ok ? run : locked)));
  }

  Future<List<Widget>> workerContent() async {
    final sid = station;
    Future<num> one(String sql, List<Object?> args) async =>
        ((await db.rawQuery(sql, args)).first['x'] ?? 0) as num;
    final title = Card(
        child: ListTile(
            leading: const Icon(Icons.person),
            title: Text('${user!['name']} - ${place(sid)}')));
    if (!tabOpen(tab)) return [title, action('none', 'غير مفعّل', Icons.block, Colors.grey, locked)];
    switch (tab) {
      case 0:
        final sales = await one(
            'SELECT SUM(total) x FROM shifts WHERE station_id = ? AND created_at LIKE ?',
            [sid, '${now().substring(0, 10)}%']);
        final due = await one(
            "SELECT SUM(balance) x FROM parties WHERE kind = 'عميل' AND grp = ?",
            [sid]);
        return [
          title,
          action('home', 'مبيعات اليوم', Icons.today, brand, () {}, fmt(sales)),
          action('home', 'ديون عملاء المحطة', Icons.people, Colors.indigo,
              () {}, fmt(due)),
        ];
      case 1:
        final nozzles = await db.query('nozzles',
            where: 'station_id = ?', whereArgs: [sid], orderBy: 'id');
        final log = can('shift') || can('daily') || can('edit')
            ? await db.query('shifts',
                where: 'station_id = ?',
                whereArgs: [sid],
                orderBy: 'id DESC',
                limit: 50)
            : <Map<String, Object?>>[];
        return [
          title,
          for (final n in nozzles)
            action(
                'shift',
                '${n['name']}',
                Icons.local_gas_station,
                fuelColor(n['fuel']),
                () => closeShift(n),
                'العداد ${fmt(n['last_reading'])} - السعر ${fmt(n['price'])}'),
          action('daily', 'الوردية اليومية', Icons.today, Colors.indigo,
              dailyShift),
          action('jard', 'جرد الوردية', Icons.fact_check, Colors.purple,
              () => voucher(jard: true)),
          action('buyfx', 'شراء العملات', Icons.currency_exchange, Colors.teal,
              buyCurrency),
          action('edit', 'تعديل الورديات', Icons.edit, Colors.brown,
              () => message(StateError('اضغط الوردية في السجل لتعديلها، ومطولاً لإلغائها'))),
          for (final r in log)
            Card(
                child: ListTile(
                    title: Text('${r['worker']} - ${r['nozzle']}'),
                    subtitle: Text('${r['created_at']}'.substring(0, 10)),
                    trailing: Text(fmt(r['total'])),
                    onTap: () => coverShift(r),
                    onLongPress: () {
                      if (!deny('edit')) cancelShift(r);
                    })),
        ];
      case 2:
        final stock = can('stock')
            ? await db
                .query('stock', where: 'station_id = ?', whereArgs: [sid])
            : <Map<String, Object?>>[];
        return [
          title,
          action('invoice', 'فاتورة جديدة', Icons.receipt_long, Colors.blue,
              addInvoice),
          action('stock', 'كشف مخزون المحطة', Icons.oil_barrel, Colors.orange,
              () => statementForm('stock:$sid')),
          for (final r in stock)
            action('stock', '${r['fuel']}', Icons.oil_barrel,
                fuelColor(r['fuel']), () {}, '${fmt(r['qty'])} لتر'),
        ];
      case 3:
        final balance = can('cash')
            ? await one('SELECT balance x FROM cashboxes WHERE id = ?', [sid])
            : 0;
        return [
          title,
          action('cash', 'صندوق المحطة', Icons.account_balance, brand,
              () => statementForm('box:$sid'), fmt(balance)),
          action('receipt', 'سند قبض', Icons.south_west, Colors.green,
              () => cashAction('سند قبض')),
          action('payment', 'سند صرف', Icons.north_east, Colors.deepOrange,
              () => cashAction('سند صرف')),
          action('expense', 'مصروف', Icons.money_off, Colors.red,
              () => cashAction('مصروف')),
        ];
      default:
        final list = await people('عميل');
        return [
          title,
          action('statement', 'كشف حساب', Icons.description, Colors.teal,
              statementForm),
          action('statement', 'كشف مجموعة المحطة', Icons.groups, Colors.indigo,
              () => showGroup(sid)),
          for (final r in list)
            action('statement', '${r['name']}', Icons.person, brand,
                () => statementForm('party:${r['id']}'), fmt(r['balance'])),
        ];
    }
  }

  Future<void> setSetting(String k, String v) async {
    await db.rawInsert(
        'INSERT OR REPLACE INTO settings VALUES(?, ?)', [k, v]);
    cfg[k] = v;
  }

  Future<void> setSession(String id) async {
    await setSetting('session', id);
    await loadSession();
    if (!mounted) return;
    setState(() {
      if (user != null) station = '${user!['station_id']}';
      tab = user == null ? 0 : 1;
    });
  }

  Future<void> switchUser() async {
    if ((cfg['admin_pin'] ?? '').isEmpty) {
      message(StateError('عيّن رمز المدير أولاً من الإعدادات والصلاحيات'));
      return;
    }
    final users = await db.query('users', where: 'active = 1');
    if (users.isEmpty) {
      message(StateError('أضف عاملاً أولاً'));
      return;
    }
    await form('تبديل إلى عامل', [
      Field('id', 'العامل',
          options: {for (final u in users) '${u['id']}': '${u['name']}'}),
    ], (v) async {
      final u = users.firstWhere((u) => '${u['id']}' == v['id']);
      final pin = '${u['pin'] ?? ''}';
      if (pin.isNotEmpty && await ask('رمز ${u['name']}', '') != pin) {
        throw StateError('الرمز غير صحيح');
      }
      await setSession(v['id']!);
    });
  }

  Future<void> accountMenu() async {
    if (user != null) {
      final pin = await ask('رمز المدير', '');
      if (pin == null) return;
      if (pin != cfg['admin_pin']) {
        message(StateError('الرمز غير صحيح'));
        return;
      }
      await setSession('');
      return;
    }
    final choice = await showDialog<int>(
        context: context,
        builder: (c) => SimpleDialog(children: [
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, 1),
                  child: const Text('الإعدادات والصلاحيات')),
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, 2),
                  child: const Text('قفل / تبديل المستخدم')),
            ]));
    if (choice == 1) await permissions();
    if (choice == 2) await switchUser();
  }

  Future<void> userForm(Map<String, Object?>? u) async {
    var name = '${u?['name'] ?? ''}', phone = '${u?['phone'] ?? ''}';
    var pin = '${u?['pin'] ?? ''}', sid = '${u?['station_id'] ?? 's1'}';
    var active = (u?['active'] ?? 1) == 1;
    final perms = '${u?['perms'] ?? 'shift,daily,statement'}'.split(',').toSet();
    Widget text(String label, String value, void Function(String) changed) =>
        TextFormField(
            initialValue: value,
            decoration: InputDecoration(labelText: label),
            onChanged: changed);
    await showDialog<void>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, redraw) => AlertDialog(
                  title: Text(u == null ? 'عامل جديد' : 'صلاحيات العامل'),
                  content: SizedBox(
                      width: double.maxFinite,
                      child: SingleChildScrollView(
                          child: Column(children: [
                        text('اسم العامل', name, (v) => name = v),
                        text('جوال واتساب', phone, (v) => phone = v),
                        text('رمز الدخول (اختياري)', pin, (v) => pin = v),
                        DropdownButtonFormField<String>(
                            initialValue: sid,
                            decoration: const InputDecoration(
                                labelText: 'المحطة المعيّنة'),
                            items: [
                              for (var i = 1; i <= 4; i++)
                                DropdownMenuItem(
                                    value: 's$i', child: Text(place('s$i')))
                            ],
                            onChanged: (v) => sid = v!),
                        SwitchListTile(
                            title: const Text('الحساب نشط'),
                            value: active,
                            onChanged: (v) => redraw(() => active = v)),
                        const Divider(),
                        for (final e in screens.entries)
                          SwitchListTile(
                              dense: true,
                              title: Text(e.value),
                              value: perms.contains(e.key),
                              onChanged: (v) => redraw(() => v
                                  ? perms.add(e.key)
                                  : perms.remove(e.key))),
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('إلغاء')),
                    FilledButton(
                        onPressed: () async {
                          if (name.trim().isEmpty) {
                            message(StateError('أدخل اسم العامل'));
                            return;
                          }
                          final row = {
                            'name': name.trim(),
                            'phone': phone.trim(),
                            'pin': pin.trim(),
                            'station_id': sid,
                            'active': active ? 1 : 0,
                            'perms': perms.where(screens.containsKey).join(',')
                          };
                          if (u == null) {
                            await db.insert('users', row);
                          } else {
                            await db.update('users', row,
                                where: 'id = ?', whereArgs: [u['id']]);
                          }
                          if (c.mounted) Navigator.pop(c);
                        },
                        child: const Text('حفظ')),
                  ],
                )));
  }

  String rulesFor(Map<String, Object?> u) {
    final perms = '${u['perms']}'.split(',');
    return 'مرحباً ${u['name']}\nمحطتك: ${place('${u['station_id']}')}\nصلاحياتك: ${[
      for (final e in screens.entries)
        if (perms.contains(e.key)) e.value
    ].join('، ')}\n${cfg['rules'] ?? defaultRules}';
  }

  Future<void> sendTo(Map<String, Object?> u, String text, bool link) async {
    if (!link) {
      await SharePlus.instance.share(ShareParams(text: text));
      return;
    }
    var phone = '${u['phone']}'.replaceAll(RegExp(r'\D'), '');
    if (phone.length == 9 && phone.startsWith('7')) phone = '967$phone';
    await Clipboard.setData(ClipboardData(
        text: 'https://wa.me/$phone?text=${Uri.encodeComponent(text)}'));
    message(StateError('نُسخ رابط واتساب، الصقه في المتصفح'));
  }

  Future<void> permissions() async {
    if (deny('admin')) return;
    var users = await db.query('users', orderBy: 'name');
    var pin = cfg['admin_pin'] ?? '',
        url = cfg['apk_url'] ?? '',
        rules = cfg['rules'] ?? defaultRules;
    if (!mounted) return;
    Widget text(String label, String value, void Function(String) changed,
            [int lines = 1]) =>
        TextFormField(
            initialValue: value,
            maxLines: lines,
            decoration: InputDecoration(labelText: label),
            onChanged: changed);
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (page) => StatefulBuilder(
                builder: (page, redraw) => Scaffold(
                      appBar:
                          AppBar(title: const Text('الإعدادات والصلاحيات')),
                      body: SingleChildScrollView(
                          padding: const EdgeInsets.all(12),
                          child: Column(children: [
                            text('رمز المدير (PIN)', pin, (v) => pin = v),
                            text('رابط التحميل المعتمد', url, (v) => url = v),
                            text('نص قاعدة التشغيل', rules, (v) => rules = v, 4),
                            FilledButton(
                                onPressed: () async {
                                  await setSetting('admin_pin', pin.trim());
                                  await setSetting('apk_url', url.trim());
                                  await setSetting('rules', rules.trim());
                                  redraw(() {});
                                  message(StateError('تم الحفظ'));
                                },
                                child: const Text('حفظ الإعدادات')),
                            const Divider(),
                            for (final u in users)
                              Card(
                                  child: Column(children: [
                                ListTile(
                                    title: Text('${u['name']}'),
                                    subtitle: Text(
                                        '${place('${u['station_id']}')} - ${u['phone']}${u['active'] == 1 ? '' : ' - موقوف'}'),
                                    trailing: const Icon(Icons.tune),
                                    onTap: () async {
                                      await userForm(u);
                                      users = await db.query('users',
                                          orderBy: 'name');
                                      redraw(() {});
                                    }),
                                Wrap(children: [
                                  for (final m in [
                                    (
                                      'رابط التحميل',
                                      'رابط تحميل التطبيق:\n$url\nلا تشاركه مع أحد.'
                                    ),
                                    ('قاعدة التشغيل', rulesFor(u))
                                  ]) ...[
                                    TextButton.icon(
                                        onPressed: () =>
                                            sendTo(u, m.$2, false),
                                        icon: const Icon(Icons.share, size: 16),
                                        label: Text(m.$1)),
                                    IconButton(
                                        onPressed: () => sendTo(u, m.$2, true),
                                        icon: const Icon(Icons.link)),
                                  ]
                                ]),
                              ])),
                            FilledButton.tonal(
                                onPressed: () async {
                                  await userForm(null);
                                  users = await db.query('users',
                                      orderBy: 'name');
                                  redraw(() {});
                                },
                                child: const Text('إضافة عامل')),
                          ])),
                    ))));
  }

  Future<void> openingForm(String kind, [Map<String, Object?>? row]) async {
    final stock = kind == 'stock';
    final customer = kind == 'customer';
    final word = customer ? 'عميل' : 'مورد';
    final parties = stock
        ? <Map<String, Object?>>[]
        : await db.query('parties',
            where: 'kind = ?', whereArgs: [word], orderBy: 'name');
    final old = row ?? <String, Object?>{};
    final cur = '${old['cur'] ?? 'YER'}';
    final positiveSide = (old['amount'] as num? ?? (customer ? 1 : -1)) >= 0;
    final meta = newMeta();
    if (row != null) {
      meta['date'] = '${row['date']}';
      meta['doc'] = '${row['doc'] ?? ''}';
    }
    await form(row == null ? 'رصيد افتتاحي' : 'تعديل رصيد (صفر للحذف)', [
      if (stock && row == null) ...[
        Field('loc', 'المحطة / المخزن', options: places(), initial: station),
        Field('item', 'الصنف', options: {for (final f in fuels) f: f}),
      ],
      if (stock) ...[
        Field('qty', 'الكمية الافتتاحية',
            numeric: true, initial: '${old['qty'] ?? ''}'),
        Field('cost', 'تكلفة الوحدة',
            numeric: true, initial: '${old['cost'] ?? ''}'),
      ],
      if (!stock && row == null) ...[
        Field('party', word, options: {
          '': 'جديد (اكتب اسمه)',
          for (final p in parties) '${p['id']}': '${p['name']}'
        }),
        Field('newName', 'اسم $word الجديد'),
        Field('grp', 'محطة $word الجديد',
            options: {for (var i = 1; i <= 4; i++) 's$i': place('s$i')},
            initial: station),
      ],
      if (!stock) ...[
        Field('amount', 'الرصيد الافتتاحي',
            numeric: true, initial: '${old['original'] ?? ''}'),
        Field('dir', 'الاتجاه',
            options: customer
                ? {'debit': 'عليه (مدين لنا)', 'credit': 'له (دائن)'}
                : {'credit': 'له (علينا دفعه)', 'debit': 'عليه (لنا عنده)'},
            initial: positiveSide ? 'debit' : 'credit'),
      ],
      Field('cur', 'العملة',
          options: {'YER': 'ريال يمني', ...currencies}, initial: cur),
      Field('rate', 'سعر الصرف (لغير اليمني)',
          numeric: true, initial: '${old['rate'] ?? '1'}'),
    ], (v) async {
      final date = now().substring(0, 10);
      final c = v['cur']!;
      final rate = c == 'YER' ? 1.0 : positive(v, 'rate');
      if (c != 'YER' && rate == 1) throw StateError('أدخل سعر الصرف');
      final original = number(need(v, stock ? 'qty' : 'amount'));
      final cost = stock ? number(v['cost']) : 0.0;
      final value = stock
          ? original * cost * rate
          : original * rate * (v['dir'] == 'debit' ? 1 : -1);
      var ref = '${old['ref'] ?? (stock ? v['loc'] : v['party'])}';
      final item = '${old['item'] ?? (stock ? v['item'] : '')}';
      if (row == null && original <= 0) throw StateError('أدخل رقماً أكبر من صفر');
      if (!stock && row == null && ref.isEmpty) {
        final name = need(v, 'newName');
        final same =
            await db.query('parties', where: 'name = ?', whereArgs: [name]);
        if (same.isNotEmpty) {
          throw StateError('الاسم مسجل من قبل، اختره من القائمة');
        }
        if (!await confirm('$word جديد: $name\nهل توافق على إضافته؟')) {
          throw StateError('لم تتم الإضافة');
        }
        ref = '${await db.insert('parties', {
              'name': name,
              'kind': word,
              'grp': v['grp']
            })}';
      }
      await db.transaction((t) async {
        // يُرحَّل الفرق فقط عن المسجّل، فلا يتكرر الأثر
        final found = await t.query('openings',
            where: 'kind = ? AND ref = ? AND item = ?',
            whereArgs: [kind, ref, item]);
        if (row == null && found.isNotEmpty) {
          throw StateError('لهذا الحساب رصيد افتتاحي، اضغطه لتعديله');
        }
        final prior = found.isEmpty ? null : found.first;
        if (stock) {
          await addStock(
              t, ref, item, original - (prior?['qty'] as num? ?? 0));
        } else {
          await side(t, 'party:$ref',
              value - (prior?['amount'] as num? ?? 0).toDouble());
        }
        if (original == 0) {
          await t.delete('openings', where: 'id = ?', whereArgs: [old['id']]);
          return;
        }
        final data = {
          'kind': kind,
          'ref': ref,
          'item': item,
          'qty': stock ? original : 0,
          'cost': cost,
          'amount': value,
          'cur': c,
          'rate': rate,
          'original': stock ? value / rate : original,
          'doc': txDoc,
          'date': date,
          'opening_posted': 1
        };
        if (prior == null) {
          await t.insert('openings', data);
        } else {
          await t.update('openings', data,
              where: 'id = ?', whereArgs: [prior['id']]);
        }
      });
    }, meta);
  }

  Future<void> openingsPage() async {
    if (deny('admin')) return;
    var rows = await db.query('openings', orderBy: 'id');
    var names = {
      for (final p in await db.query('parties')) '${p['id']}': '${p['name']}'
    };
    if (!mounted) return;
    const tabs = {
      'stock': 'المخزون',
      'customer': 'العملاء',
      'supplier': 'الموردين'
    };
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (page) => StatefulBuilder(
                builder: (page, redraw) => DefaultTabController(
                    length: 3,
                    child: Scaffold(
                      appBar: AppBar(
                          title: const Text('الأرصدة الافتتاحية'),
                          bottom: TabBar(
                              labelColor: Colors.white,
                              unselectedLabelColor: Colors.white70,
                              tabs: [
                                for (final t in tabs.values) Tab(text: t)
                              ])),
                      body: TabBarView(children: [
                        for (final k in tabs.keys)
                          ListView(
                              padding: const EdgeInsets.all(10),
                              children: [
                                for (final r in [
                                  null,
                                  ...rows.where((r) => r['kind'] == k)
                                ])
                                  Card(
                                      child: ListTile(
                                          leading: Icon(r == null
                                              ? Icons.add_circle
                                              : Icons.flag),
                                          title: Text(r == null
                                              ? 'إضافة رصيد افتتاحي'
                                              : k == 'stock'
                                                  ? '${place('${r['ref']}')} - ${r['item']}'
                                                  : names['${r['ref']}'] ?? '-'),
                                          subtitle: r == null
                                              ? null
                                              : Text(
                                                  '${r['date']} | ${openingText(r)}'),
                                          trailing: r == null
                                              ? null
                                              : Text(k == 'stock'
                                                  ? fmt(r['qty'])
                                                  : '${fmt((r['amount'] as num).abs())}\n${(r['amount'] as num) > 0 ? 'عليه' : 'له'}'),
                                          onTap: () async {
                                            await openingForm(k, r);
                                            rows = await db.query('openings',
                                                orderBy: 'id');
                                            names = {
                                              for (final p in await db
                                                  .query('parties'))
                                                '${p['id']}': '${p['name']}'
                                            };
                                            redraw(() {});
                                          }))
                              ])
                      ]),
                    )))));
  }

  Future<List<Widget>> content() async {
    if (user != null) return workerContent();
    Widget row(String title, String sub, [String? end, VoidCallback? tap,
            VoidCallback? hold]) =>
        Card(
            child: ListTile(
                leading: CircleAvatar(
                    backgroundColor: title.contains('ديزل')
                        ? fuelColor('ديزل')
                        : look(title).$2,
                    child: Icon(look(title).$1, color: Colors.white, size: 18)),
                title: Text(title),
                subtitle: Text(sub),
                trailing: end == null
                    ? null
                    : Text(end,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                onTap: tap,
                onLongPress: hold));
    Widget head(String s) => Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: brand.withAlpha(30),
            borderRadius: BorderRadius.circular(12)),
        child: Text(s,
            style: const TextStyle(
                color: brand, fontSize: 16, fontWeight: FontWeight.bold)));
    Widget button(String s, VoidCallback f) {
      final (icon, color) = look(s);
      return GestureDetector(
        onTap: f,
        child: Container(
          width: (MediaQuery.sizeOf(context).width - 40) / 3,
          height: 92,
          margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
              gradient: LinearGradient(
                  colors: [color, Color.lerp(color, Colors.black, .3)!]),
              borderRadius: BorderRadius.circular(18)),
          child:
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: Colors.white),
            const SizedBox(height: 4),
            Text(s,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 12)),
          ]),
        ),
      );
    }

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
        Wrap(children: [
          button('إضافة مسدس', addNozzle),
          button('جرد الوردية', () => voucher(jard: true)),
        ]),
        head('اضغط المسدس لإغلاق الوردية، ومطولاً لتعديله'),
        Wrap(children: [
          for (final n in nozzles)
            tile(
                '${n['name']}\n${n['fuel']} - السعر ${fmt(n['price'])}',
                n['last_reading'],
                Icons.local_gas_station,
                fuelColor(n['fuel']),
                () => closeShift(n),
                () => editNozzle(n)),
          tile(
              'الوردية اليومية (مبيعات اليوم)',
              shifts
                  .where((r) => '${r['created_at']}'
                      .startsWith(now().substring(0, 10)))
                  .fold<num>(0, (a, r) => a + (r['total'] as num)),
              Icons.today,
              const Color(0xFF283593),
              dailyShift,
              null,
              true),
        ]),
        head('سجل الورديات: اضغط للتعديل، ومطولاً للإلغاء'),
        for (final s in shifts)
          row(
              '${s['worker']} - ${s['nozzle']}',
              '${day(s['created_at'])}\nمن ${fmt(s['prev'])} إلى ${fmt(s['curr'])}، آجل وعملات ${fmt(s['credit'])}'
                  '${s['actual'] == null ? '' : '\nالنقد ${fmt(s['actual'])}، الفرق ${fmt((s['actual'] as num) - (s['total'] as num) + (s['credit'] as num))}'}'
                  '${s['log'] ?? ''}',
              fmt(s['total']),
              () => coverShift(s),
              () => cancelShift(s)),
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
          Wrap(children: [
            for (final f in fuels)
              tile(
                  f,
                  all
                          .where((r) =>
                              r['station_id'] == loc && r['fuel'] == f)
                          .map((r) => r['qty'])
                          .firstOrNull ??
                      0,
                  Icons.oil_barrel,
                  fuelColor(f))
          ]),
        ],
        Wrap(children: [button('حركة المخزون', () => view('حركة المخزون'))]),
        head('الفواتير: اضغط للإصدار، ومطولاً للإلغاء'),
        for (final i in invoices)
          row(
              '${i['type']} ${i['fuel']} - ${i['party']}',
              '${day(i['created_at'])}\n${fmt(i['qty'])} لتر، المدفوع ${fmt(i['paid'])}',
              fmt(i['total']),
              () => invoiceForm(i),
              () => cancelInvoice(i)),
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
          button('سند قبض', () => cashAction('سند قبض')),
          button('سند صرف', () => cashAction('سند صرف')),
          button('رأس مال', () => cashAction('رأس مال')),
          button('جرد الصندوق', () => cashAction('جرد الصندوق')),
          button('صندوق أو بنك جديد', addBox),
        ]),
        head('اضغط الصندوق لكشف حسابه، ومطولاً لتعديل اسمه'),
        Wrap(children: [
          for (final b in boxes)
            tile('${b['name']}', b['balance'], Icons.account_balance_wallet,
                b['station_id'] == null ? const Color(0xFF4527A0) : brand,
                () => statementForm('box:${b['id']}'), () => rename(b)),
          for (final r in await db.rawQuery(
              'SELECT box, cur, SUM(qty) q FROM fx GROUP BY box, cur'))
            tile(
                '${currencies[r['cur']]} - ${boxes.where((b) => b['id'] == r['box']).map((b) => b['name']).join()}',
                r['q'],
                Icons.currency_exchange,
                const Color(0xFF00695C)),
        ]),
        Wrap(children: [button('حركة الصناديق', () => view('حركة الصناديق'))]),
      ];
    }
    Future<num> sum(String sql) async =>
        ((await db.rawQuery(sql, [station])).first['x'] ?? 0) as num;
    final parties = await db.query('parties');
    final records = await db.query('records');
    final trial = await trialBalance();
    final tree = await chart();
    final names = await accounts();
    final journal =
        await db.query('journal', orderBy: 'id DESC', limit: 100);
    num debit = 0, credit = 0;
    for (final x in trial.values) {
      x > 0 ? debit += x : credit -= x;
    }
    return [
      Wrap(children: [
        button('سند قيد بسيط', simpleVoucher),
        button('قيد متعدد الأطراف', voucher),
        button('كشف حساب', statementForm),
        button('مصروف مستحق', () => accrued(false)),
        button('سداد مستحق', () => accrued(true)),
        button('حساب جديد', addAccount),
        button('أرصدة افتتاحية', openingsPage),
        button('نسخ الميزان إلى Excel', copyTrial),
      ]),
      Wrap(children: [
        for (final r in ['دليل الحسابات', 'ميزان المراجعة', 'مجموعات الحسابات'])
          button(r, () => view(r)),
      ]),
      head('قيود اليومية (اضغط مطولاً لعكس القيد)'),
      for (final g in () {
        final m = <String, List<Map<String, Object?>>>{};
        for (final j in journal) {
          (m['${j['grp'] ?? 'i${j['id']}'}'] ??= []).add(j);
        }
        return m.values;
      }())
        row(
            '${g.first['note']}',
            [
              for (final j in g)
                if ('${j['dr']}' != '')
                  'من ح/ ${names[j['dr']] ?? j['dr']}  ${fmt(j['amount'])}',
              for (final j in g)
                if ('${j['cr']}' != '')
                  'إلى ح/ ${names[j['cr']] ?? j['cr']}  ${fmt(j['amount'])}',
              day(g.first['created_at'])
            ].join('\n'),
            null,
            null,
            () => reverse(g)),
      head('ملخص المحطة (منذ البداية)'),
      Wrap(children: [
        tile('مبيعات العدادات',
            await sum('SELECT SUM(total) x FROM shifts WHERE station_id = ?'),
            Icons.local_gas_station, const Color(0xFF2E7D32)),
        tile('المشتريات',
            await sum("SELECT SUM(total) x FROM invoices WHERE type = 'شراء' AND station_id = ?"),
            Icons.shopping_cart, const Color(0xFF1565C0)),
        tile('المصروفات',
            await sum("SELECT SUM(amount) x FROM cash_movements WHERE type = 'مصروف' AND station_id = ?"),
            Icons.money_off, const Color(0xFFC62828), null, null, true),
      ]),
      Wrap(children: [
        button('عميل أو مورد', partyForm),
        button('موظف أو أصل', addRecord),
      ]),
      head('العملاء والموردون: اضغط المجموعة أو الاسم للكشف، ومطولاً للتعديل'),
      for (final g in {for (final r in parties) '${r['grp'] ?? ''}'}) ...[
        GestureDetector(
            onTap: () => showGroup(g),
            child: head('${groupName(g)}  ◂ كشف المجموعة')),
        for (final r in parties.where((r) => '${r['grp'] ?? ''}' == g))
          row(
              '${r['name']}',
              r['kind'] == 'عميل' ? 'عميل، عليه' : 'مورد، له',
              fmt(r['balance']),
              () => statementForm('party:${r['id']}'),
              () => partyForm(r)),
      ],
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
                onPressed: () => user == null ? settings() : locked(),
                icon: Icon(user == null ? Icons.settings : Icons.lock)),
            IconButton(
                onPressed: accountMenu,
                icon: const Icon(Icons.manage_accounts)),
            DropdownButton<String>(
              value: station,
              dropdownColor: brand,
              style: const TextStyle(color: Colors.white, fontSize: 16),
              items: [
                for (var i = 1; i <= 4; i++)
                  DropdownMenuItem(value: 's$i', child: Text(place('s$i')))
              ],
              onChanged: user == null
                  ? (v) => setState(() => station = v!)
                  : null,
              disabledHint: Text(place(station),
                  style: const TextStyle(color: Colors.white)),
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
          onDestinationSelected: (i) =>
              tabOpen(i) ? setState(() => tab = i) : locked(),
          destinations: [
            for (final (i, d) in const [
              (Icons.dashboard, 'الرئيسية'),
              (Icons.local_gas_station, 'الوردية'),
              (Icons.receipt_long, 'المخزون'),
              (Icons.account_balance_wallet, 'الصناديق'),
              (Icons.folder, 'الحسابات')
            ].indexed)
              NavigationDestination(
                  icon: Opacity(
                      opacity: tabOpen(i) ? 1 : .35,
                      child: Icon(tabOpen(i) ? d.$1 : Icons.lock)),
                  label: d.$2),
          ],
        ),
      );
}
