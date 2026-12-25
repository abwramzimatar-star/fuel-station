import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FuelShiftApp());
}

class FuelShiftApp extends StatelessWidget {
  const FuelShiftApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'وردية المحطة',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0F172A),
      ),
      home: const OpenShiftScreen(),
    );
  }
}

class NozzleRecord {
  final int id;
  final String title;
  final String fuelType;
  final double pricePerLiter;
  final double? previousReading;

  const NozzleRecord({
    required this.id,
    required this.title,
    required this.fuelType,
    required this.pricePerLiter,
    this.previousReading,
  });

  NozzleRecord copyWith({double? previousReading}) {
    return NozzleRecord(
      id: id,
      title: title,
      fuelType: fuelType,
      pricePerLiter: pricePerLiter,
      previousReading: previousReading,
    );
  }
}

class StationDatabase {
  StationDatabase._();
  static final StationDatabase instance = StationDatabase._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = p.join(await getDatabasesPath(), 'fuel_station.db');
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE nozzles (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            fuel_type TEXT NOT NULL,
            price_per_liter REAL NOT NULL,
            previous_reading REAL
          )
        ''');

        await db.execute('''
          CREATE TABLE shift_closures (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            closed_at TEXT NOT NULL,
            total_liters REAL NOT NULL,
            total_amount REAL NOT NULL
          )
        ''');

        // تعريف المسدسات فقط بدون أي قراءات ابتدائية وهمية
        final initialNozzles = [
          {'title': 'مضخة 1 - مسدس 1', 'fuel_type': 'بنزين', 'price_per_liter': 2.50, 'previous_reading': null},
          {'title': 'مضخة 1 - مسدس 2', 'fuel_type': 'بنزين', 'price_per_liter': 2.50, 'previous_reading': null},
          {'title': 'مضخة 2 - مسدس 1', 'fuel_type': 'ديزل', 'price_per_liter': 2.10, 'previous_reading': null},
          {'title': 'مضخة 2 - مسدس 2', 'fuel_type': 'ديزل', 'price_per_liter': 2.10, 'previous_reading': null},
        ];

        for (final nozzle in initialNozzles) {
          await db.insert('nozzles', nozzle);
        }
      },
    );
    return _db!;
  }

  Future<List<NozzleRecord>> getNozzles() async {
    final db = await database;
    final rows = await db.query('nozzles', orderBy: 'id ASC');
    return rows.map((row) {
      final rawPrev = row['previous_reading'];
      return NozzleRecord(
        id: row['id'] as int,
        title: row['title'] as String,
        fuelType: row['fuel_type'] as String,
        pricePerLiter: (row['price_per_liter'] as num).toDouble(),
        previousReading: rawPrev == null ? null : (rawPrev as num).toDouble(),
      );
    }).toList();
  }

  Future<void> closeShiftAndCarryForward({
    required Map<int, double> currentReadings,
    required Map<int, double> tankReturns,
    required List<NozzleRecord> nozzles,
  }) async {
    final db = await database;
    double totalLiters = 0;
    double totalAmount = 0;

    await db.transaction((txn) async {
      for (final nozzle in nozzles) {
        final current = currentReadings[nozzle.id]!;
        final returned = tankReturns[nozzle.id] ?? 0;
        final prev = nozzle.previousReading ?? current;
        final netLiters = (current - prev - returned).clamp(0, double.infinity);

        totalLiters += netLiters;
        totalAmount += netLiters * nozzle.pricePerLiter;

        await txn.update(
          'nozzles',
          {'previous_reading': current},
          where: 'id = ?',
          whereArgs: [nozzle.id],
        );
      }

      await txn.insert('shift_closures', {
        'closed_at': DateTime.now().toIso8601String(),
        'total_liters': totalLiters,
        'total_amount': totalAmount,
      });
    });
  }
}

class OpenShiftScreen extends StatefulWidget {
  const OpenShiftScreen({super.key});

  @override
  State<OpenShiftScreen> createState() => _OpenShiftScreenState();
}

class _OpenShiftScreenState extends State<OpenShiftScreen> {
  List<NozzleRecord> _nozzles = [];
  final Map<int, TextEditingController> _currentControllers = {};
  final Map<int, TextEditingController> _returnControllers = {};
  bool _loading = true;
  bool _saving = false;
  late final String _shiftStartedAt;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _shiftStartedAt =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    _loadNozzles();
  }

  Future<void> _loadNozzles() async {
    setState(() => _loading = true);
    final nozzles = await StationDatabase.instance.getNozzles();

    for (final c in _currentControllers.values) {
      c.dispose();
    }
    for (final c in _returnControllers.values) {
      c.dispose();
    }
    _currentControllers.clear();
    _returnControllers.clear();

    for (final nozzle in nozzles) {
      _currentControllers[nozzle.id] = TextEditingController();
      _returnControllers[nozzle.id] = TextEditingController();
    }

    if (!mounted) return;
    setState(() {
      _nozzles = nozzles;
      _loading = false;
    });
  }

  @override
  void dispose() {
    for (final c in _currentControllers.values) {
      c.dispose();
    }
    for (final c in _returnControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _canCloseShift {
    if (_nozzles.isEmpty || _saving) return false;
    for (final nozzle in _nozzles) {
      final currentText = _currentControllers[nozzle.id]?.text.trim() ?? '';
      final currentVal = double.tryParse(currentText);
      if (currentVal == null) return false;

      final returnText = _returnControllers[nozzle.id]?.text.trim() ?? '';
      final returnVal = returnText.isEmpty ? 0.0 : double.tryParse(returnText);
      if (returnVal == null || returnVal < 0) return false;

      if (nozzle.previousReading != null && currentVal < nozzle.previousReading!) {
        return false;
      }
    }
    return true;
  }

  String _formatReading(double? val) {
    if (val == null) return 'غير مسجلة';
    return val % 1 == 0 ? val.toInt().toString() : val.toString();
  }

  Future<void> _handleCloseShift() async {
    if (!_canCloseShift) return;

    final currentReadings = <int, double>{};
    final tankReturns = <int, double>{};

    for (final nozzle in _nozzles) {
      currentReadings[nozzle.id] = double.parse(_currentControllers[nozzle.id]!.text.trim());
      final retText = _returnControllers[nozzle.id]!.text.trim();
      tankReturns[nozzle.id] = retText.isEmpty ? 0.0 : double.parse(retText);
    }

    setState(() => _saving = true);
    try {
      await StationDatabase.instance.closeShiftAndCarryForward(
        currentReadings: currentReadings,
        tankReturns: tankReturns,
        nozzles: _nozzles,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إغلاق الوردية وترحيل القراءات إلى القاعدة')),
      );
      await _loadNozzles();
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('وردية مفتوحة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'عامل الوردية - منذ $_shiftStartedAt',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _nozzles.length,
                      itemBuilder: (context, index) {
                        final nozzle = _nozzles[index];
                        final currentCtrl = _currentControllers[nozzle.id]!;
                        final returnCtrl = _returnControllers[nozzle.id]!;

                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      nozzle.title,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    Text(
                                      '${nozzle.fuelType} - ${nozzle.pricePerLiter.toStringAsFixed(2)} للتر',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('القراءة السابقة'),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0F172A),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        _formatReading(nozzle.previousReading),
                                        style: const TextStyle(color: Colors.white),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: currentCtrl,
                                        keyboardType: const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                        decoration: const InputDecoration(
                                          labelText: 'القراءة الحالية',
                                          border: OutlineInputBorder(),
                                        ),
                                        onChanged: (_) => setState(() {}),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: TextField(
                                        controller: returnCtrl,
                                        keyboardType: const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                        decoration: const InputDecoration(
                                          labelText: 'مرتجع للخزان',
                                          border: OutlineInputBorder(),
                                        ),
                                        onChanged: (_) => setState(() {}),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton(
                          onPressed: _canCloseShift ? _handleCloseShift : null,
                          child: _saving
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('إغلاق الوردية'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
