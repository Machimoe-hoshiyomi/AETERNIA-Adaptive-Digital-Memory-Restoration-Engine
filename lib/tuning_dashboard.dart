// flutter run -d emulator-5554 -t lib/tuning_dashboard.dart
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'core/restoration.dart';
import 'diagnostics/tuning_checks.dart';

const _ink = Color(0xFF173532);
const _muted = Color(0xFF506663);
const _teal = Color(0xFF00695B);
const _paper = Color(0xFFF6F6F0);
const _mint = Color(0xFFD6F3E6);
const _red = Color(0xFFAC332B);
const _hint = TextStyle(color: _muted, fontSize: 13, height: 1.4);
const _heading = TextStyle(color: _ink, fontSize: 18, fontWeight: FontWeight.w700);
const _gap = SizedBox(height: 12);

void main() {
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'AETERNIA v0.4',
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
  int _tab = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: _paper, foregroundColor: _ink,
      title: const Text('AETERNIA v0.4', style: TextStyle(
        letterSpacing: 2, fontSize: 17, fontWeight: FontWeight.w800,
      )),
    ),
    body: SafeArea(
      top: false,
      child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: IndexedStack(index: _tab, children: const [_Checks(), _Photos()]),
      )),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (i) => setState(() => _tab = i),
      backgroundColor: Colors.white, indicatorColor: _mint, height: 68,
      destinations: const [
        NavigationDestination(icon: Icon(Icons.science_outlined), label: 'Kiểm thử'),
        NavigationDestination(icon: Icon(Icons.photo_outlined), label: 'Ảnh cá nhân'),
      ],
    ),
  );
}

Widget _page(List<Widget> children) => ListView(
  primary: false,
  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
  children: children,
);

Widget _chip(String text, bool selected, VoidCallback? tap, {bool? passed}) =>
    ChoiceChip(
      selected: selected, showCheckmark: false,
      selectedColor: _mint, backgroundColor: Colors.white,
      side: BorderSide(color: passed == false ? _red : selected ? _teal : const Color(0xFFD0DAD5)),
      avatar: passed == null ? null : Icon(passed ? Icons.check_circle : Icons.cancel,
          size: 16, color: passed ? _teal : _red),
      label: Text(text, style: TextStyle(fontSize: 13, color: passed == false ? _red : _ink)),
      onSelected: tap == null ? null : (_) => tap(),
    );

class _Checks extends StatefulWidget {
  const _Checks();
  @override
  State<_Checks> createState() => _ChecksState();
}

class _ChecksState extends State<_Checks> {
  Map<String, List<TuningCase>> _groups = {};
  TuningCase? _selected;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _selected = null;
      _groups = {};
    });
    debugPrint('[AETERNIA] Tuning START');
    try {
      final data = await Isolate.run(runTuningChecks);
      if (!mounted) return;
      if (data.isEmpty) throw StateError('Không có mẫu để kiểm thử.');
      final groups = <String, List<TuningCase>>{};
      for (final item in data) {
        (groups[item.group] ??= <TuningCase>[]).add(item);
        debugPrint('[AETERNIA] ${item.group} / ${item.name} '
            '${item.passed ? "OK" : "FAIL"} | MAE=${item.maeBefore} -> ${item.maeAfter}');
      }
      for (final entry in groups.entries) {
        debugPrint('[AETERNIA] ${entry.key} | ${_count(entry.value)}/${entry.value.length}');
      }
      final passed = _count(data);
      debugPrint('[AETERNIA] Tuning ${passed == data.length ? "PASS" : "FAIL"} | $passed/${data.length}');
      setState(() {
        _groups = groups;
        _selected = data.first;
        _busy = false;
      });
    } catch (error, stack) {
      debugPrint('[AETERNIA] Tuning FAIL | $error\n$stack');
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _busy = false;
      });
    }
  }

  int _count(Iterable<TuningCase> cases) => cases.where((s) => s.passed).length;

  @override
  Widget build(BuildContext context) {
    final s = _selected;
    final all = _groups.values.expand((group) => group);
    final passed = _count(all);
    final ok = passed == all.length;
    return _page([
      if (s == null && _error == null) ...[
        const LinearProgressIndicator(color: _teal), _gap,
        const Text('Đang phục chế và đối chiếu các ảnh mẫu…'),
      ] else if (_error != null) ...[
        const Text('Không chạy được bộ kiểm thử', style: _heading), _gap,
        SelectableText(_error!, style: const TextStyle(color: _red)), _gap,
        FilledButton(onPressed: _run, child: const Text('Thử lại')),
      ] else if (s != null) ...[
        Container(
          padding: const EdgeInsets.only(left: 14, right: 4),
          decoration: BoxDecoration(color: ok ? _ink : _red, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Icon(ok ? Icons.check_circle_outline : Icons.error_outline, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(child: Text('$passed/${all.length} kiểm thử đạt',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
            IconButton(onPressed: _run, tooltip: 'Chạy lại kiểm thử',
                icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
          ]),
        ),
        if (!ok) TextButton(
          onPressed: () => setState(() => _selected = all.firstWhere((v) => !v.passed)),
          child: const Text('Xem mẫu chưa đạt đầu tiên', style: TextStyle(color: _red)),
        ),
        _gap,
        Text('${s.group} · ${s.name}', style: _heading),
        const SizedBox(height: 8),
        _SplitView(s.before, s.after, 192 / 128, key: ObjectKey(s)),
        _gap,
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              _metric('MAE trước', s.maeBefore),
              _metric('MAE sau', s.maeAfter, color: s.maeAfter > s.maeBefore ? _red : _teal),
            ]),
            const SizedBox(height: 6),
            const Text('MAE là sai số tuyệt đối trung bình so với ảnh mẫu sạch. '
                'Càng thấp càng tốt.', style: _hint),
          ]),
        ),
        _gap,
        Text(s.passed ? s.note : 'Chưa đạt. ${s.note}',
            style: _hint.copyWith(color: s.passed ? _muted : _red)),
        _gap,
        Text('Mẫu trong nhóm · ${s.group}', style: _heading),
        Wrap(spacing: 6, children: [
          for (final (index, item) in _groups[s.group]!.indexed)
            _chip('${index + 1}', s == item, () => setState(() => _selected = item),
                passed: item.passed),
        ]),
        _gap,
        const Text('Nhóm kiểm thử', style: _heading),
        Wrap(spacing: 6, runSpacing: 2, children: [
          for (final group in _groups.values)
            _chip('${group.first.group}  ${_count(group)}/${group.length}',
                s.group == group.first.group, () => setState(() {
                  _selected = group.firstWhere((v) => !v.passed, orElse: () => group.first);
                }), passed: group.every((v) => v.passed)),
        ]),
      ],
    ]);
  }

  Widget _metric(String label, double value, {Color color = _ink}) => Expanded(
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: _hint),
      Text(value.toStringAsFixed(2), style: _heading.copyWith(fontSize: 22, color: color)),
    ]),
  );
}

class _Photos extends StatefulWidget {
  const _Photos();
  @override
  State<_Photos> createState() => _PhotosState();
}

class _PhotosState extends State<_Photos> {
  static const _limit = 14 * 1024 * 1024;
  static const _levels = {'Nhẹ': 0.55, 'Cân bằng': 1.0, 'Mạnh': 1.35};
  Uint8List? _source;
  RestorationPreview? _preview;
  double _strength = 1.0;
  bool _tone = false;
  bool _busy = false;
  String? _error;

  Future<void> _update({bool pick = false, double? strength, bool? tone}) async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var input = _source;
      if (pick) {
        final file = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 1440, maxHeight: 1440,
          requestFullMetadata: false,
        );
        if (!mounted || file == null) return;
        if (await file.length() > _limit) {
          throw const FormatException('Ảnh vượt quá 14 MiB. Hãy chọn ảnh nhỏ hơn.');
        }
        if (!mounted) return;
        input = await file.readAsBytes();
      }
      if (!mounted || input == null) return;
      final data = input;
      if (data.isEmpty || data.length > _limit) {
        throw const FormatException('Dung lượng ảnh không hợp lệ.');
      }
      final level = strength ?? _strength;
      final recover = tone ?? _tone;
      final result = await restorePreview(data, strength: level, recoverTone: recover);
      if (!mounted) return;
      setState(() {
        _source = data;
        _preview = result;
        _strength = level;
        _tone = recover;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error is FormatException
          ? error.message : 'Không xử lý được ảnh. Hãy thử ảnh JPEG hoặc PNG khác.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clear() {
    setState(() {
      _source = null;
      _preview = null;
      _strength = 1.0;
      _tone = false;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _preview;
    return _page([
      const Text('Xem thử trên ảnh cá nhân', style: _heading),
      const SizedBox(height: 6),
      const Text('Xử lý trên máy, giữ nguyên ảnh gốc. Bản xem thử có cạnh dài '
          'tối đa 1.440 pixel và dung lượng đầu vào tối đa 14 MiB.', style: _hint),
      _gap,
      FilledButton.icon(
        onPressed: _busy ? null : () => _update(pick: true),
        icon: const Icon(Icons.add_photo_alternate_outlined),
        label: Text(p == null ? 'Chọn ảnh từ thư viện' : 'Chọn ảnh khác'),
      ),
      if (_busy) ...[
        _gap, const LinearProgressIndicator(color: _teal),
        const SizedBox(height: 6), const Text('Đang chuẩn bị bản xem thử…', style: _hint),
      ],
      if (_error != null) ...[
        _gap, Text(_error!, style: _hint.copyWith(color: _red)),
      ],
      if (p != null) ...[
        _gap,
        _SplitView(p.before, p.after, p.width / p.height, key: ObjectKey(_source)),
        _gap,
        const Text('Mức khử nhiễu', style: _heading),
        Wrap(spacing: 6, children: [
          for (final level in _levels.entries)
            _chip(level.key, level.value == _strength,
                _busy ? null : () => _update(strength: level.value)),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Phục hồi tông màu'),
          subtitle: const Text('Điều chỉnh độ sáng, tương phản và sắc màu.', style: _hint),
          value: _tone, onChanged: _busy ? null : (v) => _update(tone: v),
        ),
        Text('${p.width} × ${p.height} px  ·  Chỉ số nhiễu ${p.noiseLevel}  ·  '
            '${p.impulses} điểm nhiễu xung đã sửa', style: _hint),
        if (_tone) Text('Độ sáng ×${p.exposureGain.toStringAsFixed(2)}  ·  '
            'Tương phản ×${p.contrastGain.toStringAsFixed(2)}  ·  '
            'Thay đổi kênh đỏ ${(-p.colorShift).toStringAsFixed(1)} mức', style: _hint),
        _gap,
        OutlinedButton.icon(onPressed: _busy ? null : _clear,
            icon: const Icon(Icons.close_rounded), label: const Text('Bỏ ảnh xem thử')),
      ],
    ]);
  }
}

class _SplitView extends StatefulWidget {
  const _SplitView(this.before, this.after, this.ratio, {super.key});
  final Uint8List before;
  final Uint8List after;
  final double ratio;
  @override
  State<_SplitView> createState() => _SplitViewState();
}

class _SplitViewState extends State<_SplitView> {
  double _fraction = 0.5;

  void _move(double v) => setState(() => _fraction = v.clamp(0.0, 1.0).toDouble());

  Widget _image(Uint8List bytes) => Image.memory(
    bytes, fit: BoxFit.fill, filterQuality: FilterQuality.none, excludeFromSemantics: true,
  );

  Widget _label(String title) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(color: const Color(0xD9173532), borderRadius: BorderRadius.circular(8)),
    child: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
  );

  @override
  Widget build(BuildContext context) => Column(children: [
    ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.52),
      child: AspectRatio(
        aspectRatio: widget.ratio,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: LayoutBuilder(builder: (context, bounds) {
            final width = bounds.maxWidth;
            final x = width * _fraction;
            String percent(double v) => 'Ảnh trước chiếm ${(v * 100).round().clamp(0, 100)}%';
            return Semantics(
              label: 'So sánh ảnh trước và sau phục chế',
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
                  _image(widget.after),
                  ClipRect(clipper: _LeftClip(x), child: _image(widget.before)),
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
      ),
    ),
    const SizedBox(height: 6),
    const Text('Kéo vạch dọc để so sánh hai ảnh.', textAlign: TextAlign.center, style: _hint),
  ]);
}

class _LeftClip extends CustomClipper<Rect> {
  const _LeftClip(this.x);
  final double x;
  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, x, size.height);
  @override
  bool shouldReclip(_LeftClip oldClipper) => x != oldClipper.x;
}
