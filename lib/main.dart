import 'package:flutter/material.dart';

void main() {
  runApp(const FuelShiftApp());
}

class FuelShiftApp extends StatelessWidget {
  const FuelShiftApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'نظام المحروقات - الوردية',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0F172A),
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: OpenShiftScreen(),
      ),
    );
  }
}

class NozzleReading {
  final String id;
  final String title;
  final String fuelType;
  final double pricePerLiter;
  final double previousReading;
  double? currentReading;
  double returnToTank;

  NozzleReading({
    required this.id,
    required this.title,
    required this.fuelType,
    required this.pricePerLiter,
    required this.previousReading,
    this.currentReading,
    this.returnToTank = 0,
  });

  double get netLiters {
    if (currentReading == null) return 0;
    final diff = currentReading! - previousReading;
    final net = diff - returnToTank;
    return net < 0 ? 0 : net;
  }

  double get totalAmount => netLiters * pricePerLiter;

  bool get isValid {
    if (currentReading == null) return false;
    if (currentReading! < previousReading) return false;
    if (returnToTank < 0) return false;
    return returnToTank <= (currentReading! - previousReading);
  }
}

class OpenShiftScreen extends StatefulWidget {
  const OpenShiftScreen({super.key});

  @override
  State<OpenShiftScreen> createState() => _OpenShiftScreenState();
}

class _OpenShiftScreenState extends State<OpenShiftScreen> {
  final String workerInfo = 'عامل الوردية - منذ 25-12-2026 06:48';

  final List<NozzleReading> nozzles = [
    NozzleReading(
      id: 'p1_n1',
      title: 'مضخة 1 - مسدس 1',
      fuelType: 'بنزين',
      pricePerLiter: 2.50,
      previousReading: 12500,
    ),
    NozzleReading(
      id: 'p1_n2',
      title: 'مضخة 1 - مسدس 2',
      fuelType: 'بنزين',
      pricePerLiter: 2.50,
      previousReading: 8300,
    ),
    NozzleReading(
      id: 'p2_n1',
      title: 'مضخة 2 - مسدس 1',
      fuelType: 'ديزل',
      pricePerLiter: 2.10,
      previousReading: 20100,
    ),
    NozzleReading(
      id: 'p2_n2',
      title: 'مضخة 2 - مسدس 2',
      fuelType: 'ديزل',
      pricePerLiter: 2.10,
      previousReading: 15750,
    ),
  ];

  bool get canCloseShift => nozzles.every((n) => n.isValid);

  double get totalLiters =>
      nozzles.fold(0, (sum, item) => sum + item.netLiters);

  double get totalRevenue =>
      nozzles.fold(0, (sum, item) => sum + item.totalAmount);

  Future<void> _editNumberDialog({
    required String title,
    required String label,
    required double initialValue,
    required ValueChanged<double> onSaved,
  }) async {
    final controller = TextEditingController(
      text: initialValue == 0 ? '' : initialValue.toString(),
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final parsed = double.tryParse(controller.text.trim());
                if (parsed != null) {
                  setState(() => onSaved(parsed));
                }
                Navigator.pop(ctx);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  void _closeShift() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'ملخص إغلاق الوردية',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text('إجمالي اللترات الصافية: ${totalLiters.toStringAsFixed(2)} لتر'),
              const SizedBox(height: 6),
              Text('إجمالي المبيعات: ${totalRevenue.toStringAsFixed(2)}'),
              const SizedBox(height: 16),
              ...nozzles.map(
                (n) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '${n.title}: ${n.netLiters.toStringAsFixed(1)} لتر (${n.totalAmount.toStringAsFixed(2)})',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تم اعتماد إغلاق الوردية محلياً')),
                  );
                },
                child: const Text('تأكيد وترحيل الوردية'),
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
      backgroundColor: const Color(0xFFF3F4F6),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF3F4F6),
        title: const Text(
          'وردية مفتوحة',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: false,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                workerInfo,
                style: const TextStyle(color: Color(0xFF4B5563), fontSize: 14),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              itemCount: nozzles.length,
              itemBuilder: (context, index) {
                final item = nozzles[index];
                return _NozzleCard(
                  item: item,
                  onTapCurrent: () => _editNumberDialog(
                    title: item.title,
                    label: 'القراءة الحالية (يجب أن تكون >= ${item.previousReading})',
                    initialValue: item.currentReading ?? item.previousReading,
                    onSaved: (val) => item.currentReading = val,
                  ),
                  onTapReturn: () => _editNumberDialog(
                    title: item.title,
                    label: 'مرتجع للخزان (لترات)',
                    initialValue: item.returnToTank,
                    onSaved: (val) => item.returnToTank = val,
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: canCloseShift ? _closeShift : null,
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    canCloseShift
                        ? 'إغلاق الوردية (${totalRevenue.toStringAsFixed(2)})'
                        : 'إغلاق الوردية',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NozzleCard extends StatelessWidget {
  final NozzleReading item;
  final VoidCallback onTapCurrent;
  final VoidCallback onTapReturn;

  const _NozzleCard({
    required this.item,
    required this.onTapCurrent,
    required this.onTapReturn,
  });

  @override
  Widget build(BuildContext context) {
    final hasCurrent = item.currentReading != null;
    final errorText = hasCurrent && !item.isValid
        ? 'تحقق من القراءة الحالية أو المرتجع'
        : null;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: errorText != null ? Colors.red : const Color(0xFFE5E7EB),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${item.fuelType} - ${item.pricePerLiter.toStringAsFixed(2)} للتر',
                  style: const TextStyle(color: Color(0xFF4B5563), fontSize: 14),
                ),
                Text(
                  item.title,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    item.previousReading.toStringAsFixed(0),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const Text(
                  'القراءة السابقة',
                  style: TextStyle(color: Color(0xFF374151), fontSize: 15),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onTapReturn,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      item.returnToTank > 0
                          ? 'مرتجع: ${item.returnToTank.toStringAsFixed(0)}'
                          : 'مرتجع للخزان',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onTapCurrent,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      hasCurrent
                          ? 'الحالية: ${item.currentReading!.toStringAsFixed(0)}'
                          : 'القراءة الحالية',
                    ),
                  ),
                ),
              ],
            ),
            if (errorText != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  errorText,
                  style: const TextStyle(color: Colors.red, fontSize: 12),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
