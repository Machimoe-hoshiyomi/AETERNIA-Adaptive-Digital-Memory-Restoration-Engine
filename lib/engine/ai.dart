import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

/// Call on a worker isolate with a fresh, opaque RGBA8 source before Core.
/// Native tensors, interpreter and model mapping live for this call only.
/// The progress callback may throw to cancel between tiles.
Uint8List runModel100(
  String id,
  Uint8List modelBytes,
  Uint8List pixels,
  int w,
  int h,
  int dw,
  int dh,
  void Function(int done, int total, int held) progress,
) {
  final sr = id == 'sr';
  if ((!sr && id != 'deb' && id != 'dn') ||
      w <= 0 ||
      h <= 0 ||
      dw <= 0 ||
      dh <= 0 ||
      w > 1440 ||
      h > 1440 ||
      dw > 2560 ||
      dh > 2560 ||
      dw * dh > 2560 * 1440 ||
      pixels.length != 4 * w * h ||
      (!sr && (dw != w || dh != h))) {
    throw ArgumentError('Mô hình hoặc kích thước ảnh không hợp lệ.');
  }
  if (modelBytes.length < 8 ||
      String.fromCharCodes(modelBytes, 4, 8) != 'TFL3') {
    throw const FormatException('Tệp mô hình không hợp lệ.');
  }

  // tflite_flutter 0.12.1 allocates a second native copy in Model.fromBuffer
  // without an API to release it. Map the model file instead. No photo data
  // is ever written to the temporary directory.
  final folder = Directory.systemTemp.createTempSync('aeternia-');
  try {
    final model = File('${folder.path}/model.tflite')
      ..writeAsBytesSync(modelBytes);
    final options = InterpreterOptions();
    try {
      options.threads = 2;
      final interpreter = Interpreter.fromFile(model, options: options);
      try {
        final input = interpreter.getInputTensors().single;
        final output = interpreter.getOutputTensors().single;
        const naf = '1,3,256,256';
        if (input.type != TensorType.float32 ||
            output.type != TensorType.float32 ||
            input.shape.join(',') != (sr ? '1,128,128,3' : naf) ||
            output.shape.join(',') != (sr ? '1,3,512,512' : naf)) {
          throw const FormatException('Sai định dạng tensor mô hình.');
        }
        // The output tensor view is read-only and is reused by the runtime.
        // Copy once per tile into the same scratch buffer for guarded output.
        final result = Float32List(output.numElements());
        return _tiles(id, pixels, w, h, dw, dh, (tile) {
          input.data = Uint8List.view(tile.buffer);
          interpreter.invoke();
          result.setAll(0, Float32List.sublistView(output.data));
          return result;
        }, progress);
      } finally {
        interpreter.close();
      }
    } finally {
      options.delete();
    }
  } finally {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  }
}

int _reflect(int i, int length) {
  if (length == 1) return 0;
  final period = 2 * length - 2;
  final q = i % period;
  return math.min(q, period - q);
}

class _Axis {
  final Int32List input;
  final int lo;
  final int len;
  final Float32List blend;
  final Int32List offset;
  final Int32List bins;
  final Float32List weights;

  _Axis(
    this.input,
    this.lo,
    this.len,
    this.blend,
    this.offset,
    this.bins,
    this.weights,
  );
}

// Consecutive tiles share at least 32 input pixels. Blend a 12-pixel
// transition with a half-cosine, using the rest of the overlap as context.
List<_Axis> _axis(int length, int dest, int size, int factor) {
  final step = size - 32;
  final n = 1 + (math.max(0, length - size) + step - 1) ~/ step;
  final pad = n == 1
      ? (size - length) ~/ 2
      : math.min(16, (size + (n - 1) * step - length) ~/ 2);
  final starts = List.generate(
    n,
    (i) =>
        n == 1 ? -pad : ((length - size + 2 * pad) * i / (n - 1)).round() - pad,
  );
  final scale = dest / length;
  final ratio = factor / scale;
  return List.generate(n, (i) {
    final start = starts[i];
    final input = Int32List(size);
    for (var p = 0; p < size; p++) {
      input[p] = _reflect(start + p, length);
    }
    final left = i == 0 ? 0.0 : (starts[i - 1] + size + start) * .5;
    final right = i + 1 < n
        ? (start + size + starts[i + 1]) * .5
        : length.toDouble();
    final lo = i == 0 ? 0 : ((left - 6) * scale).round();
    final hi = i + 1 < n ? ((right + 6) * scale).round() : dest;
    final center = i == 0 ? 0 : ((left + 6) * scale).round();
    final len = hi - lo;
    final blend = Float32List(len);
    final offset = Int32List(len);
    final bins = Int32List(len + 1);
    final weights = <double>[];
    for (var p = lo; p < hi; p++) {
      final j = p - lo;
      blend[j] = p < center
          ? .5 - .5 * math.cos(math.pi * (j + .5) / (center - lo))
          : 1;
      // Area resampling in global coordinates avoids per-tile rounding drift.
      final a = p * ratio - start * factor;
      final b = (p + 1) * ratio - start * factor;
      final first = math.max(0, (a + 1e-8).floor());
      final end = math.min(size * factor, (b - 1e-8).ceil());
      if (first >= end) {
        throw RangeError('Vùng lấy mẫu nằm ngoài ô ảnh.');
      }
      offset[j] = first;
      bins[j] = weights.length;
      for (var u = first; u < end; u++) {
        weights.add((math.min(b, u + 1) - math.max(a, u)) / ratio);
      }
    }
    bins[len] = weights.length;
    return _Axis(
      input,
      lo,
      len,
      blend,
      offset,
      bins,
      Float32List.fromList(weights),
    );
  });
}

double _limit(double v) => (255 * v).clamp(0.0, 255.0);

// Match Uint8ClampedArray rounding for a result halfway between two bytes.
int _byte(double value) {
  final floor = value.floor();
  return value - floor == .5 ? floor + (floor & 1) : value.round();
}

bool _protect(String id, Float32List src, Float32List out) {
  final sr = id == 'sr';
  final n = sr ? 16384 : 65536;
  final op = sr ? 262144 : n;
  var error = 0.0;
  var extreme = 0;
  for (var i = 0; i < n; i++) {
    var top = 0.0;
    for (var c = 0; c < 3; c++) {
      double value = 0;
      if (sr) {
        final k = c * op + (i >> 7) * 2048 + (i & 127) * 4;
        for (var j = 0; j < 4; j++) {
          for (var x = 0; x < 4; x++) {
            value += _limit(out[k + j * 512 + x]) / 16;
          }
        }
      } else {
        value = _limit(out[c * n + i]);
      }
      final delta = (value - 255 * src[sr ? i * 3 + c : c * n + i]).abs();
      error += delta;
      top = math.max(top, delta);
    }
    if (top > 40) extreme++;
  }
  if (error / (3 * n) <= 12 && extreme / n <= (id == 'deb' ? .05 : .1)) {
    return false;
  }
  if (!sr) {
    out.setAll(0, src);
    return true;
  }
  // For a rejected SR tile, preserve layout with bilinear interpolation.
  for (var y = 0; y < 512; y++) {
    final v = (y - 1.5) * .25;
    final j = v.floor();
    final b = v - j;
    final top = math.max(j, 0) * 128;
    final bottom = math.min(j + 1, 127) * 128;
    for (var x = 0; x < 512; x++) {
      final u = (x - 1.5) * .25;
      final i = u.floor();
      final a = u - i;
      final left = math.max(i, 0);
      final right = math.min(i + 1, 127);
      for (var c = 0; c < 3; c++) {
        final upper =
            src[3 * (top + left) + c] * (1 - a) +
            src[3 * (top + right) + c] * a;
        final lower =
            src[3 * (bottom + left) + c] * (1 - a) +
            src[3 * (bottom + right) + c] * a;
        out[c * op + y * 512 + x] = upper * (1 - b) + lower * b;
      }
    }
  }
  return true;
}

Uint8List _tiles(
  String id,
  Uint8List source,
  int w,
  int h,
  int dw,
  int dh,
  Float32List Function(Float32List) infer,
  void Function(int, int, int) progress,
) {
  final sr = id == 'sr';
  final size = sr ? 128 : 256;
  final factor = sr ? 4 : 1;
  final os = size * factor;
  final ip = size * size;
  final op = os * os;
  final xs = _axis(w, dw, size, factor);
  final ys = _axis(h, dh, size, factor);
  final total = xs.length * ys.length;
  final tile = Float32List(ip * 3);
  final result = Uint8List(dw * dh * 4);
  // One horizontal strip and one inference tile, never a full x4 buffer.
  final strip = Uint8List(dw * ys.map((y) => y.len).reduce(math.max) * 3);
  final direct = dw == w * factor && dh == h * factor;
  var done = 0;
  var held = 0;
  for (final ay in ys) {
    for (final ax in xs) {
      var p = 0;
      for (final y in ay.input) {
        for (final x in ax.input) {
          final q = 4 * (y * w + x);
          final k = sr ? 3 * p : p;
          final step = sr ? 1 : ip;
          tile[k] = source[q] / 255;
          tile[k + step] = source[q + 1] / 255;
          tile[k + 2 * step] = source[q + 2] / 255;
          p++;
        }
      }
      final patch = infer(tile);
      if (patch.length != 3 * op || patch.any((v) => !v.isFinite)) {
        throw StateError('Dữ liệu đầu ra AI không hợp lệ.');
      }
      if (_protect(id, tile, patch)) held++;
      for (var y = 0; y < ay.len; y++) {
        var pos = 3 * (y * dw + ax.lo);
        for (var x = 0; x < ax.len; x++) {
          final k = ay.offset[y] * os + ax.offset[x];
          double r = 0, g = 0, b = 0;
          if (direct) {
            r = patch[k];
            g = patch[k + op];
            b = patch[k + 2 * op];
          } else {
            var row = k;
            for (var t = ay.bins[y]; t < ay.bins[y + 1]; t++) {
              final wy = ay.weights[t];
              var q = row;
              for (var u = ax.bins[x]; u < ax.bins[x + 1]; u++) {
                final weight = wy * ax.weights[u];
                r += weight * patch[q];
                g += weight * patch[q + op];
                b += weight * patch[q + 2 * op];
                q++;
              }
              row += os;
            }
          }
          final f = ax.blend[x];
          strip[pos] = _byte((1 - f) * strip[pos] + f * _limit(r));
          strip[pos + 1] = _byte((1 - f) * strip[pos + 1] + f * _limit(g));
          strip[pos + 2] = _byte((1 - f) * strip[pos + 2] + f * _limit(b));
          pos += 3;
        }
      }
      progress(++done, total, held);
    }
    var pos = 0;
    for (var y = 0; y < ay.len; y++) {
      final f = ay.blend[y];
      var dst = 4 * (y + ay.lo) * dw;
      for (var x = 0; x < dw; x++) {
        for (var c = 0; c < 3; c++) {
          result[dst] = _byte((1 - f) * result[dst] + f * strip[pos]);
          dst++;
          pos++;
        }
        result[dst++] = 255;
      }
    }
  }
  return result;
}
