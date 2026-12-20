import 'dart:math' as math;
import 'dart:typed_data';

import 'core.dart';
import 'edge.dart';
import 'guard.dart';

/// Pick a sequence once from the unprocessed image. Explicit selections
/// override automatic skips. Upscaling must always be the last stage.
List<String> route110(String mode, Plan90 plan, Geometry100 g) {
  switch (mode) {
    case 'all':
      return const ['dn', 'deb', 'sr'];
    case 'dn':
    case 'deb':
    case 'sr':
    case 'dn+deb':
    case 'dn+sr':
    case 'deb+sr':
      return mode.split('+');
    case 'auto':
      if (plan.skip || plan.kind == 'flat' || plan.kind == 'clear') {
        return const [];
      }
      final scale = math.min(g.w / g.aw, g.h / g.ah);
      return [
        if (plan.kind == 'noise' || plan.noise >= 5) 'dn',
        if (plan.kind == 'motion' ||
            plan.kind == 'blur' ||
            (plan.edge < .45 && plan.noise <= 6))
          'deb',
        if (scale >= 1.5 && plan.noise <= 10) 'sr',
      ];
    default:
      throw ArgumentError.value(mode, 'mode', 'Chế độ AI không hợp lệ.');
  }
}

/// Advance a sequential model chain without feeding any display edits to
/// another model. [source] is always the original AI input, [previous] the
/// last accepted model result. [core] is always the unchanged Core output.
/// A rejection leaves both streams intact. A successful SR stage is terminal.
({Uint8List next, Uint8List mixed})? stage110(
  Uint8List core,
  Uint8List source,
  Uint8List previous,
  Uint8List output,
  Geometry100 g,
  String id,
) {
  final sr = id == 'sr';
  final w = sr ? g.w : g.aw;
  final h = sr ? g.h : g.ah;
  if ((!sr && id != 'dn' && id != 'deb') ||
      g.aw < 1 ||
      g.ah < 1 ||
      g.w < 1 ||
      g.h < 1 ||
      core.length != 4 * g.w * g.h ||
      source.length != 4 * g.aw * g.ah ||
      previous.length != source.length ||
      output.length != 4 * w * h) {
    throw ArgumentError('Kích thước ảnh hoặc mô hình không hợp lệ.');
  }
  final origin = sr ? align07(source, g.aw, g.ah, w, h) : source;
  final prior = identical(source, previous)
      ? origin
      : sr
      ? align07(previous, g.aw, g.ah, w, h)
      : previous;
  if (!_different(prior, output)) return null;

  // The model must not introduce a large tint or exposure change. Test
  // before any attenuation, then check for local defects and cumulative drift.
  final plan = classify90(prior, w, h).copyWith(tone: false);
  final raw = judge90(prior, output, w, h, plan);
  if (raw.metrics['lumaShift']! > 12 || raw.metrics['chromaShift']! > 18) {
    return null;
  }
  for (final full in const [true, false]) {
    final next = full ? output : _half(prior, output);
    if (!full && !_different(prior, next)) return null;
    final check = full ? raw : judge90(prior, next, w, h, plan);
    if (check.retry) continue;
    if (!identical(prior, origin) && judge90(origin, next, w, h, plan).retry) {
      continue;
    }

    // Apply a single bounded delta from the original AI input. Never add a
    // second model delta on top of a previous display result.
    final mixed = fuse100(core, source, next, g, id);
    if (mixed != null) return (next: next, mixed: mixed);
  }
  return null;
}

bool _different(Uint8List a, Uint8List b) {
  for (int i = 0; i < a.length; i += 4) {
    if (a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2]) {
      return true;
    }
  }
  return false;
}

Uint8List _half(Uint8List a, Uint8List b) {
  final result = Uint8List(a.length);
  for (int i = 0; i < a.length; i += 4) {
    for (int k = i; k < i + 3; k++) {
      // Exact integer equivalent of floor((a + b) * .5 + .5).
      result[k] = (a[k] + b[k] + 1) >> 1;
    }
    result[i + 3] = a[i + 3];
  }
  return result;
}
