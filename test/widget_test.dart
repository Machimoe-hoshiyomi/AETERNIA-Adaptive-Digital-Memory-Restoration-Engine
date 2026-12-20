import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aeternia/editor.dart';
import 'package:aeternia/restoration_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

// Valid one-pixel PNG keeps picker, media store and model plugins out of UI tests.
Uint8List _sample() => base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _Run {
  Uint8List? input;
  String? ai;
  List<String> recommended = const ['deb', 'sr'];
  final calls = <String>[];
  final sources = <Uint8List>[];
  void Function(String)? lastStage;
  int? detail;
  bool? tone;
  double? strength;
  int? style;
  bool qhd = false;
  Completer<void>? wait;
  late RestorationResult output;
  Future<RestorationResult> restore(
    Uint8List encoded, {
    bool qhd = false,
    int? detail,
    bool? tone,
    double? strength,
    int? style,
    String? ai,
    void Function(String stage)? onStage,
    void Function(int, int, int)? onProgress,
    bool Function()? cancelled,
  }) async {
    input = encoded;
    sources.add(encoded);
    calls.add(ai ?? 'core');
    this.detail = detail;
    this.tone = tone;
    this.strength = strength;
    this.style = style;
    this.qhd = qhd;
    this.ai = ai;
    final steps = <String>[];
    const labels = {'dn': 'Khử nhiễu', 'deb': 'Giảm mờ', 'sr': 'Phóng ảnh'};
    int count = 0;
    if (ai != null) {
      final route = switch (ai) {
        'all' => const ['dn', 'deb', 'sr'],
        'auto' => recommended,
        _ => ai.split('+'),
      };
      lastStage = onStage;
      count = route.length;
      for (final (index, id) in route.indexed) {
        final label = labels[id]!;
        onStage?.call('${index + 1}/${route.length} · $label');
        onProgress?.call(1, 4, 0);
        if (wait != null && index == route.length - 1) await wait!.future;
        if (cancelled?.call() ?? false) throw const RestorationCancelled();
        onProgress?.call(4, 4, 1);
      }
      for (final entry in labels.entries) {
        final state = route.contains(entry.key)
            ? 'Đã áp dụng (1/4 ô giữ gốc)'
            : 'Đã bỏ qua';
        steps.add('${entry.key} · ${entry.value} · $state');
      }
    }
    output = RestorationResult(
      png: _sample(),
      detail: detail ?? 65,
      width: qhd ? 2560 : 1920,
      height: qhd ? 1440 : 1080,
      contentWidth: qhd ? 1920 : 1440,
      contentHeight: qhd ? 1440 : 1080,
      style: style ?? 1,
      tone: tone ?? true,
      strength: strength ?? 1,
      label: 'Nét mềm',
      note: 'Giữ nguyên tông ảnh.',
      elapsedMs: 180,
      coreMs: 180,
      aiMs: 0,
      recommended: recommended,
      steps: steps,
      held: count,
      total: 4 * count,
      rssDeltaBytes: 1048576,
    );
    return output;
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _select(WidgetTester t, String mode) async {
  await _tap(t, find.byKey(const Key('ai-mode')));
  final option = find.byKey(Key('ai-$mode')).last;
  await _tap(t, option);
}

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(360, 820);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'Automatic restoration, press to compare, direct save and fresh settings on a new image',
    (t) async {
      _phone(t);
      final run = _Run(), sample = _sample(), nextPhoto = _sample();
      Uint8List? pick;
      Uint8List? saved, archived;
      await t.pumpWidget(
        MaterialApp(
          home: RestorationEditor(
            initialPhoto: sample,
            restore: run.restore,
            pick: () async => pick,
            save: (v) async {
              saved = v;
            },
            onSaved: (v) async {
              archived = v;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Phục hồi ảnh'), findsOneWidget);
      expect(find.text('AETERNIA I'), findsNothing);
      expect(find.text('Flutter Demo Home Page'), findsNothing);
      expect(run.input, same(sample));
      expect(run.detail, isNull);
      expect(run.ai, isNull);
      expect(find.text('1920 × 1080'), findsOneWidget);
      expect(find.byKey(const Key('detail')), findsOneWidget);
      final hold = await t.startGesture(
        t.getCenter(find.byKey(const Key('compare'))),
      );
      await t.pump(const Duration(milliseconds: 580));
      expect(find.text('Ảnh gốc'), findsOneWidget);
      await hold.up();
      await t.pumpAndSettle();
      expect(find.text('Ảnh gốc'), findsNothing);
      await _tap(t, find.byKey(const Key('save')));
      expect(saved, same(run.output.png));
      expect(archived, same(saved));
      await _tap(t, find.byKey(const Key('ai-tools')));
      await _tap(t, find.text('Chi tiết xử lý'));
      await _tap(t, find.text('Dịu hơn'));
      expect(run.style, 0);
      await _tap(t, find.text('2K'));
      expect(run.qhd, isTrue);
      await _tap(t, find.byKey(const Key('open')));
      expect(run.input, same(sample));
      expect(run.style, 0);
      pick = nextPhoto;
      await _tap(t, find.byKey(const Key('open')));
      expect(run.input, same(nextPhoto));
      expect(run.qhd, isFalse);
      expect(run.style, isNull);
      expect(run.detail, isNull);
      expect(find.byKey(const Key('detail')), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'AI is explicit, uses the source and can be stopped without losing Core',
    (t) async {
      _phone(t);
      final run = _Run(), sample = _sample();
      Uint8List? saved;
      await t.pumpWidget(
        MaterialApp(
          home: RestorationEditor(
            initialPhoto: sample,
            restore: run.restore,
            pick: () async => null,
            save: (v) async {
              saved = v;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      final core = run.output.png;
      run.wait = Completer<void>();
      await _tap(t, find.byKey(const Key('ai-tools')));
      expect(find.text('Gợi ý · Giảm mờ → Phóng ảnh'), findsOneWidget);
      expect(run.calls, ['core']);
      final model = find.byKey(const Key('run-ai'));
      await t.ensureVisible(model);
      await t.pumpAndSettle();
      await t.tap(model);
      await t.pump();
      await t.pump(const Duration(milliseconds: 480));
      await t.pump();
      expect(run.ai, 'auto');
      expect(find.text('2/2 · Phóng ảnh · 1/4 ô'), findsOneWidget);
      expect(run.input, same(sample));
      await t.tap(find.text('Dừng AI'));
      await t.pump();
      run.wait!.complete();
      await t.pumpAndSettle();
      await _tap(t, find.byKey(const Key('save')));
      expect(saved, same(core));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Sequential choices are explicit, repeat from the source, save the latest and undo to Core',
    (t) async {
      _phone(t);
      final run = _Run(), sample = _sample(), nextPhoto = _sample();
      Uint8List? saved;
      await t.pumpWidget(
        MaterialApp(
          home: RestorationEditor(
            initialPhoto: sample,
            restore: run.restore,
            pick: () async => nextPhoto,
            save: (v) async {
              saved = v;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      final core = run.output.png;
      await _tap(t, find.byKey(const Key('ai-tools')));
      await _select(t, 'all');
      expect(run.calls, ['core']);
      expect(find.text('Chạy AI · 3 bước'), findsOneWidget);
      await _tap(t, find.byKey(const Key('run-ai')));
      expect(run.calls, ['core', 'all']);
      final first = run.output.png;
      final previousStage = run.lastStage;
      await _tap(t, find.byKey(const Key('save')));
      expect(saved, same(first));
      await _tap(t, find.byKey(const Key('ai-tools')));
      for (final index in [0, 1, 2]) {
        expect(find.byKey(Key('step-$index')), findsOneWidget);
      }

      await _select(t, 'dn+sr');
      expect(find.text('Chạy AI · 2 bước'), findsOneWidget);
      await _tap(t, find.byKey(const Key('run-ai')));
      expect(run.calls, ['core', 'all', 'dn+sr']);
      previousStage?.call('Old status');
      await t.pumpAndSettle();
      expect(find.textContaining('Old status'), findsNothing);

      expect(run.sources, everyElement(same(sample)));
      await _tap(t, find.byKey(const Key('save')));
      expect(saved, same(run.output.png));
      await _tap(t, find.byKey(const Key('ai-tools')));
      expect(find.text('Giảm mờ · Đã bỏ qua'), findsOneWidget);
      await _tap(t, find.text('Dùng lại ảnh Core'));
      await _tap(t, find.byKey(const Key('save')));
      expect(saved, same(core));
      await _tap(t, find.byKey(const Key('open')));
      expect(run.input, same(nextPhoto));
      expect(run.ai, isNull);
      await _tap(t, find.byKey(const Key('ai-tools')));
      await _tap(t, find.byKey(const Key('run-ai')));
      expect(run.ai, 'auto');
      expect(run.input, same(nextPhoto));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'No AI recommendation preserves Core and single or paired modes are still available',
    (t) async {
      _phone(t);
      final run = _Run()..recommended = const [];
      await t.pumpWidget(
        MaterialApp(
          home: RestorationEditor(
            initialPhoto: _sample(),
            restore: run.restore,
            pick: () async => null,
          ),
        ),
      );
      await t.pumpAndSettle();
      await _tap(t, find.byKey(const Key('ai-tools')));
      expect(find.text('Ảnh này chỉ cần Core'), findsOneWidget);
      await _tap(t, find.byKey(const Key('run-ai')));
      expect(run.calls, ['core']);
      for (final mode in ['dn', 'deb', 'sr', 'dn+deb', 'deb+sr']) {
        if (mode != 'dn') await _tap(t, find.byKey(const Key('ai-tools')));
        await _select(t, mode);
        await _tap(t, find.byKey(const Key('run-ai')));
        expect(run.ai, mode);
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Picker honors 2K preference and archiving follows a successful device save',
    (t) async {
      _phone(t);
      final run = _Run();
      var writes = 0, callbacks = 0;
      await t.pumpWidget(
        MaterialApp(
          home: RestorationEditor(
            initialPhoto: _sample(),
            initialQhd: true,
            isSample: true,
            restore: run.restore,
            pick: () async => _sample(),
            save: (png) async {
              if (++writes == 1) throw StateError('Storage unavailable');
            },
            onSaved: (png) async {
              callbacks++;
              throw StateError('Archive unavailable');
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(run.qhd, isTrue);
      await _tap(t, find.byKey(const Key('ai-tools')));
      await _tap(t, find.text('Chi tiết xử lý'));
      expect(find.text('Ảnh mẫu · Nhà thờ Đức Bà Sài Gòn'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      final ratio = t
          .getSize(find.byKey(const Key('restored-image')))
          .aspectRatio;
      expect(ratio, closeTo(4 / 3, .001));
      await _tap(t, find.byKey(const Key('save')));
      expect(callbacks, 0);
      expect(find.textContaining('Không lưu được ảnh'), findsOneWidget);
      await _tap(t, find.byKey(const Key('save')));
      expect(callbacks, 1);
      expect(
        find.textContaining('Đã lưu PNG vào thư viện máy'),
        findsOneWidget,
      );

      await _tap(t, find.text('Full HD'));
      expect(run.qhd, isFalse);
      await _tap(t, find.byKey(const Key('open')));
      expect(run.qhd, isTrue);
      await _tap(t, find.byKey(const Key('ai-tools')));
      await _tap(t, find.text('Chi tiết xử lý'));
      expect(find.text('Ảnh mẫu · Nhà thờ Đức Bà Sài Gòn'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Basic history, advanced tools, portrait and landscape inspection',
    (t) async {
      _phone(t);
      final run = _Run();
      await t.pumpWidget(
        MaterialApp(
          home: RestorationEditor(
            initialPhoto: _sample(),
            restore: run.restore,
          ),
        ),
      );
      await t.pumpAndSettle();
      await _tap(t, find.byKey(const Key('tone')));
      expect(run.tone, isFalse);
      await _tap(t, find.byTooltip('Hoàn tác'));
      expect(run.tone, isNull);
      await _tap(t, find.byTooltip('Làm lại'));
      expect(run.tone, isFalse);
      await _tap(t, find.byKey(const Key('advanced')));
      expect(find.text('Aeternia Studio'), findsOneWidget);
      expect(find.byKey(const Key('source-image')), findsNothing);
      for (final size in const [
        Size(320, 568),
        Size(844, 390),
        Size(412, 915),
      ]) {
        t.view.physicalSize = size;
        await t.pumpAndSettle();
        await _tap(t, find.text('Ánh sáng'));
        await _tap(t, find.byKey(const Key('tool-shadows')));
        await _tap(t, find.text('Hình học'));
        expect(find.byKey(const Key('tool-zoom')), findsOneWidget);
        await _tap(t, find.byTooltip('Phóng to ảnh'));
        expect(find.text('2×'), findsOneWidget);
        await _tap(t, find.byTooltip('Thu nhỏ ảnh'));
        expect(t.takeException(), isNull);
      }
    },
  );
}
