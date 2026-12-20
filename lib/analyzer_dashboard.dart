// Chạy riêng: flutter run -d emulator-5554 -t lib/analyzer_dashboard.dart
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import 'core/image_quality_analyzer.dart';

const _ink = Color(0xFF173532);
const _muted = Color(0xFF506663);
const _teal = Color(0xFF00695B);
const _paper = Color(0xFFF6F6F0);
const _mint = Color(0xFFD6F3E6);
const _red = Color(0xFFAC332B);

void main() {
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'AETERNIA · Kiểm tra ảnh',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: _teal),
      scaffoldBackgroundColor: _paper,
    ),
    home: const _Dashboard(),
  ));
}

// Chỉ trả dữ liệu Dart về giao diện. Mat được giải phóng trong analyzer.
class _Sample {
  const _Sample(this.name, this.png, this.stats, this.passed, this.note);
  final String name;
  final Uint8List png;
  final ImageQuality? stats;
  final bool passed;
  final String note;
}

const _width = 160;
const _height = 120;

int _checker(int x, int y) => (x ~/ 16 + y ~/ 16).isEven ? 50 : 190;

int _blurAt(int x, int y) {
  var sum = 0;
  for (var dy = -2; dy <= 2; dy++) {
    for (var dx = -2; dx <= 2; dx++) {
      sum += _checker(
        (x + dx).clamp(0, _width - 1).toInt(),
        (y + dy).clamp(0, _height - 1).toInt(),
      );
    }
  }
  return (sum + 12) ~/ 25;
}

List<_Sample> _runChecks() {
  final results = <_Sample>[];
  void measure(
    String name,
    String note,
    int Function(int, int) gray,
    bool Function(ImageQuality) verify, {
    int warmth = 0,
  }) {
    final image = img.Image(width: _width, height: _height);
    for (var y = 0; y < _height; y++) {
      for (var x = 0; x < _width; x++) {
        final v = gray(x, y);
        image.setPixelRgb(x, y, v + warmth, v, v - warmth);
      }
    }
    final png = img.encodePng(image);
    try {
      final q = analyzeImageSync(png);
      results.add(_Sample(name, png, q, verify(q), note));
    } catch (error) {
      results.add(_Sample(name, png, null, false, error.toString()));
    }
  }

  measure(
    'Ảnh gốc',
    'Mẫu đối chứng gồm các ô xám ở hai mức sáng 50 và 190.',
    _checker,
    (q) => q.width == _width && q.height == _height &&
        q.meanLuma == 120 && q.contrastSpan == 140 &&
        (q.laplacianVariance - 5088.1785).abs() < 0.01 &&
        q.noiseMedian == 0 && q.redMinusBlue == 0,
  );
  measure(
    'Làm mờ',
    'Lọc trung bình 5 × 5 làm mềm đường biên. Phương sai Laplacian '
        'dự kiến giảm còn 170,09 và độ tương phản vẫn là 140.',
    _blurAt,
    (q) => (q.laplacianVariance - 170.0875).abs() < 0.01 &&
        q.contrastSpan == 140,
  );
  final rng = math.Random(42);
  measure(
    'Nhiễu',
    'Nhiễu làm tăng sai phân giữa các điểm ảnh. Nó cũng có thể làm '
        'phương sai Laplacian tăng dù ảnh không rõ hơn.',
    (x, y) => _checker(x, y) + rng.nextInt(41) - 20,
    (q) => q.noiseMedian > 0,
  );
  measure(
    'Phai màu',
    'Hai mức xám xích lại gần nhau. Khoảng tương phản giảm từ 140 '
        'xuống 46, độ sáng trung bình vẫn là 120.',
    (x, y) => 120 + (_checker(x, y) - 120) ~/ 3,
    (q) => q.contrastSpan == 46 && q.meanLuma == 120,
  );
  measure(
    'Thiếu sáng',
    'Mỗi pixel tối đi 40 mức. Độ sáng trung bình giảm từ 120 xuống 80.',
    (x, y) => _checker(x, y) - 40,
    (q) => q.meanLuma == 80 && q.contrastSpan == 140,
  );
  measure(
    'Tông ấm',
    'Tăng kênh đỏ 28 mức, giảm kênh xanh lam 28 mức. Chênh lệch dự kiến là 56.',
    _checker,
    (q) => q.redMinusBlue == 56,
    warmth: 28,
  );
  measure(
    'Đồng màu',
    'Tất cả pixel có mức sáng 128. Độ tương phản, độ biến thiên ở biên '
        'và chỉ số nhiễu đều phải bằng 0.',
    (_, _) => 128,
    (q) => q.meanLuma == 128 && q.contrastSpan == 0 &&
        q.noiseMedian == 0 && q.laplacianVariance == 0,
  );

  final tiny = img.Image(width: 2, height: 2);
  tiny.setPixelRgb(0, 0, 190, 190, 190);
  tiny.setPixelRgb(1, 1, 190, 190, 190);
  final png = img.encodePng(tiny);
  try {
    final q = analyzeImageSync(png);
    results.add(_Sample('2 × 2', png, q, false, 'Ảnh quá nhỏ vẫn được chấp nhận.'));
  } on FormatException {
    results.add(_Sample('2 × 2', png, null, true,
        'Ảnh đã bị từ chối đúng như dự kiến. Phép đo cần ít nhất 3 × 3 pixel.'));
  } catch (error) {
    results.add(_Sample('2 × 2', png, null, false, error.toString()));
  }
  return results;
}

class _Dashboard extends StatefulWidget {
  const _Dashboard();

  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  List<_Sample>? _samples;
  String? _error;
  int _selected = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    debugPrint('[AETERNIA] Analyzer START');
    try {
      final data = await Isolate.run(_runChecks);
      if (!mounted) return;
      final passed = data.where((s) => s.passed).length;
      final firstFailure = data.indexWhere((s) => !s.passed);
      for (final sample in data) {
        final q = sample.stats;
        final detail = q == null
            ? sample.note
            : 'Y=${q.meanLuma} contrast=${q.contrastSpan} '
                'LapVar=${q.laplacianVariance} noise=${q.noiseMedian} '
                'R-B=${q.redMinusBlue}';
        debugPrint('[AETERNIA] ${sample.name} ${sample.passed ? "OK" : "FAIL"} | $detail');
      }
      final status = firstFailure < 0 ? 'PASS' : 'FAIL';
      debugPrint('[AETERNIA] Analyzer $status | $passed/${data.length}');
      setState(() {
        _samples = data;
        _selected = firstFailure < 0 ? 1 : firstFailure;
      });
    } catch (error, trace) {
      debugPrint('[AETERNIA] Analyzer FAIL | $error\n$trace');
      if (mounted) setState(() => _error = error.toString());
    }
  }

  void _rerun() {
    setState(() {
      _samples = null;
      _error = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _samples;
    final error = _error;
    final busy = data == null && error == null;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _paper,
        foregroundColor: _ink,
        title: const Text('AETERNIA', style: TextStyle(
          letterSpacing: 2.8, fontSize: 17, fontWeight: FontWeight.w800,
        )),
        actions: [
          IconButton(
            tooltip: 'Chạy lại kiểm thử',
            onPressed: busy ? null : _rerun,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                const Text('Phân tích chất lượng ảnh', style: TextStyle(
                  color: _ink, fontSize: 24, fontWeight: FontWeight.w700,
                )),
                const SizedBox(height: 12),
                if (busy) ...[
                  const LinearProgressIndicator(color: _teal),
                  const SizedBox(height: 12),
                  const Text('Đang phân tích 8 mẫu trên thiết bị…'),
                ] else if (error != null) ...[
                  const Text('Không chạy được bộ kiểm thử',
                      style: TextStyle(color: _red, fontWeight: FontWeight.bold)),
                  SelectableText(error),
                  FilledButton(onPressed: _rerun, child: const Text('Thử lại')),
                ] else if (data != null) ..._report(data),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _report(List<_Sample> data) {
    final source = data.first;
    final selected = data[_selected];
    final passed = data.where((s) => s.passed).length;
    final allPassed = passed == data.length;
    final reference = source.stats;
    final result = selected.stats;
    return [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: allPassed ? _ink : _red, borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          Icon(allPassed ? Icons.check_circle_outline : Icons.error_outline,
              color: Colors.white),
          const SizedBox(width: 10),
          Expanded(child: Text('$passed/${data.length} kiểm thử đạt',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          const Text('v0.2.1', style: TextStyle(color: Colors.white)),
        ]),
      ),
      const SizedBox(height: 16),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _picture(source, 'Đối chứng')),
        const SizedBox(width: 10),
        Expanded(child: _picture(selected, selected.name)),
      ]),
      const SizedBox(height: 12),
      Text(selected.passed ? selected.note : 'Chưa đạt. ${selected.note}',
          style: TextStyle(color: selected.passed ? _muted : _red, height: 1.4)),
      const SizedBox(height: 12),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (var i = 0; i < data.length; i++)
            ChoiceChip(
              selected: _selected == i,
              showCheckmark: false,
              selectedColor: _mint,
              backgroundColor: Colors.white,
              side: BorderSide(color: _selected == i ? _teal : const Color(0xFFD0DAD5)),
              avatar: Icon(data[i].passed ? Icons.check_circle : Icons.cancel,
                  size: 16, color: data[i].passed ? _teal : _red),
              label: Text(data[i].name),
              labelStyle: const TextStyle(fontSize: 13, color: _ink),
              onSelected: (_) => setState(() => _selected = i),
            ),
        ],
      ),
      const SizedBox(height: 14),
      if (reference != null && result != null)
        _measurements(reference, result, selected.name),
      const SizedBox(height: 12),
      const Text('Ảnh mẫu được tạo trên máy. Chọn một mẫu để đối chiếu với ảnh gốc.',
          style: TextStyle(fontSize: 12, height: 1.4, color: _muted)),
    ];
  }

  Widget _picture(_Sample sample, String caption) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 4 / 3,
          child: ColoredBox(
            color: const Color(0xFFE8EAE5),
            child: Image.memory(
              sample.png,
              semanticLabel: caption,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.none,
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(caption, style: const TextStyle(color: _ink, fontWeight: FontWeight.w700)),
    ],
  );

  Widget _measurements(ImageQuality a, ImageQuality b, String name) {
    String number(double v) => v.toStringAsFixed(2);
    TableRow row(String label, String first, String second, {bool header = false}) {
      return TableRow(children: [
        for (final (i, text) in [label, first, second].indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(text,
              textAlign: i == 0 ? TextAlign.left : TextAlign.right,
              style: TextStyle(
                fontSize: 13,
                color: i == 2 ? _teal : _ink,
                fontWeight: header || i == 2 ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
      ]);
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: const {
          0: FlexColumnWidth(1.6), 1: FlexColumnWidth(), 2: FlexColumnWidth(),
        },
        border: const TableBorder(horizontalInside: BorderSide(color: Color(0xFFE7EDE9))),
        children: [
          row('Chỉ số', 'Gốc', name, header: true),
          row('Độ sáng', number(a.meanLuma), number(b.meanLuma)),
          row('Tương phản', '${a.contrastSpan}', '${b.contrastSpan}'),
          row('Phương sai Lap.', number(a.laplacianVariance), number(b.laplacianVariance)),
          row('Nhiễu', '${a.noiseMedian}', '${b.noiseMedian}'),
          row('Đỏ − xanh lam', number(a.redMinusBlue), number(b.redMinusBlue)),
        ],
      ),
    );
  }
}
