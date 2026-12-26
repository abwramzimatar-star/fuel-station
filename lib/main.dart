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
  final int stationId;
  final String title;
  final String fuelType;
  final double pricePerLiter;
  final double? previousReading;
  final bool isActive;

  const NozzleRecord({
    required this.id,
    required this.stationId,
    required this.title,
    required this.fuelType,
    required this.pricePerLiter,
    this.previousReading,
    this.isActive = true,
  });
}

class ShiftSummary {
  final int id;
  final int stationId;
  final String stationName;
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
    required this.stationId,
    required this.stationName,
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
  final int stationId;
  final String fuelType;
  final String movementType;
  final double liters;
  final double unitCost;
  final double amount;
  final String createdAt;
  final String? supplier;
  final String? invoiceNumber;
  final int? transferId;
  final String? transferFrom;
  final String? transferTo;

  const StockMovement({
    required this.stationId,
    required this.fuelType,
    required this.movementType,
    required this.liters,
    required this.unitCost,
    required this.amount,
    required this.createdAt,
    this.supplier,
    this.invoiceNumber,
    this.transferId,
    this.transferFrom,
    this.transferTo,
  });
}

class StationRecord {
  final int id;
  final String name;

  const StationRecord({required this.id, required this.name});
}

class InventoryTransfer {
  final int id;
  final int sourceStationId;
  final String sourceStation;
  final int destinationStationId;
  final String destinationStation;
  final String fuelType;
  final double liters;
  final double unitCost;
  final String memo;
  final String createdAt;

  const InventoryTransfer({
    required this.id,
    required this.sourceStationId,
    required this.sourceStation,
    required this.destinationStationId,
    required this.destinationStation,
    required this.fuelType,
    required this.liters,
    required this.unitCost,
    required this.memo,
    required this.createdAt,
  });
}

class LedgerAccount {
  final int id;
  final String name;
  final String type;
  final double balance;

  const LedgerAccount({
    required this.id,
    required this.name,
    required this.type,
    required this.balance,
  });
}

class LedgerTransaction {
  final int id;
  final String entryType;
  final double amount;
  final String memo;
  final String createdAt;

  const LedgerTransaction({
    required this.id,
    required this.entryType,
    required this.amount,
    required this.memo,
    required this.createdAt,
  });
}

class ExpenseEntry {
  final String category;
  final double amount;
  final String memo;
  final String createdAt;

  const ExpenseEntry({
    required this.category,
    required this.amount,
    required this.memo,
    required this.createdAt,
  });
}

class CashTransaction {
  final int stationId;
  final String direction;
  final double amount;
  final String sourceType;
  final String memo;
  final String createdAt;

  const CashTransaction({
    required this.stationId,
    required this.direction,
    required this.amount,
    required this.sourceType,
    required this.memo,
    required this.createdAt,
  });
}

class AccountingSummary {
  final double sales;
  final double creditSales;
  final double purchases;
  final double expenses;
  final double receipts;
  final double payments;
  final double receivables;
  final double payables;
  final double cashIn;
  final double cashOut;
  final double cashBalance;

  const AccountingSummary({
    required this.sales,
    required this.creditSales,
    required this.purchases,
    required this.expenses,
    required this.receipts,
    required this.payments,
    required this.receivables,
    required this.payables,
    required this.cashIn,
    required this.cashOut,
    required this.cashBalance,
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
      version: 7,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createStations(db);
        await _createTables(db);
        await _createInventoryTables(db);
        await _createLedgerTables(db);
        await _createCashTables(db);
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
        if (oldVersion < 5) {
          await _createLedgerTables(db);
          await _backfillLedger(db);
        }
        if (oldVersion < 6) {
          await _createCashTables(db);
          await _backfillCash(db);
        }
        if (oldVersion < 7) {
          await _migrateToMultiStation(db);
        }
      },
    );
  }

  Future<void> _createStations(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        created_at TEXT NOT NULL
      )
    ''');
    const names = [
      'محطة البيروك قش',
      'محطة درفات',
      'محطة خطر',
      'محطة نشطون',
    ];
    for (var i = 0; i < names.length; i++) {
      await db.insert(
        'stations',
        {
          'id': i + 1,
          'name': names[i],
          'created_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  Future<void> _migrateToMultiStation(DatabaseExecutor db) async {
    await _createStations(db);
    for (final table in [
      'nozzles',
      'shift_closures',
      'fuel_purchases',
      'expense_entries',
      'cash_transactions',
    ]) {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      if (!columns.any((column) => column['name'] == 'station_id')) {
        await db.execute(
          'ALTER TABLE $table ADD COLUMN station_id INTEGER NOT NULL DEFAULT 1',
        );
      }
    }

    await db.execute('DROP INDEX IF EXISTS idx_inventory_movements_fuel_type');
    await db.execute('ALTER TABLE inventory_movements RENAME TO inventory_movements_v6');
    await _createTransferTables(db);
    await db.execute('''
      CREATE TABLE inventory_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        station_id INTEGER NOT NULL DEFAULT 1,
        fuel_type TEXT NOT NULL,
        movement_type TEXT NOT NULL CHECK (
          movement_type IN ('opening', 'purchase', 'sale', 'transfer_in', 'transfer_out')
        ),
        liters REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        amount REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        purchase_id INTEGER,
        shift_id INTEGER,
        transfer_id INTEGER,
        FOREIGN KEY (purchase_id) REFERENCES fuel_purchases (id) ON DELETE RESTRICT,
        FOREIGN KEY (shift_id) REFERENCES shift_closures (id) ON DELETE CASCADE,
        FOREIGN KEY (transfer_id) REFERENCES inventory_transfers (id) ON DELETE CASCADE,
        UNIQUE (shift_id, station_id, fuel_type, movement_type)
      )
    ''');
    await db.execute('''
      INSERT INTO inventory_movements
        (id, station_id, fuel_type, movement_type, liters, unit_cost, amount, created_at, purchase_id, shift_id)
      SELECT id, 1, fuel_type, movement_type, liters, unit_cost, amount, created_at, purchase_id, shift_id
      FROM inventory_movements_v6
    ''');
    await db.execute('DROP TABLE inventory_movements_v6');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_inventory_movements_station_fuel
      ON inventory_movements (station_id, fuel_type)
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_cash_opening_by_station
      ON cash_transactions (station_id) WHERE source_type = 'opening'
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_cash_transactions_station_date
      ON cash_transactions (station_id, created_at DESC)
    ''');
  }

  Future<void> _createTransferTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS inventory_transfers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source_station_id INTEGER NOT NULL,
        destination_station_id INTEGER NOT NULL,
        memo TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        CHECK (source_station_id != destination_station_id),
        FOREIGN KEY (source_station_id) REFERENCES stations (id),
        FOREIGN KEY (destination_station_id) REFERENCES stations (id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS inventory_transfer_details (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        transfer_id INTEGER NOT NULL,
        fuel_type TEXT NOT NULL,
        liters REAL NOT NULL CHECK (liters > 0),
        unit_cost REAL NOT NULL CHECK (unit_cost >= 0),
        FOREIGN KEY (transfer_id) REFERENCES inventory_transfers (id) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _createInventoryTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS fuel_purchases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        station_id INTEGER NOT NULL DEFAULT 1,
        supplier TEXT NOT NULL,
        invoice_number TEXT NOT NULL DEFAULT '',
        fuel_type TEXT NOT NULL,
        liters REAL NOT NULL CHECK (liters > 0),
        unit_cost REAL NOT NULL CHECK (unit_cost >= 0),
        total_cost REAL NOT NULL CHECK (total_cost >= 0),
        created_at TEXT NOT NULL
      )
    ''');
    await _createTransferTables(db);
    await db.execute('''
      CREATE TABLE IF NOT EXISTS inventory_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        station_id INTEGER NOT NULL DEFAULT 1,
        fuel_type TEXT NOT NULL,
        movement_type TEXT NOT NULL CHECK (
          movement_type IN ('opening', 'purchase', 'sale', 'transfer_in', 'transfer_out')
        ),
        liters REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        amount REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        purchase_id INTEGER,
        shift_id INTEGER,
        transfer_id INTEGER,
        FOREIGN KEY (purchase_id) REFERENCES fuel_purchases (id) ON DELETE RESTRICT,
        FOREIGN KEY (shift_id) REFERENCES shift_closures (id) ON DELETE CASCADE,
        FOREIGN KEY (transfer_id) REFERENCES inventory_transfers (id) ON DELETE CASCADE,
        UNIQUE (shift_id, station_id, fuel_type, movement_type)
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_inventory_movements_station_fuel ON inventory_movements (station_id, fuel_type)',
    );
  }

  Future<void> _createLedgerTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ledger_accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL CHECK (type IN ('customer', 'supplier')),
        created_at TEXT NOT NULL,
        UNIQUE (type, name)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ledger_transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id INTEGER NOT NULL,
        entry_type TEXT NOT NULL CHECK (
          entry_type IN ('opening', 'credit_sale', 'receipt', 'purchase', 'payment')
        ),
        amount REAL NOT NULL CHECK (amount > 0),
        memo TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        shift_id INTEGER,
        purchase_id INTEGER,
        FOREIGN KEY (account_id) REFERENCES ledger_accounts (id) ON DELETE RESTRICT,
        FOREIGN KEY (shift_id) REFERENCES shift_closures (id) ON DELETE CASCADE,
        FOREIGN KEY (purchase_id) REFERENCES fuel_purchases (id) ON DELETE RESTRICT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS expense_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        station_id INTEGER NOT NULL DEFAULT 1,
        category TEXT NOT NULL,
        amount REAL NOT NULL CHECK (amount > 0),
        memo TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        shift_id INTEGER,
        FOREIGN KEY (shift_id) REFERENCES shift_closures (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_ledger_transactions_account ON ledger_transactions (account_id, id DESC)',
    );
  }

  Future<void> _createCashTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cash_transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        station_id INTEGER NOT NULL DEFAULT 1,
        direction TEXT NOT NULL CHECK (direction IN ('in', 'out')),
        amount REAL NOT NULL CHECK (amount > 0),
        source_type TEXT NOT NULL,
        memo TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        shift_id INTEGER,
        ledger_transaction_id INTEGER,
        expense_id INTEGER,
        FOREIGN KEY (shift_id) REFERENCES shift_closures (id) ON DELETE CASCADE,
        FOREIGN KEY (ledger_transaction_id) REFERENCES ledger_transactions (id) ON DELETE CASCADE,
        FOREIGN KEY (expense_id) REFERENCES expense_entries (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_cash_transactions_created_at ON cash_transactions (created_at DESC)',
    );
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_cash_opening_by_station
      ON cash_transactions (station_id) WHERE source_type = 'opening'
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_cash_transactions_station_date
      ON cash_transactions (station_id, created_at DESC)
    ''');
  }

  Future<void> _backfillCash(DatabaseExecutor db) async {
    final shifts = await db.query(
      'shift_closures',
      columns: ['id', 'cash_collected', 'expenses', 'closed_at'],
      orderBy: 'id ASC',
    );
    for (final shift in shifts) {
      final cashCollected = (shift['cash_collected'] as num).toDouble();
      final expenses = (shift['expenses'] as num).toDouble();
      if (cashCollected + expenses > 0) {
        await db.insert('cash_transactions', {
          'direction': 'in',
          'amount': cashCollected + expenses,
          'source_type': 'shift',
          'memo': 'تحصيل نقدي للوردية #${shift['id']}',
          'created_at': shift['closed_at'],
          'shift_id': shift['id'],
        });
      }
      if (expenses > 0) {
        await db.insert('cash_transactions', {
          'direction': 'out',
          'amount': expenses,
          'source_type': 'shift_expense',
          'memo': 'مصروفات الوردية #${shift['id']}',
          'created_at': shift['closed_at'],
          'shift_id': shift['id'],
        });
      }
    }

    final ledgerRows = await db.query(
      'ledger_transactions',
      columns: ['id', 'entry_type', 'amount', 'memo', 'created_at'],
      where: "entry_type IN ('receipt', 'payment')",
      orderBy: 'id ASC',
    );
    for (final row in ledgerRows) {
      final isReceipt = row['entry_type'] == 'receipt';
      await db.insert('cash_transactions', {
        'direction': isReceipt ? 'in' : 'out',
        'amount': row['amount'],
        'source_type': isReceipt ? 'receipt' : 'payment',
        'memo': row['memo'],
        'created_at': row['created_at'],
        'ledger_transaction_id': row['id'],
      });
    }

    final expenseRows = await db.query(
      'expense_entries',
      columns: ['id', 'amount', 'memo', 'created_at'],
      where: 'shift_id IS NULL',
      orderBy: 'id ASC',
    );
    for (final row in expenseRows) {
      await db.insert('cash_transactions', {
        'direction': 'out',
        'amount': row['amount'],
        'source_type': 'expense',
        'memo': row['memo'],
        'created_at': row['created_at'],
        'expense_id': row['id'],
      });
    }
  }

  Future<void> _backfillLedger(DatabaseExecutor db) async {
    final purchases = await db.query('fuel_purchases', orderBy: 'id ASC');
    for (final purchase in purchases) {
      final name = (purchase['supplier'] as String).trim();
      final accountId = await _ensureLedgerAccount(
        db,
        name: name,
        type: 'supplier',
      );
      await db.insert('ledger_transactions', {
        'account_id': accountId,
        'entry_type': 'purchase',
        'amount': purchase['total_cost'],
        'memo': 'فاتورة شراء وقود #${purchase['id']}',
        'created_at': purchase['created_at'],
        'purchase_id': purchase['id'],
      });
    }
    final shifts = await db.query(
      'shift_closures',
      columns: ['id', 'credit_sales', 'closed_at'],
      where: 'credit_sales > 0',
      orderBy: 'id ASC',
    );
    if (shifts.isNotEmpty) {
      final accountId = await _ensureLedgerAccount(
        db,
        name: 'مبيعات آجلة الورديات',
        type: 'customer',
      );
      for (final shift in shifts) {
        await db.insert('ledger_transactions', {
          'account_id': accountId,
          'entry_type': 'credit_sale',
          'amount': shift['credit_sales'],
          'memo': 'مبيعات آجلة للوردية #${shift['id']}',
          'created_at': shift['closed_at'],
          'shift_id': shift['id'],
        });
      }
    }
    for (final shift in await db.query(
      'shift_closures',
      columns: ['id', 'expenses', 'closed_at'],
      where: 'expenses > 0',
      orderBy: 'id ASC',
    )) {
      await db.insert('expense_entries', {
        'category': 'مصروفات الوردية',
        'amount': shift['expenses'],
        'memo': 'مصروفات الوردية #${shift['id']}',
        'created_at': shift['closed_at'],
        'shift_id': shift['id'],
      });
    }
  }

  Future<List<StationRecord>> getStations() async {
    final db = await database;
    final rows = await db.query('stations', orderBy: 'id ASC');
    return rows
        .map(
          (row) => StationRecord(
            id: row['id'] as int,
            name: row['name'] as String,
          ),
        )
        .toList();
  }

  Future<int> _ensureLedgerAccount(
    DatabaseExecutor db, {
    required String name,
    required String type,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty || !{'customer', 'supplier'}.contains(type)) {
      throw ArgumentError('اسم الحساب أو نوعه غير صالح');
    }
    final existing = await db.query(
      'ledger_accounts',
      columns: ['id'],
      where: 'name = ? AND type = ?',
      whereArgs: [cleanName, type],
      limit: 1,
    );
    if (existing.isNotEmpty) return existing.first['id'] as int;
    return db.insert('ledger_accounts', {
      'name': cleanName,
      'type': type,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<int> addLedgerAccount({
    required String name,
    required String type,
    double openingBalance = 0,
  }) async {
    if (name.trim().isEmpty ||
        !{'customer', 'supplier'}.contains(type) ||
        !openingBalance.isFinite ||
        openingBalance < 0) {
      throw ArgumentError('بيانات الحساب أو رصيده الافتتاحي غير صالحة');
    }
    final db = await database;
    return db.transaction((txn) async {
      final existing = await txn.query(
        'ledger_accounts',
        columns: ['id'],
        where: 'name = ? AND type = ?',
        whereArgs: [name.trim(), type],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw StateError('يوجد حساب بهذا الاسم مسبقاً');
      }
      final id = await _ensureLedgerAccount(txn, name: name, type: type);
      if (openingBalance > 0) {
        await txn.insert('ledger_transactions', {
          'account_id': id,
          'entry_type': 'opening',
          'amount': openingBalance,
          'memo': 'رصيد افتتاحي',
          'created_at': DateTime.now().toIso8601String(),
        });
      }
      return id;
    });
  }

  Future<List<LedgerAccount>> getLedgerAccounts({String? type}) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT a.id, a.name, a.type,
        COALESCE(SUM(
          CASE
            WHEN a.type = 'customer' AND t.entry_type IN ('opening', 'credit_sale') THEN t.amount
            WHEN a.type = 'customer' AND t.entry_type = 'receipt' THEN -t.amount
            WHEN a.type = 'supplier' AND t.entry_type IN ('opening', 'purchase') THEN t.amount
            WHEN a.type = 'supplier' AND t.entry_type = 'payment' THEN -t.amount
            ELSE 0
          END
        ), 0) AS balance
      FROM ledger_accounts a
      LEFT JOIN ledger_transactions t ON t.account_id = a.id
      ${type == null ? '' : 'WHERE a.type = ?'}
      GROUP BY a.id
      ORDER BY a.type, a.name COLLATE NOCASE
      ''',
      type == null ? null : [type],
    );
    return rows
        .map(
          (row) => LedgerAccount(
            id: row['id'] as int,
            name: row['name'] as String,
            type: row['type'] as String,
            balance: (row['balance'] as num).toDouble(),
          ),
        )
        .toList();
  }

  Future<List<LedgerTransaction>> getLedgerTransactions(int accountId) async {
    final db = await database;
    final rows = await db.query(
      'ledger_transactions',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'id DESC',
      limit: 100,
    );
    return rows
        .map(
          (row) => LedgerTransaction(
            id: row['id'] as int,
            entryType: row['entry_type'] as String,
            amount: (row['amount'] as num).toDouble(),
            memo: row['memo'] as String,
            createdAt: row['created_at'] as String,
          ),
        )
        .toList();
  }

  Future<void> addLedgerTransaction({
    required int accountId,
    required int stationId,
    required String entryType,
    required double amount,
    required String memo,
  }) async {
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError('المبلغ يجب أن يكون أكبر من صفر');
    }
    final db = await database;
    await db.transaction((txn) async {
      final account = await txn.query(
        'ledger_accounts',
        columns: ['type'],
        where: 'id = ?',
        whereArgs: [accountId],
        limit: 1,
      );
      if (account.isEmpty) throw StateError('الحساب غير موجود');
      final type = account.first['type'] as String;
      final validEntry = type == 'customer'
          ? {'credit_sale', 'receipt'}.contains(entryType)
          : {'purchase', 'payment'}.contains(entryType);
      if (!validEntry) throw ArgumentError('نوع الحركة لا يطابق الحساب');

      if (entryType == 'receipt' || entryType == 'payment') {
        final balanceRows = await txn.rawQuery(
          '''
          SELECT COALESCE(SUM(
            CASE WHEN entry_type IN ('opening', 'credit_sale', 'purchase')
                 THEN amount ELSE -amount END
          ), 0) AS balance
          FROM ledger_transactions WHERE account_id = ?
          ''',
          [accountId],
        );
        final balance = (balanceRows.first['balance'] as num).toDouble();
        if (amount > balance) {
          throw ArgumentError('المبلغ أكبر من الرصيد المستحق');
        }
      }

      final transactionId = await txn.insert('ledger_transactions', {
        'account_id': accountId,
        'entry_type': entryType,
        'amount': amount,
        'memo': memo.trim(),
        'created_at': DateTime.now().toIso8601String(),
      });
      if (entryType == 'receipt' || entryType == 'payment') {
        await txn.insert('cash_transactions', {
          'station_id': stationId,
          'direction': entryType == 'receipt' ? 'in' : 'out',
          'amount': amount,
          'source_type': entryType,
          'memo': memo.trim(),
          'created_at': DateTime.now().toIso8601String(),
          'ledger_transaction_id': transactionId,
        });
      }
    });
  }

  Future<void> addExpense({
    required int stationId,
    required String category,
    required double amount,
    required String memo,
  }) async {
    if (category.trim().isEmpty || !amount.isFinite || amount <= 0) {
      throw ArgumentError('تصنيف المصروف والمبلغ مطلوبان');
    }
    final db = await database;
    await db.transaction((txn) async {
      final createdAt = DateTime.now().toIso8601String();
      final expenseId = await txn.insert('expense_entries', {
        'station_id': stationId,
        'category': category.trim(),
        'amount': amount,
        'memo': memo.trim(),
        'created_at': createdAt,
      });
      await txn.insert('cash_transactions', {
        'station_id': stationId,
        'direction': 'out',
        'amount': amount,
        'source_type': 'expense',
        'memo': memo.trim().isEmpty ? category.trim() : memo.trim(),
        'created_at': createdAt,
        'expense_id': expenseId,
      });
    });
  }

  Future<void> recordOpeningCash({
    required int stationId,
    required double amount,
  }) async {
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError('الرصيد الافتتاحي للصندوق يجب أن يكون أكبر من صفر');
    }
    final db = await database;
    await db.transaction((txn) async {
      final existing = await txn.query(
        'cash_transactions',
        columns: ['id'],
        where: "source_type = 'opening' AND station_id = ?",
        whereArgs: [stationId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw StateError('تم تسجيل رصيد افتتاحي للصندوق مسبقاً');
      }
      await txn.insert('cash_transactions', {
        'station_id': stationId,
        'direction': 'in',
        'amount': amount,
        'source_type': 'opening',
        'memo': 'رصيد افتتاحي للصندوق',
        'created_at': DateTime.now().toIso8601String(),
      });
    });
  }

  Future<List<ExpenseEntry>> getRecentExpenses({int? stationId}) async {
    final db = await database;
    final rows = await db.query(
      'expense_entries',
      where: stationId == null ? null : 'station_id = ?',
      whereArgs: stationId == null ? null : [stationId],
      orderBy: 'id DESC',
      limit: 50,
    );
    return rows
        .map(
          (row) => ExpenseEntry(
            category: row['category'] as String,
            amount: (row['amount'] as num).toDouble(),
            memo: row['memo'] as String,
            createdAt: row['created_at'] as String,
          ),
        )
        .toList();
  }

  Future<List<CashTransaction>> getRecentCashTransactions({
    required int stationId,
  }) async {
    final db = await database;
    final rows = await db.query(
      'cash_transactions',
      where: 'station_id = ?',
      whereArgs: [stationId],
      orderBy: 'id DESC',
      limit: 50,
    );
    return rows
        .map(
          (row) => CashTransaction(
            stationId: row['station_id'] as int,
            direction: row['direction'] as String,
            amount: (row['amount'] as num).toDouble(),
            sourceType: row['source_type'] as String,
            memo: row['memo'] as String,
            createdAt: row['created_at'] as String,
          ),
        )
        .toList();
  }

  Future<AccountingSummary> getAccountingSummary({int? stationId}) async {
    final db = await database;
    final stationFilter = stationId == null ? '' : 'WHERE station_id = ?';
    final stationArgs = stationId == null ? null : [stationId];
    final shiftRows = await db.rawQuery('''
      SELECT COALESCE(SUM(total_amount), 0) AS sales,
             COALESCE(SUM(credit_sales), 0) AS credit_sales,
             0 AS expenses
      FROM shift_closures
      $stationFilter
    ''', stationArgs);
    final expenseRows = await db.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS expenses FROM expense_entries $stationFilter',
      stationArgs,
    );
    final cashRows = await db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN direction = 'in' THEN amount ELSE 0 END), 0) AS cash_in,
        COALESCE(SUM(CASE WHEN direction = 'out' THEN amount ELSE 0 END), 0) AS cash_out,
        COALESCE(SUM(CASE WHEN source_type = 'receipt' THEN amount ELSE 0 END), 0) AS receipts,
        COALESCE(SUM(CASE WHEN source_type = 'payment' THEN amount ELSE 0 END), 0) AS payments
      FROM cash_transactions
      $stationFilter
    ''', stationArgs);
    final purchaseRows = await db.rawQuery(
      'SELECT COALESCE(SUM(total_cost), 0) AS purchases FROM fuel_purchases $stationFilter',
      stationArgs,
    );
    final ledgerRows = await db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN t.entry_type = 'credit_sale' AND t.shift_id IS NULL THEN t.amount ELSE 0 END), 0) AS manual_credit_sales,
        COALESCE(SUM(CASE WHEN a.type = 'customer' AND t.entry_type IN ('opening', 'credit_sale') THEN t.amount
                           WHEN a.type = 'customer' AND t.entry_type = 'receipt' THEN -t.amount ELSE 0 END), 0) AS receivables,
        COALESCE(SUM(CASE WHEN a.type = 'supplier' AND t.entry_type IN ('opening', 'purchase') THEN t.amount
                           WHEN a.type = 'supplier' AND t.entry_type = 'payment' THEN -t.amount ELSE 0 END), 0) AS payables
      FROM ledger_transactions t
      JOIN ledger_accounts a ON a.id = t.account_id
    ''');
    final shifts = shiftRows.first;
    final ledger = ledgerRows.first;
    final cash = cashRows.first;
    final cashIn = (cash['cash_in'] as num).toDouble();
    final cashOut = (cash['cash_out'] as num).toDouble();
    return AccountingSummary(
      sales: (shifts['sales'] as num).toDouble() +
          (ledger['manual_credit_sales'] as num).toDouble(),
      creditSales: (shifts['credit_sales'] as num).toDouble() +
          (ledger['manual_credit_sales'] as num).toDouble(),
      purchases: (purchaseRows.first['purchases'] as num).toDouble(),
      expenses: (expenseRows.first['expenses'] as num).toDouble(),
      receipts: (cash['receipts'] as num).toDouble(),
      payments: (cash['payments'] as num).toDouble(),
      receivables: (ledger['receivables'] as num).toDouble(),
      payables: (ledger['payables'] as num).toDouble(),
      cashIn: cashIn,
      cashOut: cashOut,
      cashBalance: cashIn - cashOut,
    );
  }

  Future<void> _createTables(Database db) async {
    await db.execute('''
      CREATE TABLE nozzles (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        station_id INTEGER NOT NULL DEFAULT 1,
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
        station_id INTEGER NOT NULL DEFAULT 1,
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

  Future<Map<String, double>> getFuelStockBalances({
    required int stationId,
  }) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT fuel_type, SUM(liters) AS balance
      FROM inventory_movements
      WHERE station_id = ?
      GROUP BY fuel_type
    ''', [stationId]);
    return {
      for (final row in rows)
        row['fuel_type'] as String:
            ((row['balance'] as num?) ?? 0).toDouble(),
    };
  }

  Future<List<StockMovement>> getRecentInventoryMovements({
    required int stationId,
  }) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT m.fuel_type, m.movement_type, m.liters, m.unit_cost, m.amount,
             m.created_at, m.station_id, p.supplier, p.invoice_number,
             m.transfer_id, src.name AS transfer_from, dst.name AS transfer_to
      FROM inventory_movements m
      LEFT JOIN fuel_purchases p ON p.id = m.purchase_id
      LEFT JOIN inventory_transfers t ON t.id = m.transfer_id
      LEFT JOIN stations src ON src.id = t.source_station_id
      LEFT JOIN stations dst ON dst.id = t.destination_station_id
      WHERE m.station_id = ?
      ORDER BY m.id DESC
      LIMIT 50
    ''', [stationId]);
    return rows.map((row) {
      return StockMovement(
        stationId: row['station_id'] as int,
        fuelType: row['fuel_type'] as String,
        movementType: row['movement_type'] as String,
        liters: (row['liters'] as num).toDouble(),
        unitCost: (row['unit_cost'] as num).toDouble(),
        amount: (row['amount'] as num).toDouble(),
        createdAt: row['created_at'] as String,
        supplier: row['supplier'] as String?,
        invoiceNumber: row['invoice_number'] as String?,
        transferId: row['transfer_id'] as int?,
        transferFrom: row['transfer_from'] as String?,
        transferTo: row['transfer_to'] as String?,
      );
    }).toList();
  }

  Future<int> createInventoryTransfer({
    required int sourceStationId,
    required int destinationStationId,
    required String fuelType,
    required double liters,
    required String memo,
  }) async {
    if (sourceStationId == destinationStationId ||
        fuelType.trim().isEmpty ||
        !liters.isFinite ||
        liters <= 0) {
      throw ArgumentError('بيانات سند التحويل غير صالحة');
    }
    final db = await database;
    return db.transaction((txn) async {
      final stations = await txn.query(
        'stations',
        columns: ['id'],
        where: 'id IN (?, ?)',
        whereArgs: [sourceStationId, destinationStationId],
      );
      if (stations.length != 2) throw StateError('إحدى المحطتين غير موجودة');
      final stockRows = await txn.rawQuery(
        '''
        SELECT COALESCE(SUM(liters), 0) AS balance
        FROM inventory_movements
        WHERE station_id = ? AND fuel_type = ?
        ''',
        [sourceStationId, fuelType.trim()],
      );
      final balance = (stockRows.first['balance'] as num).toDouble();
      if (liters > balance) {
        throw ArgumentError('كمية التحويل أكبر من مخزون المحطة المرسلة');
      }
      final costRows = await txn.rawQuery(
        '''
        SELECT
          COALESCE(SUM(CASE WHEN liters > 0 THEN liters * unit_cost ELSE 0 END), 0) AS total_cost,
          COALESCE(SUM(CASE WHEN liters > 0 THEN liters ELSE 0 END), 0) AS total_liters
        FROM inventory_movements
        WHERE station_id = ? AND fuel_type = ?
        ''',
        [sourceStationId, fuelType.trim()],
      );
      final totalLiters = (costRows.first['total_liters'] as num).toDouble();
      final totalCost = (costRows.first['total_cost'] as num).toDouble();
      final unitCost = totalLiters == 0 ? 0.0 : totalCost / totalLiters;
      if (!unitCost.isFinite) throw ArgumentError('تعذر احتساب تكلفة الوقود');

      final createdAt = DateTime.now().toIso8601String();
      final transferId = await txn.insert('inventory_transfers', {
        'source_station_id': sourceStationId,
        'destination_station_id': destinationStationId,
        'memo': memo.trim(),
        'created_at': createdAt,
      });
      await txn.insert('inventory_transfer_details', {
        'transfer_id': transferId,
        'fuel_type': fuelType.trim(),
        'liters': liters,
        'unit_cost': unitCost,
      });
      await txn.insert('inventory_movements', {
        'station_id': sourceStationId,
        'fuel_type': fuelType.trim(),
        'movement_type': 'transfer_out',
        'liters': -liters,
        'unit_cost': unitCost,
        'amount': liters * unitCost,
        'created_at': createdAt,
        'transfer_id': transferId,
      });
      await txn.insert('inventory_movements', {
        'station_id': destinationStationId,
        'fuel_type': fuelType.trim(),
        'movement_type': 'transfer_in',
        'liters': liters,
        'unit_cost': unitCost,
        'amount': liters * unitCost,
        'created_at': createdAt,
        'transfer_id': transferId,
      });
      return transferId;
    });
  }

  Future<List<InventoryTransfer>> getRecentInventoryTransfers() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT t.id, t.source_station_id, src.name AS source_station,
             t.destination_station_id, dst.name AS destination_station,
             d.fuel_type, d.liters, d.unit_cost, t.memo, t.created_at
      FROM inventory_transfers t
      JOIN stations src ON src.id = t.source_station_id
      JOIN stations dst ON dst.id = t.destination_station_id
      JOIN inventory_transfer_details d ON d.transfer_id = t.id
      ORDER BY t.id DESC
      LIMIT 50
    ''');
    return rows
        .map(
          (row) => InventoryTransfer(
            id: row['id'] as int,
            sourceStationId: row['source_station_id'] as int,
            sourceStation: row['source_station'] as String,
            destinationStationId: row['destination_station_id'] as int,
            destinationStation: row['destination_station'] as String,
            fuelType: row['fuel_type'] as String,
            liters: (row['liters'] as num).toDouble(),
            unitCost: (row['unit_cost'] as num).toDouble(),
            memo: row['memo'] as String,
            createdAt: row['created_at'] as String,
          ),
        )
        .toList();
  }

  Future<void> addFuelPurchase({
    required int stationId,
    required String supplier,
    required String invoiceNumber,
    required String fuelType,
    required double liters,
    required double unitCost,
    double paidAmount = 0,
  }) async {
    if (supplier.trim().isEmpty || fuelType.trim().isEmpty) {
      throw ArgumentError('يجب إدخال المورد ونوع الوقود');
    }
    final totalCost = liters * unitCost;
    if (!liters.isFinite ||
        liters <= 0 ||
        !unitCost.isFinite ||
        unitCost < 0 ||
        !paidAmount.isFinite ||
        paidAmount < 0 ||
        paidAmount > totalCost ||
        !totalCost.isFinite) {
      throw ArgumentError('كمية الشراء أو سعر اللتر غير صالح');
    }

    final db = await database;
    await db.transaction((txn) async {
      final createdAt = DateTime.now().toIso8601String();
      final purchaseId = await txn.insert('fuel_purchases', {
        'station_id': stationId,
        'supplier': supplier.trim(),
        'invoice_number': invoiceNumber.trim(),
        'fuel_type': fuelType.trim(),
        'liters': liters,
        'unit_cost': unitCost,
        'total_cost': totalCost,
        'created_at': createdAt,
      });
      await txn.insert('inventory_movements', {
        'station_id': stationId,
        'fuel_type': fuelType.trim(),
        'movement_type': 'purchase',
        'liters': liters,
        'unit_cost': unitCost,
        'amount': totalCost,
        'created_at': createdAt,
        'purchase_id': purchaseId,
      });
      final supplierId = await _ensureLedgerAccount(
        txn,
        name: supplier,
        type: 'supplier',
      );
      await txn.insert('ledger_transactions', {
        'account_id': supplierId,
        'entry_type': 'purchase',
        'amount': totalCost,
        'memo': 'فاتورة شراء وقود${invoiceNumber.trim().isEmpty ? '' : ' #${invoiceNumber.trim()}'}',
        'created_at': createdAt,
        'purchase_id': purchaseId,
      });
      if (paidAmount > 0) {
        final paymentId = await txn.insert('ledger_transactions', {
          'account_id': supplierId,
          'entry_type': 'payment',
          'amount': paidAmount,
          'memo': 'دفعة عند تسجيل فاتورة الوقود',
          'created_at': createdAt,
          'purchase_id': purchaseId,
        });
        await txn.insert('cash_transactions', {
          'station_id': stationId,
          'direction': 'out',
          'amount': paidAmount,
          'source_type': 'payment',
          'memo': 'دفعة عند تسجيل فاتورة الوقود',
          'created_at': createdAt,
          'ledger_transaction_id': paymentId,
        });
      }
    });
  }

  Future<void> recordOpeningStock({
    required int stationId,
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
        where: 'fuel_type = ? AND station_id = ?',
        whereArgs: [fuelType.trim(), stationId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw StateError('تم تسجيل حركة لهذا النوع من الوقود مسبقاً');
      }
      await txn.insert('inventory_movements', {
        'station_id': stationId,
        'fuel_type': fuelType.trim(),
        'movement_type': 'opening',
        'liters': liters,
        'created_at': DateTime.now().toIso8601String(),
      });
    });
  }

  Future<List<NozzleRecord>> getNozzles({
    bool onlyActive = false,
    int? stationId,
  }) async {
    final db = await database;
    final filters = <String>[];
    final whereArgs = <Object?>[];
    if (onlyActive) filters.add('is_active = 1');
    if (stationId != null) {
      filters.add('station_id = ?');
      whereArgs.add(stationId);
    }
    final rows = await db.query(
      'nozzles',
      where: filters.isEmpty ? null : filters.join(' AND '),
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: 'id ASC',
    );
    return rows.map((row) {
      final rawPrev = row['previous_reading'];
      return NozzleRecord(
        id: row['id'] as int,
        stationId: row['station_id'] as int,
        title: row['title'] as String,
        fuelType: row['fuel_type'] as String,
        pricePerLiter: (row['price_per_liter'] as num).toDouble(),
        previousReading: rawPrev == null ? null : (rawPrev as num).toDouble(),
        isActive: ((row['is_active'] as int?) ?? 1) == 1,
      );
    }).toList();
  }

  Future<void> addNozzle({
    required int stationId,
    required String title,
    required String fuelType,
    required double pricePerLiter,
    double? previousReading,
  }) async {
    final db = await database;
    await db.insert('nozzles', {
      'station_id': stationId,
      'title': title.trim(),
      'fuel_type': fuelType.trim(),
      'price_per_liter': pricePerLiter,
      'previous_reading': previousReading,
      'is_active': 1,
    });
  }

  Future<void> updateNozzle({
    required int id,
    required int stationId,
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
        'station_id': stationId,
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
    required int stationId,
    required String workerName,
    required String creditCustomerName,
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
      if (creditSales + expenses > totalAmount) {
        throw ArgumentError('الآجل والمصروفات يتجاوزان إجمالي مبيعات الوردية');
      }
      final variance = cashCollected - expectedCash;
      if (!expectedCash.isFinite || !variance.isFinite) {
        throw ArgumentError('تسوية الوردية خارج النطاق الصحيح');
      }

      final shiftId = await txn.insert('shift_closures', {
        'station_id': stationId,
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

      if (creditSales > 0) {
        final accountId = await _ensureLedgerAccount(
          txn,
          name: creditCustomerName.trim().isEmpty
              ? 'مبيعات آجلة الورديات'
              : creditCustomerName,
          type: 'customer',
        );
        await txn.insert('ledger_transactions', {
          'account_id': accountId,
          'entry_type': 'credit_sale',
          'amount': creditSales,
          'memo': 'مبيعات آجلة للوردية #$shiftId',
          'created_at': DateTime.now().toIso8601String(),
          'shift_id': shiftId,
        });
      }

      for (final entry in salesByFuelType.entries) {
        final liters = entry.value[0];
        final amount = entry.value[1];
        if (liters == 0) continue;
        await txn.insert('inventory_movements', {
          'station_id': stationId,
          'fuel_type': entry.key,
          'movement_type': 'sale',
          'liters': -liters,
          'unit_cost': amount / liters,
          'amount': amount,
          'created_at': DateTime.now().toIso8601String(),
          'shift_id': shiftId,
        });
      }

      if (expenses > 0) {
        final expenseId = await txn.insert('expense_entries', {
          'station_id': stationId,
          'category': 'مصروفات الوردية',
          'amount': expenses,
          'memo': 'مصروفات الوردية #$shiftId',
          'created_at': DateTime.now().toIso8601String(),
          'shift_id': shiftId,
        });
        await txn.insert('cash_transactions', {
          'station_id': stationId,
          'direction': 'in',
          'amount': cashCollected + expenses,
          'source_type': 'shift',
          'memo': 'تحصيل نقدي للوردية #$shiftId',
          'created_at': DateTime.now().toIso8601String(),
          'shift_id': shiftId,
        });
        await txn.insert('cash_transactions', {
          'station_id': stationId,
          'direction': 'out',
          'amount': expenses,
          'source_type': 'shift_expense',
          'memo': 'مصروفات الوردية #$shiftId',
          'created_at': DateTime.now().toIso8601String(),
          'shift_id': shiftId,
          'expense_id': expenseId,
        });
      } else if (cashCollected > 0) {
        await txn.insert('cash_transactions', {
          'station_id': stationId,
          'direction': 'in',
          'amount': cashCollected,
          'source_type': 'shift',
          'memo': 'تحصيل نقدي للوردية #$shiftId',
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

  Future<List<ShiftSummary>> getShifts({int? stationId}) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT shifts.*, stations.name AS station_name
      FROM shift_closures shifts
      JOIN stations ON stations.id = shifts.station_id
      ${stationId == null ? '' : 'WHERE shifts.station_id = ?'}
      ORDER BY shifts.id DESC
      ''',
      stationId == null ? null : [stationId],
    );
    return rows.map((row) {
      return ShiftSummary(
        id: row['id'] as int,
        stationId: row['station_id'] as int,
        stationName: row['station_name'] as String,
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
      final shifts = await txn.query(
        'shift_closures',
        columns: ['station_id'],
        where: 'id = ?',
        whereArgs: [shiftId],
      );
      final stationId = shifts.isEmpty ? 1 : shifts.first['station_id'] as int;
      await txn.delete('shift_nozzle_details', where: 'shift_id = ?', whereArgs: [shiftId]);
      await txn.delete('shift_closures', where: 'id = ?', whereArgs: [shiftId]);

      final nozzles = await txn.query(
        'nozzles',
        columns: ['id', 'title'],
        where: 'station_id = ?',
        whereArgs: [stationId],
      );
      for (final nozzle in nozzles) {
        final id = nozzle['id'] as int;
        final title = nozzle['title'] as String;
        final remainingDetails = await txn.query(
          'shift_nozzle_details',
          columns: ['current_reading'],
          where: 'nozzle_title = ? AND shift_id IN '
              '(SELECT id FROM shift_closures WHERE station_id = ?)',
          whereArgs: [title, stationId],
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
  final _accountsKey = GlobalKey<_AccountsTabState>();

  void _notifyShiftClosed() {
    _historyKey.currentState?._reload();
    _inventoryKey.currentState?._loadInventory();
    _accountsKey.currentState?._loadAccounts();
    _openShiftKey.currentState?.startNextShift();
  }

  void _notifyNozzlesUpdated() {
    _openShiftKey.currentState?.reloadNozzles();
    _inventoryKey.currentState?._loadInventory();
  }

  void _notifyShiftDeleted() {
    _openShiftKey.currentState?.reloadNozzles();
    _inventoryKey.currentState?._loadInventory();
    _accountsKey.currentState?._loadAccounts();
  }

  void _notifyAccountingUpdated() {
    _accountsKey.currentState?._loadAccounts();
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
        onShiftDeleted: _notifyShiftDeleted,
      ),
      NozzlesManagerTab(
        onNozzlesUpdated: _notifyNozzlesUpdated,
      ),
      InventoryTab(
        key: _inventoryKey,
        onAccountingUpdated: _notifyAccountingUpdated,
      ),
      AccountsTab(key: _accountsKey),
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
            NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), label: 'الحسابات'),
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
  List<StationRecord> _stations = [];
  int _selectedStationId = 1;
  List<NozzleRecord> _nozzles = [];
  final Map<int, TextEditingController> _currentControllers = {};
  final Map<int, TextEditingController> _returnControllers = {};
  final TextEditingController _workerController = TextEditingController(text: 'عامل الوردية');
  final TextEditingController _creditController = TextEditingController();
  final TextEditingController _creditCustomerController =
      TextEditingController(text: 'مبيعات آجلة الورديات');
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
    _loadStations();
  }

  Future<void> _loadStations() async {
    try {
      final stations = await StationDatabase.instance.getStations();
      if (!mounted) return;
      setState(() {
        _stations = stations;
        if (stations.isNotEmpty &&
            !stations.any((station) => station.id == _selectedStationId)) {
          _selectedStationId = stations.first.id;
        }
      });
      await _loadNozzles();
    } catch (error) {
      debugPrint('Failed to load stations for shift: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'تعذر تحميل المحطات. تحقق من قاعدة البيانات وحاول مجدداً.';
      });
    }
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
      final nozzles = await StationDatabase.instance.getNozzles(
        onlyActive: true,
        stationId: _selectedStationId,
      );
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
    _creditCustomerController.text = 'مبيعات آجلة الورديات';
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
    _creditCustomerController.dispose();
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
    if (_creditSales + _expenses > _totalAmount) return false;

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
        stationId: _selectedStationId,
        workerName: worker,
        creditCustomerName: _creditCustomerController.text,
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
                DropdownButtonFormField<int>(
                  initialValue: _selectedStationId,
                  decoration: const InputDecoration(
                    labelText: 'المحطة',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: _stations
                      .map(
                        (station) => DropdownMenuItem(
                          value: station.id,
                          child: Text(station.name),
                        ),
                      )
                      .toList(),
                  onChanged: (stationId) {
                    if (stationId == null || stationId == _selectedStationId) return;
                    setState(() => _selectedStationId = stationId);
                    _loadNozzles(preserveReadings: false);
                  },
                ),
                const SizedBox(height: 8),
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
                                TextField(
                                  controller: _creditCustomerController,
                                  decoration: const InputDecoration(
                                    labelText: 'حساب العميل للآجل',
                                    helperText: 'يسجل الآجل في كشف هذا العميل',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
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
  final VoidCallback onShiftDeleted;

  const ShiftsHistoryTab({super.key, required this.onShiftDeleted});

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
    buffer.writeln('id,station,worker_name,opened_at,closed_at,total_liters,total_amount,credit_sales,expenses,cash_collected,variance');
    for (final s in shifts) {
      buffer.writeln(
        '${s.id},"${s.stationName.replaceAll('"', '""')}","${s.workerName.replaceAll('"', '""')}","${s.openedAt}","${s.closedAt}",'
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
              'station': shift.stationName,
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
      widget.onShiftDeleted();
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
                shift.stationName.toLowerCase().contains(query) ||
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
                              title: Text('وردية #${s.id} - ${s.stationName} - ${s.workerName}'),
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
  final VoidCallback onAccountingUpdated;

  const InventoryTab({super.key, required this.onAccountingUpdated});

  @override
  State<InventoryTab> createState() => _InventoryTabState();
}

class _InventoryTabState extends State<InventoryTab> {
  List<StationRecord> _stations = [];
  int _selectedStationId = 1;
  List<String> _fuelTypes = [];
  Map<String, double> _balances = {};
  List<StockMovement> _movements = [];
  List<InventoryTransfer> _transfers = [];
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
      final stations = await StationDatabase.instance.getStations();
      if (stations.isNotEmpty &&
          !stations.any((station) => station.id == _selectedStationId)) {
        _selectedStationId = stations.first.id;
      }
      final nozzles = await StationDatabase.instance.getNozzles(
        stationId: _selectedStationId,
      );
      final balances = await StationDatabase.instance.getFuelStockBalances(
        stationId: _selectedStationId,
      );
      final movements = await StationDatabase.instance.getRecentInventoryMovements(
        stationId: _selectedStationId,
      );
      final transfers = await StationDatabase.instance.getRecentInventoryTransfers();
      if (!mounted) return;
      setState(() {
        _stations = stations;
        _fuelTypes = {
          ...nozzles.map((nozzle) => nozzle.fuelType),
          ...balances.keys,
        }.toList()
          ..sort();
        _balances = balances;
        _movements = movements;
        _transfers = transfers;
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

  Future<void> _showTransferDialog() async {
    if (_stations.length < 2 || _fuelTypes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يلزم وجود محطتين ونوع وقود لإصدار سند التحويل')),
      );
      return;
    }
    final formKey = GlobalKey<FormState>();
    final litersController = TextEditingController();
    final memoController = TextEditingController();
    final destinationStations =
        _stations.where((station) => station.id != _selectedStationId).toList();
    var destinationId = destinationStations.first.id;
    var fuelType = _fuelTypes.first;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('سند تحويل مخزني'),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('من المحطة'),
                      subtitle: Text(
                        _stations
                            .firstWhere((station) => station.id == _selectedStationId)
                            .name,
                      ),
                    ),
                    DropdownButtonFormField<int>(
                      initialValue: destinationId,
                      decoration: const InputDecoration(labelText: 'إلى المحطة'),
                      items: destinationStations
                          .map(
                            (station) => DropdownMenuItem(
                              value: station.id,
                              child: Text(station.name),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) setDialogState(() => destinationId = value);
                      },
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: fuelType,
                      decoration: const InputDecoration(labelText: 'نوع الوقود'),
                      items: _fuelTypes
                          .map((fuel) => DropdownMenuItem(value: fuel, child: Text(fuel)))
                          .toList(),
                      onChanged: (value) {
                        if (value != null) setDialogState(() => fuelType = value);
                      },
                    ),
                    Text(
                      'المتاح: ${(_balances[fuelType] ?? 0).toStringAsFixed(2)} لتر',
                    ),
                    TextFormField(
                      controller: litersController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'الكمية باللتر'),
                      validator: (value) {
                        final liters = double.tryParse(value?.trim() ?? '');
                        if (liters == null || !liters.isFinite || liters <= 0) {
                          return 'أدخل كمية موجبة وصحيحة';
                        }
                        if (liters > (_balances[fuelType] ?? 0)) {
                          return 'الكمية أكبر من المخزون المتاح';
                        }
                        return null;
                      },
                    ),
                    TextFormField(
                      controller: memoController,
                      decoration: const InputDecoration(labelText: 'البيان (اختياري)'),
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
              FilledButton.icon(
                onPressed: () {
                  if (formKey.currentState!.validate()) {
                    Navigator.pop(dialogContext, true);
                  }
                },
                icon: const Icon(Icons.send),
                label: const Text('إصدار السند'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true) return;
      final transferId = await StationDatabase.instance.createInventoryTransfer(
        sourceStationId: _selectedStationId,
        destinationStationId: destinationId,
        fuelType: fuelType,
        liters: double.parse(litersController.text.trim()),
        memo: memoController.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم إصدار سند التحويل رقم $transferId')),
      );
      await _loadInventory();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إصدار سند التحويل: $error')),
      );
    } finally {
      litersController.dispose();
      memoController.dispose();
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
    final paidController = TextEditingController(text: '0');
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
                    if (!openingStock)
                      TextFormField(
                        controller: paidController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'المدفوع الآن'),
                        validator: (value) {
                          final paid = double.tryParse(value?.trim() ?? '');
                          final liters = double.tryParse(litersController.text.trim());
                          final cost = double.tryParse(costController.text.trim());
                          if (paid == null || !paid.isFinite || paid < 0) {
                            return 'أدخل مبلغاً صحيحاً غير سالب';
                          }
                          if (liters != null && cost != null && paid > liters * cost) {
                            return 'المدفوع أكبر من إجمالي الفاتورة';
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
          stationId: _selectedStationId,
          fuelType: selectedFuel,
          liters: liters,
        );
      } else {
        await StationDatabase.instance.addFuelPurchase(
          stationId: _selectedStationId,
          supplier: supplierController.text,
          invoiceNumber: invoiceController.text,
          fuelType: selectedFuel,
          liters: liters,
          unitCost: double.parse(costController.text.trim()),
          paidAmount: double.parse(paidController.text.trim()),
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
      if (!openingStock) widget.onAccountingUpdated();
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
      paidController.dispose();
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
      case 'transfer_out':
        return 'تحويل إلى ${movement.transferTo ?? 'محطة أخرى'}';
      case 'transfer_in':
        return 'تحويل من ${movement.transferFrom ?? 'محطة أخرى'}';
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
                      DropdownButtonFormField<int>(
                        initialValue: _selectedStationId,
                        decoration: const InputDecoration(
                          labelText: 'المخزن / المحطة',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: _stations
                            .map(
                              (station) => DropdownMenuItem(
                                value: station.id,
                                child: Text(station.name),
                              ),
                            )
                            .toList(),
                        onChanged: (stationId) {
                          if (stationId == null || stationId == _selectedStationId) return;
                          setState(() => _selectedStationId = stationId);
                          _loadInventory();
                        },
                      ),
                      const SizedBox(height: 10),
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
                          OutlinedButton.icon(
                            onPressed: _showTransferDialog,
                            icon: const Icon(Icons.swap_horiz),
                            label: const Text('سند تحويل مخزني'),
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
                      const SizedBox(height: 16),
                      Text('سندات التحويل', style: Theme.of(context).textTheme.titleLarge),
                      if (_transfers.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('لا توجد سندات تحويل مسجلة.'),
                          ),
                        ),
                      ..._transfers
                          .where(
                            (transfer) =>
                                transfer.sourceStationId == _selectedStationId ||
                                transfer.destinationStationId == _selectedStationId,
                          )
                          .map(
                            (transfer) => Card(
                              child: ListTile(
                                leading: const Icon(Icons.swap_horiz),
                                title: Text(
                                  'سند #${transfer.id} - ${transfer.fuelType}: ${transfer.liters.toStringAsFixed(2)} لتر',
                                ),
                                subtitle: Text(
                                  '${transfer.sourceStation} → ${transfer.destinationStation}'
                                  '${transfer.memo.isEmpty ? '' : '\n${transfer.memo}'}\n${transfer.createdAt}',
                                ),
                                isThreeLine: transfer.memo.isNotEmpty,
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
    );
  }
}

class AccountsTab extends StatefulWidget {
  const AccountsTab({super.key});

  @override
  State<AccountsTab> createState() => _AccountsTabState();
}

class _AccountsTabState extends State<AccountsTab> {
  List<StationRecord> _stations = [];
  int _selectedStationId = 1;
  List<LedgerAccount> _accounts = [];
  List<ExpenseEntry> _expenses = [];
  List<CashTransaction> _cashTransactions = [];
  AccountingSummary? _summary;
  bool _loading = true;
  String? _loadError;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final stations = await StationDatabase.instance.getStations();
      if (stations.isNotEmpty &&
          !stations.any((station) => station.id == _selectedStationId)) {
        _selectedStationId = stations.first.id;
      }
      final accounts = await StationDatabase.instance.getLedgerAccounts(
        type: _filter == 'all' ? null : _filter,
      );
      final summary = await StationDatabase.instance.getAccountingSummary(
        stationId: _selectedStationId,
      );
      final expenses = await StationDatabase.instance.getRecentExpenses(
        stationId: _selectedStationId,
      );
      final cashTransactions =
          await StationDatabase.instance.getRecentCashTransactions(
        stationId: _selectedStationId,
      );
      if (!mounted) return;
      setState(() {
        _stations = stations;
        _accounts = accounts;
        _summary = summary;
        _expenses = expenses;
        _cashTransactions = cashTransactions;
        _loading = false;
      });
    } catch (error) {
      debugPrint('Failed to load accounting ledger: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'تعذر تحميل الحسابات والتقارير. حاول التحديث.';
      });
    }
  }

  Future<void> _addAccount() async {
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController();
    final balanceController = TextEditingController(text: '0');
    var type = 'customer';
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('إضافة حساب عميل أو مورد'),
            content: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'نوع الحساب'),
                    items: const [
                      DropdownMenuItem(value: 'customer', child: Text('عميل - مستحق لنا')),
                      DropdownMenuItem(value: 'supplier', child: Text('مورد - مستحق له')),
                    ],
                    onChanged: (value) {
                      if (value != null) setDialogState(() => type = value);
                    },
                  ),
                  TextFormField(
                    controller: nameController,
                    decoration: const InputDecoration(labelText: 'الاسم'),
                    validator: (value) =>
                        value == null || value.trim().isEmpty ? 'أدخل الاسم' : null,
                  ),
                  TextFormField(
                    controller: balanceController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'الرصيد الافتتاحي المستحق'),
                    validator: (value) {
                      final balance = double.tryParse(value?.trim() ?? '');
                      if (balance == null || !balance.isFinite || balance < 0) {
                        return 'أدخل رصيداً صحيحاً غير سالب';
                      }
                      return null;
                    },
                  ),
                ],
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
      await StationDatabase.instance.addLedgerAccount(
        name: nameController.text,
        type: type,
        openingBalance: double.parse(balanceController.text.trim()),
      );
      await _loadAccounts();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إضافة الحساب: $error')),
      );
    } finally {
      nameController.dispose();
      balanceController.dispose();
    }
  }

  Future<void> _addTransaction(LedgerAccount account) async {
    final formKey = GlobalKey<FormState>();
    final amountController = TextEditingController();
    final memoController = TextEditingController();
    var entryType = account.type == 'customer' ? 'credit_sale' : 'payment';
    final options = account.type == 'customer'
        ? const [
            DropdownMenuItem(value: 'credit_sale', child: Text('بيع آجل - زيادة المديونية')),
            DropdownMenuItem(value: 'receipt', child: Text('تحصيل من العميل')),
          ]
        : const [
            DropdownMenuItem(value: 'payment', child: Text('سداد للمورد')),
          ];
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('حركة حساب: ${account.name}'),
            content: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: entryType,
                    decoration: const InputDecoration(labelText: 'نوع الحركة'),
                    items: options,
                    onChanged: (value) {
                      if (value != null) setDialogState(() => entryType = value);
                    },
                  ),
                  TextFormField(
                    controller: amountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'المبلغ'),
                    validator: (value) {
                      final amount = double.tryParse(value?.trim() ?? '');
                      if (amount == null || !amount.isFinite || amount <= 0) {
                        return 'أدخل مبلغاً أكبر من صفر';
                      }
                      if ((entryType == 'receipt' || entryType == 'payment') &&
                          amount > account.balance) {
                        return 'المبلغ أكبر من الرصيد المستحق';
                      }
                      return null;
                    },
                  ),
                  TextFormField(
                    controller: memoController,
                    decoration: const InputDecoration(labelText: 'البيان (اختياري)'),
                  ),
                ],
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
                child: const Text('حفظ الحركة'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true) return;
      await StationDatabase.instance.addLedgerTransaction(
        accountId: account.id,
        stationId: _selectedStationId,
        entryType: entryType,
        amount: double.parse(amountController.text.trim()),
        memo: memoController.text,
      );
      await _loadAccounts();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر حفظ الحركة: $error')),
      );
    } finally {
      amountController.dispose();
      memoController.dispose();
    }
  }

  Future<void> _addExpense() async {
    final formKey = GlobalKey<FormState>();
    final categoryController = TextEditingController();
    final amountController = TextEditingController();
    final memoController = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تسجيل مصروف'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: categoryController,
                  decoration: const InputDecoration(labelText: 'تصنيف المصروف'),
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? 'أدخل التصنيف' : null,
                ),
                TextFormField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'المبلغ'),
                  validator: (value) {
                    final amount = double.tryParse(value?.trim() ?? '');
                    if (amount == null || !amount.isFinite || amount <= 0) {
                      return 'أدخل مبلغاً أكبر من صفر';
                    }
                    return null;
                  },
                ),
                TextFormField(
                  controller: memoController,
                  decoration: const InputDecoration(labelText: 'البيان (اختياري)'),
                ),
              ],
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
              child: const Text('حفظ المصروف'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await StationDatabase.instance.addExpense(
        stationId: _selectedStationId,
        category: categoryController.text,
        amount: double.parse(amountController.text.trim()),
        memo: memoController.text,
      );
      await _loadAccounts();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تسجيل المصروف: $error')),
      );
    } finally {
      categoryController.dispose();
      amountController.dispose();
      memoController.dispose();
    }
  }

  Future<void> _addOpeningCash() async {
    final formKey = GlobalKey<FormState>();
    final amountController = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('الرصيد الافتتاحي للصندوق'),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'الرصيد النقدي الحالي'),
              validator: (value) {
                final amount = double.tryParse(value?.trim() ?? '');
                if (amount == null || !amount.isFinite || amount <= 0) {
                  return 'أدخل مبلغاً أكبر من صفر';
                }
                return null;
              },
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
      );
      if (confirmed != true) return;
      await StationDatabase.instance.recordOpeningCash(
        stationId: _selectedStationId,
        amount: double.parse(amountController.text.trim()),
      );
      await _loadAccounts();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تسجيل رصيد الصندوق: $error')),
      );
    } finally {
      amountController.dispose();
    }
  }

  String _entryLabel(String entryType) {
    switch (entryType) {
      case 'opening':
        return 'رصيد افتتاحي';
      case 'credit_sale':
        return 'بيع آجل';
      case 'receipt':
        return 'تحصيل';
      case 'purchase':
        return 'فاتورة شراء';
      case 'payment':
        return 'سداد';
      default:
        return entryType;
    }
  }

  String _cashSourceLabel(String sourceType) {
    switch (sourceType) {
      case 'opening':
        return 'رصيد افتتاحي';
      case 'shift':
        return 'تحصيل وردية';
      case 'shift_expense':
        return 'مصروف وردية';
      case 'receipt':
        return 'تحصيل عميل';
      case 'payment':
        return 'سداد مورد';
      case 'expense':
        return 'مصروف';
      default:
        return sourceType;
    }
  }

  Widget _summaryCard(String title, double amount, IconData icon) {
    return SizedBox(
      width: 160,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20),
              const SizedBox(height: 8),
              Text(title, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(amount.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountTile(LedgerAccount account) {
    final isCustomer = account.type == 'customer';
    return Card(
      child: ExpansionTile(
        leading: Icon(isCustomer ? Icons.person_outline : Icons.local_shipping_outlined),
        title: Text(account.name),
        subtitle: Text(isCustomer ? 'عميل' : 'مورد'),
        trailing: Text(
          '${account.balance.toStringAsFixed(2)}',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: account.balance > 0 ? Colors.orange.shade900 : null,
          ),
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OutlinedButton.icon(
                onPressed: () => _addTransaction(account),
                icon: const Icon(Icons.add),
                label: const Text('إضافة حركة'),
              ),
            ),
          ),
          FutureBuilder<List<LedgerTransaction>>(
            future: StationDatabase.instance.getLedgerTransactions(account.id),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const ListTile(title: Text('تعذر تحميل كشف الحساب'));
              }
              if (!snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                );
              }
              final transactions = snapshot.data!;
              if (transactions.isEmpty) {
                return const ListTile(title: Text('لا توجد حركات مسجلة'));
              }
              return Column(
                children: transactions.map((transaction) {
                  final increasesDebt = transaction.entryType == 'opening' ||
                      transaction.entryType == 'credit_sale' ||
                      transaction.entryType == 'purchase';
                  return ListTile(
                    dense: true,
                    title: Text(transaction.memo.isEmpty
                        ? _entryLabel(transaction.entryType)
                        : '${_entryLabel(transaction.entryType)} - ${transaction.memo}'),
                    subtitle: Text(
                      DateTime.tryParse(transaction.createdAt)?.toLocal().toString() ??
                          transaction.createdAt,
                    ),
                    trailing: Text(
                      '${increasesDebt ? '+' : '-'}${transaction.amount.toStringAsFixed(2)}',
                      style: TextStyle(
                        color: increasesDebt ? Colors.orange.shade900 : Colors.green.shade800,
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return Scaffold(
      appBar: AppBar(
        title: const Text('الحسابات والتقارير'),
        actions: [
          IconButton(
            onPressed: _loadAccounts,
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await showModalBottomSheet<void>(
            context: context,
            builder: (context) => SafeArea(
              child: Wrap(
                children: [
                  ListTile(
                    leading: const Icon(Icons.person_add_alt_1),
                    title: const Text('إضافة حساب عميل أو مورد'),
                    onTap: () {
                      Navigator.pop(context);
                      _addAccount();
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.money_off),
                    title: const Text('تسجيل مصروف'),
                    onTap: () {
                      Navigator.pop(context);
                      _addExpense();
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: const Text('تسجيل رصيد افتتاحي للصندوق'),
                    onTap: () {
                      Navigator.pop(context);
                      _addOpeningCash();
                    },
                  ),
                ],
              ),
            ),
          );
        },
        icon: const Icon(Icons.add),
        label: const Text('إضافة'),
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
                        onPressed: _loadAccounts,
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadAccounts,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                    children: [
                      DropdownButtonFormField<int>(
                        initialValue: _selectedStationId,
                        decoration: const InputDecoration(
                          labelText: 'المحطة / الصندوق',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: _stations
                            .map(
                              (station) => DropdownMenuItem(
                                value: station.id,
                                child: Text(station.name),
                              ),
                            )
                            .toList(),
                        onChanged: (stationId) {
                          if (stationId == null || stationId == _selectedStationId) return;
                          setState(() => _selectedStationId = stationId);
                          _loadAccounts();
                        },
                      ),
                      const SizedBox(height: 12),
                      Text('ملخص إجمالي', style: Theme.of(context).textTheme.titleLarge),
                      if (summary != null)
                        Wrap(
                          children: [
                            _summaryCard('المبيعات', summary.sales, Icons.point_of_sale),
                            _summaryCard('الآجل', summary.creditSales, Icons.receipt_long),
                            _summaryCard('المشتريات', summary.purchases, Icons.shopping_cart),
                            _summaryCard('المصروفات', summary.expenses, Icons.money_off),
                            _summaryCard('التحصيلات', summary.receipts, Icons.payments),
                            _summaryCard('مدفوعات الموردين', summary.payments, Icons.outbox),
                            _summaryCard('ذمم العملاء', summary.receivables, Icons.people_outline),
                            _summaryCard('ذمم الموردين', summary.payables, Icons.local_shipping),
                            _summaryCard('داخل الصندوق', summary.cashIn, Icons.south_west),
                            _summaryCard('خارج الصندوق', summary.cashOut, Icons.north_east),
                            _summaryCard('رصيد الصندوق', summary.cashBalance, Icons.account_balance_wallet),
                          ],
                        ),
                      const SizedBox(height: 8),
                      Text('آخر المصروفات', style: Theme.of(context).textTheme.titleLarge),
                      if (_expenses.isEmpty)
                        const ListTile(title: Text('لا توجد مصروفات إضافية مسجلة')),
                      ..._expenses.take(10).map(
                            (expense) => ListTile(
                              leading: const Icon(Icons.money_off),
                              title: Text(expense.category),
                              subtitle: Text(expense.memo.isEmpty
                                  ? expense.createdAt
                                  : expense.memo),
                              trailing: Text(expense.amount.toStringAsFixed(2)),
                            ),
                          ),
                      const SizedBox(height: 8),
                      Text('حركة الصندوق', style: Theme.of(context).textTheme.titleLarge),
                      if (_cashTransactions.isEmpty)
                        const ListTile(title: Text('لا توجد حركات نقدية مسجلة')),
                      ..._cashTransactions.take(20).map(
                            (transaction) => ListTile(
                              leading: Icon(
                                transaction.direction == 'in'
                                    ? Icons.south_west
                                    : Icons.north_east,
                                color: transaction.direction == 'in'
                                    ? Colors.green.shade800
                                    : Colors.red.shade700,
                              ),
                              title: Text(
                                transaction.memo.isEmpty
                                    ? _cashSourceLabel(transaction.sourceType)
                                    : '${_cashSourceLabel(transaction.sourceType)} - ${transaction.memo}',
                              ),
                              subtitle: Text(
                                DateTime.tryParse(transaction.createdAt)?.toLocal().toString() ??
                                    transaction.createdAt,
                              ),
                              trailing: Text(
                                '${transaction.direction == 'in' ? '+' : '-'}${transaction.amount.toStringAsFixed(2)}',
                              ),
                            ),
                          ),
                      const SizedBox(height: 8),
                      Text('دفتر العملاء والموردين', style: Theme.of(context).textTheme.titleLarge),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'all', label: Text('الكل')),
                          ButtonSegment(value: 'customer', label: Text('العملاء')),
                          ButtonSegment(value: 'supplier', label: Text('الموردون')),
                        ],
                        selected: {_filter},
                        onSelectionChanged: (selection) {
                          setState(() => _filter = selection.first);
                          _loadAccounts();
                        },
                      ),
                      if (_accounts.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('لا توجد حسابات في هذا التصنيف. أضف حساباً للبدء.'),
                          ),
                        ),
                      ..._accounts.map(_accountTile),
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
  List<StationRecord> _stations = [];
  int _selectedStationId = 1;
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
      final stations = await StationDatabase.instance.getStations();
      if (stations.isNotEmpty &&
          !stations.any((station) => station.id == _selectedStationId)) {
        _selectedStationId = stations.first.id;
      }
      final list = await StationDatabase.instance.getNozzles(
        onlyActive: false,
        stationId: _selectedStationId,
      );
      if (!mounted) return;
      setState(() {
        _stations = stations;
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
    var stationId = existing?.stationId ?? _selectedStationId;
    bool isActive = existing?.isActive ?? true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'إضافة مسدس' : 'تعديل مسدس'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: stationId,
                decoration: const InputDecoration(labelText: 'المحطة'),
                items: _stations
                    .map(
                      (station) => DropdownMenuItem(
                        value: station.id,
                        child: Text(station.name),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setDialogState(() => stationId = value);
                },
              ),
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
        stationId: stationId,
        title: titleCtrl.text,
        fuelType: fuelType,
        pricePerLiter: price,
        previousReading: prevReading,
      );
    } else {
      await StationDatabase.instance.updateNozzle(
        id: existing.id,
        stationId: stationId,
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
      appBar: AppBar(
        title: const Text('إدارة المسدسات والأسعار'),
        actions: [
          if (_stations.isNotEmpty)
            SizedBox(
              width: 170,
              child: DropdownButton<int>(
                isExpanded: true,
                value: _selectedStationId,
                underline: const SizedBox.shrink(),
                items: _stations
                    .map(
                      (station) => DropdownMenuItem(
                        value: station.id,
                        child: Text(station.name, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (stationId) {
                  if (stationId == null || stationId == _selectedStationId) return;
                  setState(() => _selectedStationId = stationId);
                  _load();
                },
              ),
            ),
        ],
      ),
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
