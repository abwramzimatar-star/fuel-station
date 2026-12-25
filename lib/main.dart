import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      home: const MainShellScreen(),
    );
  }
}

class NozzleRecord {
  final int id;
  final String title;
  final String fuelType;
  final double pricePerLiter;
  final double? previousReading;
  final bool isActive;

  const NozzleRecord({
    required this.id,
    required this.title,
    required this.fuelType,
    required this.pricePerLiter,
    this.previousReading,
    this.isActive = true,
  });
}

class ShiftSummary {
  final int id;
  final String workerName;
  final String openedAt;
  final String closedAt;
  final double totalLiters;
  final double totalAmount;
  final double creditSales;
  final double expenses;
  final double cashCollected;
  final double variance;

  const ShiftSummary({
    required this.id,
    required this.workerName,
    required this.openedAt,
    required this.closedAt,
    required this.totalLiters,
    required this.totalAmount,
    required this.creditSales,
    required this.expenses,
    required this.cashCollected,
    required this.variance,
  });
}

class ShiftNozzleDetail {
  final String nozzleTitle;
  final String fuelType;
  final double pricePerLiter;
  final double? previousReading;
  final double currentReading;
  final double tankReturn;
  final double netLiters;
  final double amount;

  const ShiftNozzleDetail({
    required this.nozzleTitle,
    required this.fuelType,
    required this.pricePerLiter,
    required this.previousReading,
    required this.currentReading,
    required this.tankReturn,
    required this.netLiters,
    required this.amount,
  });
}

class StockMovement {
  final String fuelType;
  final String movementType;
  final double liters;
  final double unitCost;
  final double amount;
  final String createdAt;
  final String? supplier;
  final String? invoiceNumber;

  const StockMovement({
    required this.fuelType,
    required this.movementType,
    required this.liters,
    required this.unitCost,
    required this.amount,
    required this.createdAt,
    this.supplier,
    this.invoiceNumber,
  });
}

class StationDatabase {
  StationDatabase._();
  static final StationDatabase instance = StationDatabase._();

  Future<Database>? _dbFuture;

  Future<Database> get database async {
    final future = _dbFuture ??= _openDatabase();
    try {
      return await future;
    } catch (_) {
      if (identical(_dbFuture, future)) _dbFuture = null;
      rethrow;
    }
  }

  Future<Database> _openDatabase() async {
    final dbPath = p.join(await getDatabasesPath(), 'fuel_station.db');
    return openDatabase(
      dbPath,
      version: 4,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createTables(db);
        await _createInventoryTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE nozzles ADD COLUMN is_active INTEGER NOT NULL DEFAULT 1');
          await db.execute('ALTER TABLE shift_closures ADD COLUMN worker_name TEXT NOT NULL DEFAULT "عامل الوردية"');
          await db.execute('ALTER TABLE shift_closures ADD COLUMN opened_at TEXT NOT NULL DEFAULT ""');
          await db.execute('ALTER TABLE shift_closures ADD COLUMN expenses REAL NOT NULL DEFAULT 0');
          await db.execute('ALTER TABLE shift_closures ADD COLUMN cash_collected REAL NOT NULL DEFAULT 0');
          await db.execute('ALTER TABLE shift_closures ADD COLUMN variance REAL NOT NULL DEFAULT 0');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS shift_nozzle_details (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              shift_id INTEGER NOT NULL,
              nozzle_title TEXT NOT NULL,
              fuel_type TEXT NOT NULL,
              price_per_liter REAL NOT NULL,
              previous_reading REAL,
              current_reading REAL NOT NULL,
              tank_return REAL NOT NULL,
              net_liters REAL NOT NULL,
              amount REAL NOT NULL,
              FOREIGN KEY (shift_id) REFERENCES shift_closures (id) ON DELETE CASCADE
            )
          ''');
        }
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE shift_closures ADD COLUMN credit_sales REAL NOT NULL DEFAULT 0');
        }
        if (oldVersion < 4) {
          await _createInventoryTables(db);
        }
      },
    );
  }

  Future<void> _createInventoryTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS fuel_purchases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        supplier TEXT NOT NULL,
        invoice_number TEXT NOT NULL DEFAULT '',
        fuel_type TEXT NOT NULL,
        liters REAL NOT NULL CHECK (liters > 0),
        unit_cost REAL NOT NULL CHECK (unit_cost >= 0),
        total_cost REAL NOT NULL CHECK (total_cost >= 0),
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS inventory_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        fuel_type TEXT NOT NULL,
        movement_type TEXT NOT NULL CHECK (movement_type IN ('opening', 'purchase', 'sale')),
        liters REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        amount REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        purchase_id INTEGER,
        shift_id INTEGER,
        FOREIGN KEY (purchase_id) REFERENCES fuel_purchases (id) ON DELETE RESTRICT,
        FOREIGN KEY (shift_id) REFERENCES shift_closures (id) ON DELETE CASCADE,
        UNIQUE (shift_id, fuel_type, movement_type)
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_inventory_movements_fuel_type ON inventory_movements (fuel_type)',
    );
  }

  Future<void> _createTables(Database db) async {
    await db.execute('''
      CREATE TABLE nozzles (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        fuel_type TEXT NOT NULL,
        price_per_liter REAL NOT NULL,
        previous_reading REAL,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE shift_closures (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        worker_name TEXT NOT NULL,
        opened_at TEXT NOT NULL,
        closed_at TEXT NOT NULL,
        total_liters REAL NOT NULL,
        total_amount REAL NOT NULL,
        credit_sales REAL NOT NULL DEFAULT 0,
        expenses REAL NOT NULL DEFAULT 0,
        cash_collected REAL NOT NULL DEFAULT 0,
        variance REAL NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE shift_nozzle_details (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        shift_id INTEGER NOT NULL,
        nozzle_title TEXT NOT NULL,
        fuel_type TEXT NOT NULL,
        price_per_liter REAL NOT NULL,
        previous_reading REAL,
        current_reading REAL NOT NULL,
        tank_return REAL NOT NULL,
        net_liters REAL NOT NULL,
        amount REAL NOT NULL,
        FOREIGN KEY (shift_id) REFERENCES shift_closures (id) ON DELETE CASCADE
      )
    ''');

    final initialNozzles = [
      {'title': 'مضخة 1 - مسدس 1', 'fuel_type': 'بنزين', 'price_per_liter': 2.50, 'previous_reading': null, 'is_active': 1},
      {'title': 'مضخة 1 - مسدس 2', 'fuel_type': 'بنزين', 'price_per_liter': 2.50, 'previous_reading': null, 'is_active': 1},
      {'title': 'مضخة 2 - مسدس 1', 'fuel_type': 'ديزل', 'price_per_liter': 2.10, 'previous_reading': null, 'is_active': 1},
      {'title': 'مضخة 2 - مسدس 2', 'fuel_type': 'ديزل', 'price_per_liter': 2.10, 'previous_reading': null, 'is_active': 1},
    ];

    for (final nozzle in initialNozzles) {
      await db.insert('nozzles', nozzle);
    }
  }

  Future<Map<String, double>> getFuelStockBalances() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT fuel_type, SUM(liters) AS balance
      FROM inventory_movements
      GROUP BY fuel_type
    ''');
    return {
      for (final row in rows)
        row['fuel_type'] as String:
            ((row['balance'] as num?) ?? 0).toDouble(),
    };
  }

  Future<List<StockMovement>> getRecentInventoryMovements() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT m.fuel_type, m.movement_type, m.liters, m.unit_cost, m.amount,
             m.created_at, p.supplier, p.invoice_number
      FROM inventory_movements m
      LEFT JOIN fuel_purchases p ON p.id = m.purchase_id
      ORDER BY m.id DESC
      LIMIT 50
    ''');
    return rows.map((row) {
      return StockMovement(
        fuelType: row['fuel_type'] as String,
        movementType: row['movement_type'] as String,
        liters: (row['liters'] as num).toDouble(),
        unitCost: (row['unit_cost'] as num).toDouble(),
        amount: (row['amount'] as num).toDouble(),
        createdAt: row['created_at'] as String,
        supplier: row['supplier'] as String?,
        invoiceNumber: row['invoice_number'] as String?,
      );
    }).toList();
  }

  Future<void> addFuelPurchase({
    required String supplier,
    required String invoiceNumber,
    required String fuelType,
    required double liters,
    required double unitCost,
  }) async {
    if (supplier.trim().isEmpty || fuelType.trim().isEmpty) {
      throw ArgumentError('يجب إدخال المورد ونوع الوقود');
    }
    final totalCost = liters * unitCost;
    if (!liters.isFinite ||
        liters <= 0 ||
        !unitCost.isFinite ||
        unitCost < 0 ||
        !totalCost.isFinite) {
      throw ArgumentError('كمية الشراء أو سعر اللتر غير صالح');
    }

    final db = await database;
    await db.transaction((txn) async {
      final createdAt = DateTime.now().toIso8601String();
      final purchaseId = await txn.insert('fuel_purchases', {
        'supplier': supplier.trim(),
        'invoice_number': invoiceNumber.trim(),
        'fuel_type': fuelType.trim(),
        'liters': liters,
        'unit_cost': unitCost,
        'total_cost': totalCost,
        'created_at': createdAt,
      });
      await txn.insert('inventory_movements', {
        'fuel_type': fuelType.trim(),
        'movement_type': 'purchase',
        'liters': liters,
        'unit_cost': unitCost,
        'amount': totalCost,
        'created_at': createdAt,
        'purchase_id': purchaseId,
      });
    });
  }

  Future<void> recordOpeningStock({
    required String fuelType,
    required double liters,
  }) async {
    if (fuelType.trim().isEmpty || !liters.isFinite || liters <= 0) {
      throw ArgumentError('نوع الوقود والرصيد الافتتاحي غير صالحين');
    }
    final db = await database;
    await db.transaction((txn) async {
      final existing = await txn.query(
        'inventory_movements',
        columns: ['id'],
        where: 'fuel_type = ?',
        whereArgs: [fuelType.trim()],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw StateError('تم تسجيل حركة لهذا النوع من الوقود مسبقاً');
      }
      await txn.insert('inventory_movements', {
        'fuel_type': fuelType.trim(),
        'movement_type': 'opening',
        'liters': liters,
        'created_at': DateTime.now().toIso8601String(),
      });
    });
  }

  Future<List<NozzleRecord>> getNozzles({bool onlyActive = false}) async {
    final db = await database;
    final rows = await db.query(
      'nozzles',
      where: onlyActive ? 'is_active = 1' : null,
      orderBy: 'id ASC',
    );
    return rows.map((row) {
      final rawPrev = row['previous_reading'];
      return NozzleRecord(
        id: row['id'] as int,
        title: row['title'] as String,
        fuelType: row['fuel_type'] as String,
        pricePerLiter: (row['price_per_liter'] as num).toDouble(),
        previousReading: rawPrev == null ? null : (rawPrev as num).toDouble(),
        isActive: ((row['is_active'] as int?) ?? 1) == 1,
      );
    }).toList();
  }

  Future<void> addNozzle({
    required String title,
    required String fuelType,
    required double pricePerLiter,
    double? previousReading,
  }) async {
    final db = await database;
    await db.insert('nozzles', {
      'title': title.trim(),
      'fuel_type': fuelType.trim(),
      'price_per_liter': pricePerLiter,
      'previous_reading': previousReading,
      'is_active': 1,
    });
  }

  Future<void> updateNozzle({
    required int id,
    required String title,
    required String fuelType,
    required double pricePerLiter,
    required bool isActive,
    required double? previousReading,
  }) async {
    final db = await database;
    await db.update(
      'nozzles',
      {
        'title': title.trim(),
        'fuel_type': fuelType.trim(),
        'price_per_liter': pricePerLiter,
        'previous_reading': previousReading,
        'is_active': isActive ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> closeShiftAndCarryForward({
    required String workerName,
    required String openedAt,
    required Map<int, double> currentReadings,
    required Map<int, double> tankReturns,
    required List<NozzleRecord> nozzles,
    required double creditSales,
    required double expenses,
    required double cashCollected,
  }) async {
    if (!creditSales.isFinite ||
        !expenses.isFinite ||
        !cashCollected.isFinite ||
        creditSales < 0 ||
        expenses < 0 ||
        cashCollected < 0) {
      throw ArgumentError('قيم تسوية الوردية يجب أن تكون أرقاماً صالحة وغير سالبة');
    }

    final db = await database;
    double totalLiters = 0;
    double totalAmount = 0;

    await db.transaction((txn) async {
      final detailsToInsert = <Map<String, Object?>>[];
      final salesByFuelType = <String, List<double>>{};

      for (final nozzle in nozzles) {
        final current = currentReadings[nozzle.id];
        if (current == null || !current.isFinite || current < 0) {
          throw ArgumentError('قراءة غير صالحة للمسدس ${nozzle.title}');
        }
        final returned = tankReturns[nozzle.id] ?? 0.0;
        if (!returned.isFinite || returned < 0) {
          throw ArgumentError('المرتجع غير صالح للمسدس ${nozzle.title}');
        }
        final prev = nozzle.previousReading;
        if (prev == null && returned > 0) {
          throw ArgumentError('لا يمكن احتساب المرتجع قبل تسجيل قراءة سابقة للمسدس ${nozzle.title}');
        }
        if (prev != null) {
          if (!prev.isFinite || prev < 0) {
            throw ArgumentError('القراءة السابقة غير صالحة للمسدس ${nozzle.title}');
          }
          if (current < prev) {
            throw ArgumentError('القراءة الحالية أقل من السابقة للمسدس ${nozzle.title}');
          }
          if (returned > current - prev) {
            throw ArgumentError('المرتجع يتجاوز فرق القراءة للمسدس ${nozzle.title}');
          }
        }
        final netLiters = prev == null ? 0.0 : (current - prev - returned).clamp(0.0, double.infinity);
        if (!nozzle.pricePerLiter.isFinite || nozzle.pricePerLiter <= 0) {
          throw ArgumentError('سعر غير صالح للمسدس ${nozzle.title}');
        }
        final amount = netLiters * nozzle.pricePerLiter;
        if (!netLiters.isFinite || !amount.isFinite) {
          throw ArgumentError('قيمة مبيعات غير صالحة للمسدس ${nozzle.title}');
        }

        totalLiters += netLiters;
        totalAmount += amount;
        final fuelTotals = salesByFuelType.putIfAbsent(
          nozzle.fuelType,
          () => [0, 0],
        );
        fuelTotals[0] += netLiters;
        fuelTotals[1] += amount;
        if (!totalLiters.isFinite || !totalAmount.isFinite) {
          throw ArgumentError('إجمالي الوردية خارج النطاق الصحيح');
        }

        detailsToInsert.add({
          'nozzle_title': nozzle.title,
          'fuel_type': nozzle.fuelType,
          'price_per_liter': nozzle.pricePerLiter,
          'previous_reading': prev,
          'current_reading': current,
          'tank_return': returned,
          'net_liters': netLiters,
          'amount': amount,
        });

        await txn.update(
          'nozzles',
          {'previous_reading': current},
          where: 'id = ?',
          whereArgs: [nozzle.id],
        );
      }

      final expectedCash = (totalAmount - creditSales - expenses).clamp(0.0, double.infinity);
      final variance = cashCollected - expectedCash;
      if (!expectedCash.isFinite || !variance.isFinite) {
        throw ArgumentError('تسوية الوردية خارج النطاق الصحيح');
      }

      final shiftId = await txn.insert('shift_closures', {
        'worker_name': workerName.trim().isEmpty ? 'عامل الوردية' : workerName.trim(),
        'opened_at': openedAt,
        'closed_at': DateTime.now().toIso8601String(),
        'total_liters': totalLiters,
        'total_amount': totalAmount,
        'credit_sales': creditSales,
        'expenses': expenses,
        'cash_collected': cashCollected,
        'variance': variance,
      });

      for (final entry in salesByFuelType.entries) {
        final liters = entry.value[0];
        final amount = entry.value[1];
        if (liters == 0) continue;
        await txn.insert('inventory_movements', {
          'fuel_type': entry.key,
          'movement_type': 'sale',
          'liters': -liters,
          'unit_cost': amount / liters,
          'amount': amount,
          'created_at': DateTime.now().toIso8601String(),
          'shift_id': shiftId,
        });
      }

      for (final d in detailsToInsert) {
        await txn.insert('shift_nozzle_details', {
          'shift_id': shiftId,
          ...d,
        });
      }
    });
  }

  Future<List<ShiftSummary>> getShifts() async {
    final db = await database;
    final rows = await db.query('shift_closures', orderBy: 'id DESC');
    return rows.map((row) {
      return ShiftSummary(
        id: row['id'] as int,
        workerName: (row['worker_name'] as String?) ?? 'عامل الوردية',
        openedAt: (row['opened_at'] as String?) ?? '',
        closedAt: (row['closed_at'] as String?) ?? '',
        totalLiters: ((row['total_liters'] as num?) ?? 0).toDouble(),
        totalAmount: ((row['total_amount'] as num?) ?? 0).toDouble(),
        creditSales: ((row['credit_sales'] as num?) ?? 0).toDouble(),
        expenses: ((row['expenses'] as num?) ?? 0).toDouble(),
        cashCollected: ((row['cash_collected'] as num?) ?? 0).toDouble(),
        variance: ((row['variance'] as num?) ?? 0).toDouble(),
      );
    }).toList();
  }

  Future<void> deleteShift(int shiftId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('shift_nozzle_details', where: 'shift_id = ?', whereArgs: [shiftId]);
      await txn.delete('shift_closures', where: 'id = ?', whereArgs: [shiftId]);

      final nozzles = await txn.query('nozzles', columns: ['id', 'title']);
      for (final nozzle in nozzles) {
        final id = nozzle['id'] as int;
        final title = nozzle['title'] as String;
        final remainingDetails = await txn.query(
          'shift_nozzle_details',
          columns: ['current_reading'],
          where: 'nozzle_title = ?',
          whereArgs: [title],
          orderBy: 'shift_id DESC, id DESC',
          limit: 1,
        );
        await txn.update(
          'nozzles',
          {
            'previous_reading':
                remainingDetails.isEmpty ? null : remainingDetails.first['current_reading'],
          },
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    });
  }

  Future<List<ShiftNozzleDetail>> getShiftDetails(int shiftId) async {
    final db = await database;
    final rows = await db.query(
      'shift_nozzle_details',
      where: 'shift_id = ?',
      whereArgs: [shiftId],
      orderBy: 'id ASC',
    );
    return rows.map((row) {
      final rawPrev = row['previous_reading'];
      return ShiftNozzleDetail(
        nozzleTitle: row['nozzle_title'] as String,
        fuelType: row['fuel_type'] as String,
        pricePerLiter: (row['price_per_liter'] as num).toDouble(),
        previousReading: rawPrev == null ? null : (rawPrev as num).toDouble(),
        currentReading: (row['current_reading'] as num).toDouble(),
        tankReturn: (row['tank_return'] as num).toDouble(),
        netLiters: (row['net_liters'] as num).toDouble(),
        amount: (row['amount'] as num).toDouble(),
      );
    }).toList();
  }
}

class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key});

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  int _selectedIndex = 0;
  final _openShiftKey = GlobalKey<_OpenShiftTabState>();
  final _historyKey = GlobalKey<_ShiftsHistoryTabState>();
  final _inventoryKey = GlobalKey<_InventoryTabState>();

  void _notifyShiftClosed() {
    _historyKey.currentState?._reload();
    _inventoryKey.currentState?._loadInventory();
    _openShiftKey.currentState?.startNextShift();
  }

  void _notifyNozzlesUpdated() {
    _openShiftKey.currentState?.reloadNozzles();
    _inventoryKey.currentState?._loadInventory();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      OpenShiftTab(
        key: _openShiftKey,
        onShiftClosed: _notifyShiftClosed,
      ),
      ShiftsHistoryTab(
        key: _historyKey,
      ),
      NozzlesManagerTab(
        onNozzlesUpdated: _notifyNozzlesUpdated,
      ),
      InventoryTab(key: _inventoryKey),
    ];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: IndexedStack(
          index: _selectedIndex,
          children: pages,
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedIndex,
          onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.local_gas_station), label: 'الوردية'),
            NavigationDestination(icon: Icon(Icons.history), label: 'السجل'),
            NavigationDestination(icon: Icon(Icons.tune), label: 'المسدسات'),
            NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'المخزون'),
          ],
        ),
      ),
    );
  }
}

class OpenShiftTab extends StatefulWidget {
  final VoidCallback onShiftClosed;

  const OpenShiftTab({super.key, required this.onShiftClosed});

  @override
  State<OpenShiftTab> createState() => _OpenShiftTabState();
}

class _OpenShiftTabState extends State<OpenShiftTab> {
  List<NozzleRecord> _nozzles = [];
  final Map<int, TextEditingController> _currentControllers = {};
  final Map<int, TextEditingController> _returnControllers = {};
  final TextEditingController _workerController = TextEditingController(text: 'عامل الوردية');
  final TextEditingController _creditController = TextEditingController();
  final TextEditingController _expensesController = TextEditingController();
  final TextEditingController _cashController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  late String _shiftStartedAt;

  @override
  void initState() {
    super.initState();
    _setShiftStartedAt();
    _loadNozzles();
  }

  void _setShiftStartedAt() {
    final now = DateTime.now();
    _shiftStartedAt =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _loadNozzles({bool preserveReadings = true}) async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final nozzles = await StationDatabase.instance.getNozzles(onlyActive: true);
      if (!mounted) return;
      final currentReadings = preserveReadings
          ? {
              for (final entry in _currentControllers.entries) entry.key: entry.value.text,
            }
          : <int, String>{};
      final tankReturns = preserveReadings
          ? {
              for (final entry in _returnControllers.entries) entry.key: entry.value.text,
            }
          : <int, String>{};

      for (final c in _currentControllers.values) {
        c.dispose();
      }
      for (final c in _returnControllers.values) {
        c.dispose();
      }
      _currentControllers.clear();
      _returnControllers.clear();

      for (final nozzle in nozzles) {
        _currentControllers[nozzle.id] = TextEditingController(
          text: currentReadings[nozzle.id] ?? '',
        );
        _returnControllers[nozzle.id] = TextEditingController(
          text: tankReturns[nozzle.id] ?? '',
        );
      }

      setState(() {
        _nozzles = nozzles;
        _loading = false;
      });
    } catch (error) {
      debugPrint('Failed to load nozzles for shift: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'تعذر تحميل المسدسات. تحقق من قاعدة البيانات وحاول مجدداً.';
      });
    }
  }

  void reloadNozzles() {
    _loadNozzles();
  }

  void startNextShift() {
    _setShiftStartedAt();
    _workerController.text = 'عامل الوردية';
    _creditController.clear();
    _expensesController.clear();
    _cashController.clear();
    _loadNozzles(preserveReadings: false);
  }

  @override
  void dispose() {
    for (final c in _currentControllers.values) {
      c.dispose();
    }
    for (final c in _returnControllers.values) {
      c.dispose();
    }
    _workerController.dispose();
    _creditController.dispose();
    _expensesController.dispose();
    _cashController.dispose();
    super.dispose();
  }

  double get _creditSales => double.tryParse(_creditController.text.trim()) ?? 0.0;
  double get _expenses => double.tryParse(_expensesController.text.trim()) ?? 0.0;
  double get _cashCollected => double.tryParse(_cashController.text.trim()) ?? 0.0;

  double _fuelLiters(String fuelType) {
    double sum = 0;
    for (final nozzle in _nozzles.where((n) => n.fuelType == fuelType)) {
      final cur = double.tryParse(_currentControllers[nozzle.id]?.text.trim() ?? '');
      final ret = double.tryParse(_returnControllers[nozzle.id]?.text.trim() ?? '') ?? 0.0;
      if (cur != null && nozzle.previousReading != null && cur >= nozzle.previousReading!) {
        sum += (cur - nozzle.previousReading! - ret).clamp(0.0, double.infinity);
      }
    }
    return sum;
  }

  double get _totalAmount {
    double sum = 0;
    for (final nozzle in _nozzles) {
      final cur = double.tryParse(_currentControllers[nozzle.id]?.text.trim() ?? '');
      final ret = double.tryParse(_returnControllers[nozzle.id]?.text.trim() ?? '') ?? 0.0;
      if (cur != null && nozzle.previousReading != null && cur >= nozzle.previousReading!) {
        final net = (cur - nozzle.previousReading! - ret).clamp(0.0, double.infinity);
        sum += net * nozzle.pricePerLiter;
      }
    }
    return sum;
  }

  double get _expectedCash => (_totalAmount - _creditSales - _expenses).clamp(0.0, double.infinity);
  double get _variance => _cashCollected - _expectedCash;

  String? _amountError(TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null || !value.isFinite) return 'أدخل مبلغاً رقمياً صحيحاً';
    if (value < 0) return 'المبلغ لا يمكن أن يكون سالباً';
    return null;
  }

  String? _currentReadingError(NozzleRecord nozzle, String text) {
    if (text.isEmpty) return null;
    final current = double.tryParse(text);
    if (current == null || !current.isFinite) return 'أدخل قراءة رقمية صحيحة';
    if (current < 0) return 'القراءة لا يمكن أن تكون سالبة';
    if (nozzle.previousReading != null && current < nozzle.previousReading!) {
      return 'أقل من القراءة السابقة';
    }
    return null;
  }

  String? _tankReturnError(
    NozzleRecord nozzle,
    String currentText,
    String returnText,
  ) {
    if (returnText.isEmpty) return null;
    final returned = double.tryParse(returnText);
    if (returned == null || !returned.isFinite) return 'أدخل كمية مرتجع صحيحة';
    if (returned < 0) return 'المرتجع لا يمكن أن يكون سالباً';
    if (returned == 0) return null;
    final previous = nozzle.previousReading;
    if (previous == null) return 'لا يمكن احتساب المرتجع دون قراءة سابقة';
    final current = double.tryParse(currentText);
    if (current == null) return 'أدخل القراءة الحالية أولاً';
    if (current < previous) return 'صحح القراءة الحالية أولاً';
    if (returned > current - previous) return 'أكبر من فرق القراءتين';
    return null;
  }

  bool get _canCloseShift {
    if (_nozzles.isEmpty || _saving) return false;
    if (_amountError(_creditController) != null ||
        _amountError(_expensesController) != null ||
        _amountError(_cashController) != null) {
      return false;
    }
    if (!_totalAmount.isFinite || !_expectedCash.isFinite || !_variance.isFinite) {
      return false;
    }

    for (final nozzle in _nozzles) {
      final currentText = _currentControllers[nozzle.id]?.text.trim() ?? '';
      final currentVal = double.tryParse(currentText);
      if (currentVal == null || !currentVal.isFinite || currentVal < 0) return false;
      if (_currentReadingError(nozzle, currentText) != null) return false;

      final returnText = _returnControllers[nozzle.id]?.text.trim() ?? '';
      final returnVal = returnText.isEmpty ? 0.0 : double.tryParse(returnText);
      if (returnVal == null || returnVal < 0) return false;
      if (_tankReturnError(nozzle, currentText, returnText) != null) return false;
    }
    return true;
  }

  String _formatReading(double? val) {
    if (val == null) return 'غير مسجلة';
    return val % 1 == 0 ? val.toInt().toString() : val.toString();
  }

  Future<void> _confirmAndCloseShift() async {
    if (!_canCloseShift) return;

    final worker = _workerController.text.trim().isEmpty ? 'عامل الوردية' : _workerController.text.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد إغلاق الوردية'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('العامل: $worker'),
            Text('بنزين: ${_fuelLiters('بنزين').toStringAsFixed(2)} لتر'),
            Text('ديزل: ${_fuelLiters('ديزل').toStringAsFixed(2)} لتر'),
            Text('إجمالي المبيعات: ${_totalAmount.toStringAsFixed(2)}'),
            Text('مبيعات آجلة: ${_creditSales.toStringAsFixed(2)}'),
            Text('المصروفات: ${_expenses.toStringAsFixed(2)}'),
            Text('المتوقع تحصيله: ${_expectedCash.toStringAsFixed(2)}'),
            Text('النقد المحصل: ${_cashCollected.toStringAsFixed(2)}'),
            Text(
              'العجز / الزيادة: ${_variance >= 0 ? '+' : ''}${_variance.toStringAsFixed(2)}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: _variance < 0 ? Colors.red : Colors.green.shade800,
              ),
            ),
            if (!_totalAmount.isFinite ||
                !_expectedCash.isFinite ||
                !_variance.isFinite)
              const Text(
                'القيم تتجاوز نطاق الحساب الصحيح',
                style: TextStyle(color: Colors.red),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('اعتماد الإغلاق')),
        ],
      ),
    );

    if (confirmed != true) return;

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
        workerName: worker,
        openedAt: _shiftStartedAt,
        currentReadings: currentReadings,
        tankReturns: tankReturns,
        nozzles: _nozzles,
        creditSales: _creditSales,
        expenses: _expenses,
        cashCollected: _cashCollected,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إغلاق الوردية وحفظ التفاصيل في السجل')),
      );
      widget.onShiftClosed();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حفظ الوردية. تحقق من القيم وحاول مرة أخرى')),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('وردية مفتوحة')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_loadError!),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _loadNozzles,
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                )
              : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Column(
                    children: [
                      TextField(
                        controller: _workerController,
                        decoration: const InputDecoration(
                          labelText: 'اسم عامل الوردية',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('بدأت منذ $_shiftStartedAt', style: Theme.of(context).textTheme.bodySmall),
                          Text(
                            'بنزين: ${_fuelLiters('بنزين').toStringAsFixed(1)} | ديزل: ${_fuelLiters('ديزل').toStringAsFixed(1)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      ..._nozzles.map((nozzle) {
                        final currentCtrl = _currentControllers[nozzle.id]!;
                        final returnCtrl = _returnControllers[nozzle.id]!;
                        final curVal = double.tryParse(currentCtrl.text.trim());
                        final retVal = double.tryParse(returnCtrl.text.trim()) ?? 0.0;
                        final currentError = _currentReadingError(nozzle, currentCtrl.text.trim());
                        final returnError = _tankReturnError(
                          nozzle,
                          currentCtrl.text.trim(),
                          returnCtrl.text.trim(),
                        );

                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      nozzle.title,
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                    ),
                                    Text('${nozzle.fuelType} - ${nozzle.pricePerLiter.toStringAsFixed(2)} للتر'),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('القراءة السابقة'),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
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
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: currentCtrl,
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        decoration: InputDecoration(
                                          labelText: 'القراءة الحالية',
                                          border: const OutlineInputBorder(),
                                          isDense: true,
                                          errorText: currentError,
                                        ),
                                        onChanged: (_) => setState(() {}),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: returnCtrl,
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        decoration: InputDecoration(
                                          labelText: 'مرتجع للخزان',
                                          border: const OutlineInputBorder(),
                                          isDense: true,
                                          errorText: returnError,
                                        ),
                                        onChanged: (_) => setState(() {}),
                                      ),
                                    ),
                                  ],
                                ),
                                if (curVal != null &&
                                    nozzle.previousReading != null &&
                                    currentError == null &&
                                    returnError == null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'الصافي: ${((curVal - nozzle.previousReading! - retVal).clamp(0.0, double.infinity)).toStringAsFixed(2)} لتر',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }),
                      Card(
                        margin: const EdgeInsets.only(bottom: 14),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'تسوية الصندوق والآجل والمصروفات',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _creditController,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: InputDecoration(
                                        labelText: 'مبيعات آجلة',
                                        border: const OutlineInputBorder(),
                                        isDense: true,
                                        errorText: _amountError(_creditController),
                                      ),
                                      onChanged: (_) => setState(() {}),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _expensesController,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: InputDecoration(
                                        labelText: 'المصروفات',
                                        border: const OutlineInputBorder(),
                                        isDense: true,
                                        errorText: _amountError(_expensesController),
                                      ),
                                      onChanged: (_) => setState(() {}),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _cashController,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  labelText: 'النقد المحصل',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                  errorText: _amountError(_cashController),
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                              const SizedBox(height: 8),
                              Text('إجمالي المبيعات: ${_totalAmount.toStringAsFixed(2)}'),
                              Text('المتوقع تحصيله: ${_expectedCash.toStringAsFixed(2)}'),
                              Text(
                                'العجز / الزيادة: ${_variance >= 0 ? '+' : ''}${_variance.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: _variance < 0 ? Colors.red : Colors.green.shade800,
                                ),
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
                    padding: const EdgeInsets.all(14),
                    child: SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton(
                        onPressed: _canCloseShift ? _confirmAndCloseShift : null,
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
    );
  }
}

class ShiftsHistoryTab extends StatefulWidget {
  const ShiftsHistoryTab({super.key});

  @override
  State<ShiftsHistoryTab> createState() => _ShiftsHistoryTabState();
}

class _ShiftsHistoryTabState extends State<ShiftsHistoryTab> {
  late Future<List<ShiftSummary>> _shiftsFuture;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _shiftsFuture = StationDatabase.instance.getShifts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _reload() {
    setState(() {
      _shiftsFuture = StationDatabase.instance.getShifts();
    });
  }

  Future<void> _copyCsv(List<ShiftSummary> shifts) async {
    final buffer = StringBuffer();
    buffer.writeln('id,worker_name,opened_at,closed_at,total_liters,total_amount,credit_sales,expenses,cash_collected,variance');
    for (final s in shifts) {
      buffer.writeln(
        '${s.id},"${s.workerName.replaceAll('"', '""')}","${s.openedAt}","${s.closedAt}",'
        '${s.totalLiters.toStringAsFixed(2)},${s.totalAmount.toStringAsFixed(2)},'
        '${s.creditSales.toStringAsFixed(2)},${s.expenses.toStringAsFixed(2)},'
        '${s.cashCollected.toStringAsFixed(2)},${s.variance.toStringAsFixed(2)}',
      );
    }
    await Clipboard.setData(ClipboardData(text: buffer.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم نسخ سجل الورديات بصيغة CSV إلى الحافظة')),
    );
  }

  Future<void> _copyJson(List<ShiftSummary> shifts) async {
    final json = jsonEncode(
      shifts
          .map(
            (shift) => {
              'id': shift.id,
              'worker_name': shift.workerName,
              'opened_at': shift.openedAt,
              'closed_at': shift.closedAt,
              'total_liters': shift.totalLiters,
              'total_amount': shift.totalAmount,
              'credit_sales': shift.creditSales,
              'expenses': shift.expenses,
              'cash_collected': shift.cashCollected,
              'variance': shift.variance,
            },
          )
          .toList(),
    );
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم نسخ سجل الورديات بصيغة JSON إلى الحافظة')),
    );
  }

  Future<void> _deleteShift(ShiftSummary shift) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف وردية'),
        content: Text('هل تريد حذف وردية #${shift.id} من السجل؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await StationDatabase.instance.deleteShift(shift.id);
      if (!mounted) return;
      _reload();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حذف الوردية')),
      );
    }
  }

  Future<void> _openDetails(ShiftSummary shift) async {
    late final List<ShiftNozzleDetail> details;
    try {
      details = await StationDatabase.instance.getShiftDetails(shift.id);
    } catch (error) {
      debugPrint('Failed to load shift details: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تحميل تفاصيل الوردية')),
      );
      return;
    }
    if (!mounted) return;

    final expectedCash = (shift.totalAmount - shift.creditSales - shift.expenses)
        .clamp(0.0, double.infinity);
    final reportText = StringBuffer()
      ..writeln('تقرير وردية #${shift.id}')
      ..writeln('العامل: ${shift.workerName}')
      ..writeln('الفتح: ${shift.openedAt}')
      ..writeln('الإغلاق: ${shift.closedAt}')
      ..writeln('إجمالي اللترات: ${shift.totalLiters.toStringAsFixed(2)}')
      ..writeln('إجمالي المبيعات: ${shift.totalAmount.toStringAsFixed(2)}')
      ..writeln('مبيعات آجلة: ${shift.creditSales.toStringAsFixed(2)}')
      ..writeln('المصروفات: ${shift.expenses.toStringAsFixed(2)}')
      ..writeln('المتوقع تحصيله: ${expectedCash.toStringAsFixed(2)}')
      ..writeln('النقد المحصل: ${shift.cashCollected.toStringAsFixed(2)}')
      ..writeln('العجز/الزيادة: ${shift.variance >= 0 ? '+' : ''}${shift.variance.toStringAsFixed(2)}')
      ..writeln('--- التفاصيل ---');

    for (final d in details) {
      reportText.writeln(
        '${d.nozzleTitle} (${d.fuelType}): سابقة=${d.previousReading?.toString() ?? 'غير مسجلة'}, '
        'حالية=${d.currentReading}, مرتجع=${d.tankReturn}, صافي=${d.netLiters.toStringAsFixed(2)}, '
        'السعر=${d.pricePerLiter.toStringAsFixed(2)}, المبلغ=${d.amount.toStringAsFixed(2)}',
      );
    }

    showModalBottomSheet(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ListView(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('وردية #${shift.id} - ${shift.workerName}', style: Theme.of(ctx).textTheme.titleMedium),
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: reportText.toString()));
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(content: Text('تم نسخ تقرير الوردية')),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('نسخ'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      dense: true,
                      title: const Text('إجمالي اللترات'),
                      trailing: Text('${shift.totalLiters.toStringAsFixed(2)} لتر'),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text('إجمالي المبيعات'),
                      trailing: Text(shift.totalAmount.toStringAsFixed(2)),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text('مبيعات آجلة'),
                      trailing: Text(shift.creditSales.toStringAsFixed(2)),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text('المصروفات'),
                      trailing: Text(shift.expenses.toStringAsFixed(2)),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text('المتوقع تحصيله'),
                      trailing: Text(expectedCash.toStringAsFixed(2)),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text('النقد المحصل'),
                      trailing: Text(shift.cashCollected.toStringAsFixed(2)),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text('العجز / الزيادة'),
                      trailing: Text(
                        '${shift.variance >= 0 ? '+' : ''}${shift.variance.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: shift.variance < 0 ? Colors.red : Colors.green.shade800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              if (details.isEmpty)
                const ListTile(title: Text('لا توجد تفاصيل مسدسات لهذه الوردية'))
              else
                ...details.map(
                  (d) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${d.nozzleTitle} (${d.fuelType})'),
                    subtitle: Text(
                      'السابقة: ${d.previousReading?.toString() ?? 'غير مسجلة'} | الحالية: ${d.currentReading} | '
                      'مرتجع: ${d.tankReturn} | السعر: ${d.pricePerLiter.toStringAsFixed(2)}',
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('${d.netLiters.toStringAsFixed(1)} لتر'),
                        Text(d.amount.toStringAsFixed(2)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل الورديات'),
        actions: [
          IconButton(onPressed: _reload, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: FutureBuilder<List<ShiftSummary>>(
        future: _shiftsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('تعذر تحميل سجل الورديات'),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            );
          }
          final shifts = snapshot.data ?? [];
          if (shifts.isEmpty) {
            return const Center(child: Text('لا توجد ورديات مغلقة بعد'));
          }
          final query = _searchController.text.trim().toLowerCase();
          final filteredShifts = shifts.where((shift) {
            return query.isEmpty ||
                shift.workerName.toLowerCase().contains(query) ||
                shift.id.toString().contains(query) ||
                shift.openedAt.toLowerCase().contains(query);
          }).toList();
          final filteredLiters = filteredShifts.fold<double>(
            0,
            (total, shift) => total + shift.totalLiters,
          );
          final filteredSales = filteredShifts.fold<double>(
            0,
            (total, shift) => total + shift.totalAmount,
          );
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    labelText: 'بحث باسم العامل أو رقم الوردية أو التاريخ',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.clear),
                          ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Card(
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: ListTile(
                  leading: const Icon(Icons.analytics_outlined),
                  title: Text('الورديات: ${filteredShifts.length}'),
                  subtitle: Text(
                    'اللترات: ${filteredLiters.toStringAsFixed(2)} | المبيعات: ${filteredSales.toStringAsFixed(2)}',
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _copyCsv(shifts),
                    icon: const Icon(Icons.table_view),
                    label: const Text('نسخ السجل كامل (CSV)'),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _copyJson(shifts),
                    icon: const Icon(Icons.data_object),
                    label: const Text('نسخ السجل كامل (JSON)'),
                  ),
                ),
              ),
              Expanded(
                child: filteredShifts.isEmpty
                    ? const Center(child: Text('لا توجد نتائج مطابقة للبحث'))
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: filteredShifts.length,
                        itemBuilder: (context, index) {
                          final s = filteredShifts[index];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              onTap: () => _openDetails(s),
                              title: Text('وردية #${s.id} - ${s.workerName}'),
                              subtitle: Text(
                                'اللترات: ${s.totalLiters.toStringAsFixed(1)} | المبيعات: ${s.totalAmount.toStringAsFixed(2)} | آجل: ${s.creditSales.toStringAsFixed(2)} | مصروفات: ${s.expenses.toStringAsFixed(2)}',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${s.variance >= 0 ? '+' : ''}${s.variance.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: s.variance < 0 ? Colors.red : Colors.green.shade800,
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () => _deleteShift(s),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class InventoryTab extends StatefulWidget {
  const InventoryTab({super.key});

  @override
  State<InventoryTab> createState() => _InventoryTabState();
}

class _InventoryTabState extends State<InventoryTab> {
  List<String> _fuelTypes = [];
  Map<String, double> _balances = {};
  List<StockMovement> _movements = [];
  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadInventory();
  }

  Future<void> _loadInventory() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final nozzles = await StationDatabase.instance.getNozzles();
      final balances = await StationDatabase.instance.getFuelStockBalances();
      final movements = await StationDatabase.instance.getRecentInventoryMovements();
      if (!mounted) return;
      setState(() {
        _fuelTypes = {
          ...nozzles.map((nozzle) => nozzle.fuelType),
          ...balances.keys,
        }.toList()
          ..sort();
        _balances = balances;
        _movements = movements;
        _loading = false;
      });
    } catch (error) {
      debugPrint('Failed to load fuel inventory: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'تعذر تحميل المخزون. تحقق من قاعدة البيانات وحاول مجدداً.';
      });
    }
  }

  Future<void> _showMovementDialog({required bool openingStock}) async {
    if (_fuelTypes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أضف مسدساً ونوع وقود أولاً')),
      );
      return;
    }

    final formKey = GlobalKey<FormState>();
    final supplierController = TextEditingController();
    final invoiceController = TextEditingController();
    final litersController = TextEditingController();
    final costController = TextEditingController();
    var selectedFuel = _fuelTypes.first;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(openingStock ? 'تسجيل الرصيد الافتتاحي' : 'تسجيل شراء وقود'),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value: selectedFuel,
                      decoration: const InputDecoration(labelText: 'نوع الوقود'),
                      items: _fuelTypes
                          .map((fuel) => DropdownMenuItem(value: fuel, child: Text(fuel)))
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => selectedFuel = value);
                        }
                      },
                    ),
                    if (!openingStock) ...[
                      TextFormField(
                        controller: supplierController,
                        decoration: const InputDecoration(labelText: 'المورد'),
                        validator: (value) =>
                            value == null || value.trim().isEmpty ? 'أدخل اسم المورد' : null,
                      ),
                      TextFormField(
                        controller: invoiceController,
                        decoration: const InputDecoration(labelText: 'رقم الفاتورة (اختياري)'),
                      ),
                    ],
                    TextFormField(
                      controller: litersController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'الكمية باللتر'),
                      validator: (value) {
                        final amount = double.tryParse(value?.trim() ?? '');
                        if (amount == null || !amount.isFinite || amount <= 0) {
                          return 'أدخل كمية موجبة وصحيحة';
                        }
                        return null;
                      },
                    ),
                    if (!openingStock)
                      TextFormField(
                        controller: costController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'تكلفة اللتر'),
                        validator: (value) {
                          final cost = double.tryParse(value?.trim() ?? '');
                          if (cost == null || !cost.isFinite || cost < 0) {
                            return 'أدخل تكلفة صحيحة غير سالبة';
                          }
                          final liters = double.tryParse(litersController.text.trim());
                          if (liters != null && !(liters * cost).isFinite) {
                            return 'إجمالي الفاتورة خارج النطاق الصحيح';
                          }
                          return null;
                        },
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState!.validate()) {
                    Navigator.pop(dialogContext, true);
                  }
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true) return;

      final liters = double.parse(litersController.text.trim());
      if (openingStock) {
        await StationDatabase.instance.recordOpeningStock(
          fuelType: selectedFuel,
          liters: liters,
        );
      } else {
        await StationDatabase.instance.addFuelPurchase(
          supplier: supplierController.text,
          invoiceNumber: invoiceController.text,
          fuelType: selectedFuel,
          liters: liters,
          unitCost: double.parse(costController.text.trim()),
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            openingStock ? 'تم تسجيل الرصيد الافتتاحي' : 'تم تسجيل شراء الوقود',
          ),
        ),
      );
      await _loadInventory();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر حفظ الحركة: $error')),
      );
    } finally {
      supplierController.dispose();
      invoiceController.dispose();
      litersController.dispose();
      costController.dispose();
    }
  }

  String _movementTitle(StockMovement movement) {
    switch (movement.movementType) {
      case 'opening':
        return 'رصيد افتتاحي';
      case 'purchase':
        return 'شراء من ${movement.supplier ?? 'مورد'}';
      case 'sale':
        return 'مبيعات وردية';
      default:
        return movement.movementType;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المخزون والمشتريات'),
        actions: [
          IconButton(
            onPressed: _loadInventory,
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_loadError!),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _loadInventory,
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadInventory,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _showMovementDialog(openingStock: false),
                            icon: const Icon(Icons.add_shopping_cart),
                            label: const Text('تسجيل مشتريات'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _showMovementDialog(openingStock: true),
                            icon: const Icon(Icons.playlist_add),
                            label: const Text('رصيد افتتاحي'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text('أرصدة الوقود', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 8),
                      if (_fuelTypes.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('أضف مسدسات وأنواع الوقود من تبويب المسدسات.'),
                          ),
                        ),
                      ..._fuelTypes.map((fuel) {
                        final balance = _balances[fuel] ?? 0;
                        return Card(
                          child: ListTile(
                            leading: Icon(
                              balance < 0 ? Icons.warning_amber_rounded : Icons.local_gas_station,
                              color: balance < 0 ? Colors.red : null,
                            ),
                            title: Text(fuel),
                            subtitle: balance < 0 ? const Text('الرصيد سالب؛ راجع التوريدات والبيع') : null,
                            trailing: Text(
                              '${balance.toStringAsFixed(2)} لتر',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: balance < 0 ? Colors.red : null,
                              ),
                            ),
                          ),
                        );
                      }),
                      const SizedBox(height: 16),
                      Text('آخر حركات المخزون', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 8),
                      if (_movements.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('لا توجد حركات مخزون بعد.'),
                          ),
                        ),
                      ..._movements.map((movement) {
                        final isSale = movement.movementType == 'sale';
                        final signedLiters = movement.liters;
                        return Card(
                          child: ListTile(
                            leading: Icon(
                              isSale ? Icons.point_of_sale : Icons.inventory_2_outlined,
                              color: isSale ? Colors.orange.shade800 : Colors.green.shade700,
                            ),
                            title: Text('${_movementTitle(movement)} - ${movement.fuelType}'),
                            subtitle: Text(
                              '${DateTime.tryParse(movement.createdAt)?.toLocal() ?? movement.createdAt}'
                              '${movement.invoiceNumber?.isNotEmpty == true ? '\nفاتورة: ${movement.invoiceNumber}' : ''}',
                            ),
                            isThreeLine: movement.invoiceNumber?.isNotEmpty == true,
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${signedLiters > 0 ? '+' : ''}${signedLiters.toStringAsFixed(2)} لتر',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                if (movement.amount > 0)
                                  Text(
                                    '${movement.amount.toStringAsFixed(2)}',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
    );
  }
}

class NozzlesManagerTab extends StatefulWidget {
  final VoidCallback onNozzlesUpdated;

  const NozzlesManagerTab({super.key, required this.onNozzlesUpdated});

  @override
  State<NozzlesManagerTab> createState() => _NozzlesManagerTabState();
}

class _NozzlesManagerTabState extends State<NozzlesManagerTab> {
  List<NozzleRecord> _nozzles = [];
  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final list = await StationDatabase.instance.getNozzles(onlyActive: false);
      if (!mounted) return;
      setState(() {
        _nozzles = list;
        _loading = false;
      });
    } catch (error) {
      debugPrint('Failed to load nozzles: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'تعذر تحميل المسدسات. تحقق من قاعدة البيانات وحاول مجدداً.';
      });
    }
  }

  Future<void> _showNozzleDialog({NozzleRecord? existing}) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final priceCtrl = TextEditingController(
      text: existing != null ? existing.pricePerLiter.toString() : '',
    );
    final prevCtrl = TextEditingController(
      text: existing?.previousReading != null ? existing!.previousReading.toString() : '',
    );
    String fuelType = existing?.fuelType ?? 'بنزين';
    bool isActive = existing?.isActive ?? true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'إضافة مسدس' : 'تعديل مسدس'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'اسم المضخة / المسدس'),
              ),
              const SizedBox(height: 10),
              InputDecorator(
                decoration: const InputDecoration(labelText: 'نوع الوقود'),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: fuelType,
                    items: const [
                      DropdownMenuItem(value: 'بنزين', child: Text('بنزين')),
                      DropdownMenuItem(value: 'ديزل', child: Text('ديزل')),
                    ],
                    onChanged: (v) => setDialogState(() => fuelType = v ?? 'بنزين'),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'سعر اللتر'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: prevCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'القراءة السابقة (اختياري)'),
              ),
              if (existing != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('نشط في الوردية'),
                  value: isActive,
                  onChanged: (v) => setDialogState(() => isActive = v),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );

    if (saved != true) return;
    final price = double.tryParse(priceCtrl.text.trim());
    if (titleCtrl.text.trim().isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل اسم المضخة أو المسدس')),
      );
      return;
    }
    if (price == null || !price.isFinite || price <= 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل سعر لتر صحيحاً')),
      );
      return;
    }

    final prevText = prevCtrl.text.trim();
    final prevReading = prevText.isEmpty ? null : double.tryParse(prevText);
    if (prevText.isNotEmpty && prevReading == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل قراءة سابقة صحيحة')),
      );
      return;
    }
    if (prevReading != null && (!prevReading.isFinite || prevReading < 0)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('القراءة السابقة يجب ألا تكون سالبة')),
      );
      return;
    }

    if (existing == null) {
      await StationDatabase.instance.addNozzle(
        title: titleCtrl.text,
        fuelType: fuelType,
        pricePerLiter: price,
        previousReading: prevReading,
      );
    } else {
      await StationDatabase.instance.updateNozzle(
        id: existing.id,
        title: titleCtrl.text,
        fuelType: fuelType,
        pricePerLiter: price,
        isActive: isActive,
        previousReading: prevReading,
      );
    }

    await _load();
    widget.onNozzlesUpdated();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة المسدسات والأسعار')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showNozzleDialog(),
        child: const Icon(Icons.add),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_loadError!),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _nozzles.length,
              itemBuilder: (context, index) {
                final n = _nozzles[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    title: Text(n.title),
                    subtitle: Text(
                      '${n.fuelType} - ${n.pricePerLiter.toStringAsFixed(2)} للتر | السابقة: ${n.previousReading?.toString() ?? 'غير مسجلة'}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(n.isActive ? Icons.check_circle : Icons.pause_circle_outline),
                        IconButton(
                          icon: const Icon(Icons.edit),
                          onPressed: () => _showNozzleDialog(existing: n),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
