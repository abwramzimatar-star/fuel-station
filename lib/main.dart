Future<void> transferStationCashToMain({
  required Database db,
  required String fromStationId,
  required String toCashboxId,
  required double amount,
  String? note,
}) async {
  if (amount <= 0 || !amount.isFinite) {
    throw ArgumentError('مبلغ الإيداع غير صالح');
  }
  if (fromStationId.trim().isEmpty || toCashboxId.trim().isEmpty) {
    throw ArgumentError('يجب تحديد صندوق المحطة والصندوق المستهدف');
  }

  final now = DateTime.now().toIso8601String();

  await db.transaction((txn) async {
    final fromRows = await txn.query(
      'cashboxes',
      columns: ['id', 'balance', 'station_id'],
      where: 'id = ?',
      whereArgs: [fromStationId],
      limit: 1,
    );
    if (fromRows.isEmpty) {
      throw StateError('صندوق المحطة غير موجود');
    }

    final toRows = await txn.query(
      'cashboxes',
      columns: ['id', 'balance'],
      where: 'id = ?',
      whereArgs: [toCashboxId],
      limit: 1,
    );
    if (toRows.isEmpty) {
      throw StateError('الصندوق المستهدف غير موجود');
    }

    final fromBalance = (fromRows.first['balance'] as num).toDouble();
    final toBalance = (toRows.first['balance'] as num).toDouble();

    if (fromBalance < amount) {
      throw StateError('رصيد صندوق المحطة غير كافٍ');
    }

    final updatedFrom = await txn.update(
      'cashboxes',
      {'balance': fromBalance - amount, 'updated_at': now},
      where: 'id = ? AND balance >= ?',
      whereArgs: [fromStationId, amount],
    );
    if (updatedFrom == 0) {
      throw StateError('تعذر خصم المبلغ من صندوق المحطة');
    }

    await txn.update(
      'cashboxes',
      {'balance': toBalance + amount, 'updated_at': now},
      where: 'id = ?',
      whereArgs: [toCashboxId],
    );

    await txn.insert('cash_movements', {
      'from_cashbox_id': fromStationId,
      'to_cashbox_id': toCashboxId,
      'station_id': fromRows.first['station_id'],
      'amount': amount,
      'type': 'deposit_from_station',
      'note': note ?? 'إيداع من صندوق المحطة',
      'created_at': now,
    });
  });
}
