// AETERNIA Core v0.2 — flutter run -d emulator-5554 -t lib/analyzer_smoke.dart
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint, debugPrintStack;
import 'package:flutter/widgets.dart' show WidgetsBinding, WidgetsFlutterBinding;
import 'package:image/image.dart' as img;

import 'core/image_quality_analyzer.dart';
import 'main.dart' as app;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  app.main();
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    debugPrint('[AETERNIA] Analyzer START');
    try {
      final lines = await Isolate.run(_runSuite);
      for (final line in lines) {
        debugPrint('[AETERNIA] $line');
      }
    } catch (error, stack) {
      debugPrint('[AETERNIA] Analyzer FAIL | $error');
      debugPrintStack(stackTrace: stack);
    }
  });
}

const _width = 160;
const _height = 120;

int _checker(int x, int y) => (x ~/ 16 + y ~/ 16).isEven ? 50 : 190;

// Tạo ảnh đối chứng độc lập với thuật toán dùng để đo độ nét.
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

List<String> _runSuite() {
  final lines = <String>[];
  var passed = 0;

  void check(bool ok, String name) {
    if (!ok) throw StateError('$name | ${lines.join('\n')}');
    passed++;
  }

  ImageQuality measure(
    String name,
    int Function(int, int) value, {
    int warmth = 0,
  }) {
    final image = img.Image(width: _width, height: _height);
    for (var y = 0; y < _height; y++) {
      for (var x = 0; x < _width; x++) {
        final v = value(x, y);
        image.setPixelRgb(x, y, v + warmth, v, v - warmth);
      }
    }
    final q = analyzeImageSync(img.encodePng(image));
    lines.add(
      '$name | Y=${q.meanLuma.toStringAsFixed(1)} '
      'P95-P05=${q.contrastSpan} '
      'LapVar=${q.laplacianVariance.toStringAsFixed(2)} '
      'noise=${q.noiseMedian} R-B=${q.redMinusBlue.toStringAsFixed(1)}',
    );
    return q;
  }

  final base = measure('original', _checker);
  check(
    base.width == _width &&
        base.height == _height &&
        base.meanLuma == 120 &&
        base.contrastSpan == 140 &&
        (base.laplacianVariance - 5088.1785).abs() < 0.01 &&
        base.noiseMedian == 0 &&
        base.redMinusBlue == 0,
    'original',
  );

  final blur = measure('blur', _blurAt);
  check(
    (blur.laplacianVariance - 170.0875).abs() < 0.01 &&
        blur.contrastSpan == base.contrastSpan,
    'blur',
  );

  final rng = math.Random(42);
  final noisy = measure('noisy', (x, y) => _checker(x, y) + rng.nextInt(41) - 20);
  check(noisy.noiseMedian > base.noiseMedian, 'noisy');

  final faded = measure('faded', (x, y) => 120 + (_checker(x, y) - 120) ~/ 3);
  check(faded.contrastSpan == 46 && faded.meanLuma == 120, 'faded');

  final dark = measure('dark', (x, y) => _checker(x, y) - 40);
  check(dark.meanLuma == 80 && dark.contrastSpan == 140, 'dark');

  final warm = measure('warm', _checker, warmth: 28);
  check(warm.redMinusBlue == 56, 'warm');

  final flat = measure('flat', (_, _) => 128);
  check(
    flat.laplacianVariance == 0 &&
        flat.noiseMedian == 0 &&
        flat.contrastSpan == 0 &&
        flat.meanLuma == 128,
    'flat',
  );

  var rejected = false;
  try {
    analyzeImageSync(img.encodePng(img.Image(width: 2, height: 2)));
  } on FormatException {
    rejected = true;
  }
  check(rejected, 'tiny image should be rejected');
  lines.add('tiny | 2x2 rejected');
  lines.add('Analyzer PASS | $passed/8');
  return lines;
}
