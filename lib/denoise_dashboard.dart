// flutter run -d emulator-5554 -t lib/denoise_dashboard.dart
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'diagnostics/denoise_checks.dart';

const _ink = Color(0xFF173532);
const _muted = Color(0xFF506663);
const _teal = Color(0xFF00695B);
const _paper = Color(0xFFF6F6F0);
const _mint = Color(0xFFD6F3E6);
const _red = Color(0xFFAC332B);
const _hint = TextStyle(color: _muted, fontSize: 13, height: 1.4);

void main() {
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'AETERNIA · Khử nhiễu',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: _teal),
      scaffoldBackgroundColor: _paper,
    ),
    home: const _Dashboard(),
  ));
}

class _Dashboard extends StatefulWidget {
  const _Dashboard();

  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  List<DenoiseCase>? _results;
  String? _error;
  int _selected = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _results = null;
    });
    debugPrint('[AETERNIA] Denoise START');
    try {
      final data = await Isolate.run(runDenoiseChecks);
      if (!mounted) return;
      if (data.isEmpty) throw StateError('Không có kết quả kiểm thử.');
      final passed = data.where((s) => s.passed).length;
      for (final s in data) {
        debugPrint('[AETERNIA] ${s.name} ${s.passed ? "OK" : "FAIL"} | '
            'MAE=${s.maeBefore} -> ${s.maeAfter} '
            'noise=${s.noiseLevel} impulses=${s.impulses}');
      }
      final status = passed == data.length ? 'PASS' : 'FAIL';
      debugPrint('[AETERNIA] Denoise $status | $passed/${data.length}');
      setState(() {
        _busy = false;
        _results = data;
        _selected = 0;
      });
    } catch (error, stack) {
      debugPrint('[AETERNIA] Denoise FAIL | $error\n$stack');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _results;
    final error = _error;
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
            onPressed: _busy ? null : _run,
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
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              children: [
                const Text('Khử nhiễu ảnh', style: TextStyle(
                  color: _ink, fontSize: 24, fontWeight: FontWeight.w700,
                )),
                const SizedBox(height: 12),
                if (data != null) ..._report(data)
                else if (error != null) ...[
                  const Text('Không chạy được bộ kiểm thử', style: TextStyle(
                    color: _red, fontWeight: FontWeight.bold,
                  )),
                  SelectableText(error),
                  FilledButton(onPressed: _run, child: const Text('Thử lại')),
                ] else ...[
                  const LinearProgressIndicator(color: _teal),
                  const SizedBox(height: 12),
                  const Text('Đang khử nhiễu ảnh mẫu trên thiết bị…'),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _report(List<DenoiseCase> data) {
    final sample = data[_selected];
    final passed = data.where((s) => s.passed).length;
    final ok = passed == data.length;
    return [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: ok ? _ink : _red, borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          Icon(ok ? Icons.check_circle_outline : Icons.error_outline, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(child: Text('$passed/${data.length} kiểm thử đạt',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          const Text('v0.3', style: TextStyle(color: Colors.white)),
        ]),
      ),
      const SizedBox(height: 16),
      Text(sample.name, style: const TextStyle(
        color: _ink, fontSize: 18, fontWeight: FontWeight.bold,
      )),
      const SizedBox(height: 8),
      _SplitView(sample, key: ValueKey(_selected)),
      const SizedBox(height: 6),
      const Text('Kéo vạch dọc để so sánh hai ảnh.', textAlign: TextAlign.center, style: _hint),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _metric('MAE trước', sample.maeBefore.toStringAsFixed(2)),
            _metric('MAE sau', sample.maeAfter.toStringAsFixed(2),
                color: sample.maeAfter > sample.maeBefore ? _red : _teal),
          ]),
          const SizedBox(height: 6),
          const Text('MAE là sai số tuyệt đối trung bình so với ảnh mẫu sạch '
              'do ứng dụng tạo. Càng thấp càng tốt.', style: _hint),
          const Divider(height: 24, color: Color(0xFFE7EDE9)),
          Row(children: [
            _metric('Chỉ số nhiễu đầu vào', '${sample.noiseLevel}'),
            _metric('Điểm nhiễu xung đã sửa', '${sample.impulses}'),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Text(sample.passed ? sample.note : 'Chưa đạt. ${sample.note}',
          style: _hint.copyWith(color: sample.passed ? _muted : _red)),
      const SizedBox(height: 12),
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (var i = 0; i < data.length; i++)
          ChoiceChip(
            selected: i == _selected,
            showCheckmark: false,
            selectedColor: _mint,
            backgroundColor: Colors.white,
            side: BorderSide(color: i == _selected ? _teal : const Color(0xFFD0DAD5)),
            avatar: Icon(data[i].passed ? Icons.check_circle : Icons.cancel,
                size: 16, color: data[i].passed ? _teal : _red),
            label: Text(data[i].name),
            labelStyle: const TextStyle(fontSize: 13, color: _ink),
            onSelected: (_) => setState(() => _selected = i),
          ),
      ]),
    ];
  }

  Widget _metric(String label, String value, {Color color = _ink}) => Expanded(
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: _hint),
      Text(value, style: TextStyle(color: color, fontSize: 21, fontWeight: FontWeight.bold)),
    ]),
  );
}

class _SplitView extends StatefulWidget {
  const _SplitView(this.sample, {super.key});
  final DenoiseCase sample;

  @override
  State<_SplitView> createState() => _SplitViewState();
}

class _SplitViewState extends State<_SplitView> {
  double _fraction = 0.5;

  void _move(double value) => setState(() => _fraction = value.clamp(0.0, 1.0).toDouble());

  Widget _image(Uint8List bytes) => Image.memory(
    bytes, fit: BoxFit.fill, filterQuality: FilterQuality.none, excludeFromSemantics: true,
  );

  Widget _label(String title) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(color: const Color(0xD9173532), borderRadius: BorderRadius.circular(8)),
    child: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
  );

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 192 / 128,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: LayoutBuilder(builder: (context, bounds) {
        final width = bounds.maxWidth;
        final x = width * _fraction;
        String percent(double v) => 'Ảnh trước chiếm ${(v * 100).round().clamp(0, 100)}%';
        return Semantics(
          label: 'So sánh ảnh trước và sau khử nhiễu',
          value: percent(_fraction),
          increasedValue: percent(_fraction + 0.1),
          decreasedValue: percent(_fraction - 0.1),
          onIncrease: () => _move(_fraction + 0.1),
          onDecrease: () => _move(_fraction - 0.1),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (e) => _move(e.localPosition.dx / width),
            onHorizontalDragUpdate: (e) => _move(e.localPosition.dx / width),
            child: Stack(fit: StackFit.expand, children: [
              _image(widget.sample.after),
              ClipRect(clipper: _LeftClip(x), child: _image(widget.sample.before)),
              if (x > 82) Positioned(top: 10, left: 10, child: _label('Trước')),
              if (width - x > 82) Positioned(top: 10, right: 10, child: _label('Sau')),
              Positioned(left: x - 1, top: 0, bottom: 0, width: 2,
                  child: const ColoredBox(color: Colors.white)),
              Positioned(
                left: x - 18, top: bounds.maxHeight / 2 - 18,
                child: const CircleAvatar(
                  radius: 18, backgroundColor: Colors.white,
                  child: Icon(Icons.swap_horiz_rounded, color: _ink),
                ),
              ),
            ]),
          ),
        );
      }),
    ),
  );
}

class _LeftClip extends CustomClipper<Rect> {
  const _LeftClip(this.x);
  final double x;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, x, size.height);

  @override
  bool shouldReclip(_LeftClip oldClipper) => x != oldClipper.x;
}
