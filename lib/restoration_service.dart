import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;

import 'engine/ai.dart';
import 'engine/chain.dart';
import 'engine/core.dart';

class RestorationResult {
  const RestorationResult({
    required this.png,
    required this.width,
    this.contentWidth,
    this.contentHeight,
    required this.height,
    required this.detail,
    required this.style,
    required this.strength,
    required this.tone,
    required this.elapsedMs,
    required this.rssDeltaBytes,
    required this.held,
    required this.total,
    required this.coreMs,
    required this.aiMs,
    required this.label,
    required this.note,
    this.steps = const [],
    this.recommended = const [],
  });
  final Uint8List png;
  final int width, height, detail, style;
  // Actual image bounds inside the uncropped, fixed-size export frame.
  final int? contentWidth, contentHeight;
  final int elapsedMs, rssDeltaBytes, held, total, coreMs, aiMs;
  final double strength;
  final bool tone;
  final String label, note;
  final List<String> steps, recommended;
}

class RestorationCancelled implements Exception {
  const RestorationCancelled();
}

/// One offline request. Timing includes decode, scheduling and PNG encoding.
/// RSS is the process-wide sampled high point above the starting RSS.
Future<RestorationResult> restorePhoto(
  Uint8List encoded, {
  bool qhd = false,
  int? detail,
  bool? tone,
  double? strength,
  int? style,
  String? ai,
  void Function(int done, int total, int held)? onProgress,
  void Function(String stage)? onStage,
  bool Function()? cancelled,
}) async {
  if (cancelled?.call() == true) throw const RestorationCancelled();
  if (ai != null &&
      !const [
        'auto',
        'all',
        'dn+deb',
        'dn+sr',
        'deb+sr',
        'dn',
        'deb',
        'sr',
      ].contains(ai)) {
    throw ArgumentError.value(ai, 'ai');
  }

  final timer = Stopwatch()..start();
  final initial = ProcessInfo.currentRss;
  var peak = initial;
  var stopped = false;
  Directory? control;
  File? stopFile;
  final messages = ReceivePort();
  void sample() {
    peak = math.max(peak, ProcessInfo.currentRss);
    if (!stopped && cancelled?.call() == true) {
      stopped = true;
      try {
        stopFile?.createSync();
      } on FileSystemException {
        // A missing marker cannot invalidate the UI's cancellation.
      }
    }
  }

  void check() {
    sample();
    if (stopped) throw const RestorationCancelled();
  }

  final monitor = Timer.periodic(
    const Duration(milliseconds: 25),
    (_) => sample(),
  );
  try {
    // No image data is written to disk. Native inference is synchronous.
    // A private empty marker lets it see cancellation between tiles.
    if (ai != null && cancelled != null) {
      control = await Directory.systemTemp.createTemp('aeternia-cancel-');
      stopFile = File('${control.path}/stop');
    }
    messages.listen((event) {
      sample();
      if (event is (String, SendPort)) {
        if (stopped || !_names.containsKey(event.$1)) {
          event.$2.send(null);
        } else {
          unawaited(_loadAsset(event.$2, event.$1));
        }
      } else if (!stopped && event is String) {
        onStage?.call(event);
        sample();
      } else if (!stopped && event is (int, int, int)) {
        onProgress?.call(event.$1, event.$2, event.$3);
        sample();
      }
    });
    check();
    final input = await _decode(encoded, qhd, ai != null);
    check();
    final g = input.geometry;
    final render = await _renderAsync((
      raw: input.raw,
      aiRaster: input.aiRaster,
      g: g,
      detail: detail,
      tone: tone,
      strength: strength,
      style: style,
      id: ai,
      port: messages.sendPort,
      stopPath: stopFile?.path,
    ));
    check();
    final png = await _encode(render.frame, g.fw, g.fh);
    check();
    return RestorationResult(
      png: png,
      width: g.fw,
      contentWidth: g.w,
      contentHeight: g.h,
      height: g.fh,
      detail: render.detail,
      style: render.style,
      tone: render.tone,
      strength: render.strength,
      label: render.label,
      note: render.note,
      steps: List.unmodifiable(render.steps),
      recommended: List.unmodifiable(render.recommended),
      elapsedMs: timer.elapsedMilliseconds,
      rssDeltaBytes: peak - initial,
      held: render.held,
      total: render.total,
      coreMs: render.coreMs,
      aiMs: render.aiMs,
    );
  } finally {
    monitor.cancel();
    messages.close();
    if (control != null) {
      try {
        await control.delete(recursive: true);
      } on FileSystemException {
        // Temporary directory may already have been reclaimed.
      }
    }
  }
}

Future<void> _loadAsset(SendPort port, String id) async {
  try {
    final data = await rootBundle.load('assets/mark_i/$id.tflite');
    port.send(TransferableTypedData.fromList([data]));
  } catch (_) {
    port.send(null);
  }
}

typedef _Input = ({
  TransferableTypedData raw,
  TransferableTypedData? aiRaster,
  Geometry100 geometry,
});

Future<_Input> _decode(Uint8List encoded, bool qhd, bool needAI) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(encoded);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final g = geometry100(descriptor.width, descriptor.height, qhd);
      Future<TransferableTypedData> load(int w, int h) async {
        final data = await _readFrame(
          descriptor,
          w,
          h,
          ui.ImageByteFormat.rawRgba,
        );
        return TransferableTypedData.fromList([data]);
      }

      final raw = await load(g.u, g.v);
      // This second decode prevents the output-size choice from changing
      // any model input pixels. Never resize an already processed photo.
      final extra = needAI && (g.u != g.aw || g.v != g.ah)
          ? await load(g.aw, g.ah)
          : null;
      return (raw: raw, aiRaster: extra, geometry: g);
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<Uint8List> _readFrame(
  ui.ImageDescriptor descriptor,
  int w,
  int h,
  ui.ImageByteFormat format,
) async {
  final codec = await descriptor.instantiateCodec(
    targetWidth: w,
    targetHeight: h,
  );
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      if (image.width != w || image.height != h) {
        throw const FormatException('Sai kích thước ảnh.');
      }
      final bytes = await image.toByteData(format: format);
      if (bytes == null) throw const FormatException('Không đọc được ảnh.');
      return Uint8List.sublistView(bytes);
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Future<Uint8List> _encode(Uint8List frame, int w, int h) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(frame);
  try {
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: w,
      height: h,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    try {
      return await _readFrame(descriptor, w, h, ui.ImageByteFormat.png);
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

typedef _Job = ({
  TransferableTypedData raw,
  TransferableTypedData? aiRaster,
  Geometry100 g,
  int? detail,
  bool? tone,
  double? strength,
  int? style,
  String? id,
  SendPort port,
  String? stopPath,
});
typedef _Render = ({
  Uint8List frame,
  int detail,
  int style,
  double strength,
  bool tone,
  String label,
  String note,
  List<String> steps,
  List<String> recommended,
  int held,
  int total,
  int coreMs,
  int aiMs,
});

// Keep UI callbacks and codec objects outside the captured isolate state.
Future<_Render> _renderAsync(_Job job) => Isolate.run(() => _render(job));

Uint8List _opaque(TransferableTypedData data) {
  final rgba = data.materialize().asUint8List();
  // rawRgba uses premultiplied alpha. Composite on white before analysis.
  for (var p = 0; p < rgba.length; p += 4) {
    final white = 255 - rgba[p + 3];
    if (white == 0) continue;
    for (var c = p; c < p + 3; c++) {
      rgba[c] = math.min(255, rgba[c] + white);
    }
    rgba[p + 3] = 255;
  }
  return rgba;
}

Uint8List _padded(Uint8List bytes, Geometry100 g) {
  if (g.w == g.fw && g.h == g.fh) return bytes;
  final frame = Uint8List(g.fw * g.fh * 4);
  final words = Uint32List.view(frame.buffer);
  words.fillRange(
    0,
    words.length,
    Endian.host == Endian.little ? 0xff151614 : 0x141615ff,
  );
  final x = (g.fw - g.w) ~/ 2, y = (g.fh - g.h) ~/ 2;
  for (var row = 0; row < g.h; row++) {
    final start = 4 * ((row + y) * g.fw + x);
    frame.setRange(start, start + 4 * g.w, bytes, 4 * row * g.w);
  }
  return frame;
}

const _names = {'dn': 'Khử nhiễu', 'deb': 'Giảm mờ', 'sr': 'Phóng ảnh'};

typedef _Ticket = ({String id, ReceivePort inbox});

// This port holds only the asset bytes. It never creates an interpreter.
_Ticket _request(SendPort port, String id) {
  final inbox = ReceivePort();
  port.send((id, inbox.sendPort));
  return (id: id, inbox: inbox);
}

Future<_Render> _render(_Job job) async {
  final g = job.g, mode = job.id;
  final marker = job.stopPath == null ? null : File(job.stopPath!);
  void check() {
    if (marker?.existsSync() == true) throw const RestorationCancelled();
  }

  check();
  final timer = Stopwatch()..start();
  final rssStart = ProcessInfo.currentRss;
  final raw = _opaque(job.raw);
  _Ticket? pending;
  try {
    // Explicit modes have a known first stage, so its asset can load in
    // parallel with Core. Automatic mode waits for per-image analysis.
    if (mode != null && mode != 'auto') {
      final first = mode == 'all' ? 'dn' : mode.split('+').first;
      pending = _request(job.port, first);
    }
    final core = runCore100(
      raw,
      g,
      detail: job.detail,
      tone: job.tone,
      style: job.style,
      strength: job.strength,
    );
    final coreMs = timer.elapsedMilliseconds;
    check();
    final p = core.plan;
    final recommended = route110('auto', p, g);
    final route = mode == null
        ? const <String>[]
        : mode == 'auto'
        ? recommended
        : route110(mode, p, g);
    var held = 0, total = 0, aiMs = 0, note = core.note;
    var content = core.pixels;
    final status = <String, String>{};

    if (route.isNotEmpty) {
      final aiTimer = Stopwatch()..start();
      final source = job.aiRaster == null
          ? source100(raw, g)
          : _opaque(job.aiRaster!);
      // Keep the original baseline immutable across all stages. Only
      // successful stages advance both the model input and final render.
      var previous = source;
      var accepted = 0;
      for (var index = 0; index < route.length; index++) {
        check();
        final id = route[index];
        job.port.send('${index + 1}/${route.length} · ${_names[id]}');
        if (pending?.id != id) {
          pending?.inbox.close();
          pending = _request(job.port, id);
        }
        final ticket = pending!;
        pending = null;
        var kept = 0, completed = 0;
        try {
          final asset = await ticket.inbox.first;
          check();
          if (asset is! TransferableTypedData) {
            throw const FormatException('Thiếu mô hình.');
          }
          // Never overlap two NAFNet buffers. Only prefetch the compact SR
          // asset near the end of inference if measured RSS leaves room.
          final output = runModel100(
            id,
            asset.materialize().asUint8List(),
            previous,
            g.aw,
            g.ah,
            id == 'sr' ? g.w : g.aw,
            id == 'sr' ? g.h : g.ah,
            (done, count, heldHere) {
              check();
              kept = heldHere;
              completed = done;
              job.port.send((done, count, heldHere));
              if (done == count &&
                  index + 1 < route.length &&
                  route[index + 1] == 'sr' &&
                  ProcessInfo.currentRss - rssStart < 200 * 1024 * 1024) {
                pending = _request(job.port, 'sr');
              }
            },
          );
          check();
          final result = kept == completed
              ? null
              : stage110(core.pixels, source, previous, output, g, id);
          final tiles = '($kept/$completed ô giữ gốc)';
          if (result == null) {
            status[id] = 'Đã từ chối $tiles';
          } else {
            previous = result.next;
            content = result.mixed;
            accepted++;
            status[id] = 'Đã áp dụng $tiles';
          }
        } on RestorationCancelled {
          rethrow;
        } catch (_) {
          // Keep the last accepted state. Later stages are independent
          // of failure to load, run, or validate this particular model.
          status[id] = 'Không chạy được';
        } finally {
          held += kept;
          total += completed;
          ticket.inbox.close();
        }
      }
      note = accepted == 0
          ? 'Đã giữ kết quả Core. Không có bước AI nào được áp dụng.'
          : 'Đã áp dụng $accepted/${route.length} bước AI.';
      aiMs = aiTimer.elapsedMilliseconds;
    } else if (mode != null) {
      note = 'Ảnh này chưa cần AI. Đã giữ kết quả Core.';
    }
    check();
    final steps = [
      for (final step in _names.entries)
        '${step.key} · ${step.value} · ${status[step.key] ?? 'Đã bỏ qua'}',
    ];
    return (
      frame: _padded(content, g),
      detail: p.detail,
      style: p.style,
      tone: p.tone,
      strength: p.strength,
      label: p.label,
      note: note,
      recommended: recommended,
      steps: steps,
      held: held,
      total: total,
      coreMs: coreMs,
      aiMs: aiMs,
    );
  } finally {
    pending?.inbox.close();
  }
}
