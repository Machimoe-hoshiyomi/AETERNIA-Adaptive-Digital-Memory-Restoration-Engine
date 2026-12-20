// Non-destructive finishing pass. All coordinates and controls are relative to
// the original/Core frame, never to the previous preview or its padding.
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'restoration_service.dart';

class FinishedPhoto {
  const FinishedPhoto({
    required this.before,
    required this.after,
    required this.width,
    required this.height,
    required this.contentWidth,
    required this.contentHeight,
    this.beforePadded = false,
  });
  final Uint8List before, after;
  final int width, height, contentWidth, contentHeight;
  // Unless geometry changed, reuse the original scan for comparisons.
  final bool beforePadded;
}

class _Frame {
  const _Frame(this.width, this.height, this.w, this.h);
  final int width, height, w, h;
  int get left => (width - w) ~/ 2;
  int get top => (height - h) ~/ 2;
  double get ratio => w / h;

  factory _Frame.fit(int long, int short, double ratio) {
    final fw = ratio >= 1 ? long : short;
    final fh = ratio >= 1 ? short : long;
    return _Frame(
      fw,
      fh,
      math.max(1, math.min(fw.toDouble(), fh * ratio).round()),
      math.max(1, math.min(fh.toDouble(), fw / ratio).round()),
    );
  }

  _Frame preview() {
    final long = math.max(width, height);
    if (long <= 760) return this;
    return _Frame.fit(
      760,
      (760 * math.min(width, height) / long).round(),
      ratio,
    );
  }

  _Frame reframe(Map<String, double> o) {
    final shape = o['shape'] ?? 0;
    if (shape > 0) {
      return _Frame.fit(
        math.max(width, height),
        math.min(width, height),
        shape,
      );
    }
    if ((o['turns'] ?? 0).round().isOdd && w != h) {
      return _Frame(height, width, h, w);
    }
    return this;
  }
}

/// With a null base the user chose "Về ảnh gốc". No Core or AI pass is
/// required in that case. A quick frame is for dragging only, never export.
Future<FinishedPhoto> finishPhoto(
  Uint8List before,
  RestorationResult? base,
  Map<String, double> edits, {
  required bool qhd,
  bool quick = false,
  bool Function()? cancelled,
}) async {
  void check() {
    if (cancelled?.call() == true) throw const RestorationCancelled();
  }

  check();
  if (edits.values.any((v) => !v.isFinite)) {
    throw ArgumentError('Thông số chỉnh sửa không hợp lệ.');
  }
  final o = Map<String, double>.of(edits);
  final geometry = const [
    'turns',
    'mirror',
    'zoom',
    'shape',
    'horizontal',
    'vertical',
  ].any((key) => (o[key] ?? 0) != 0);
  var frame = base == null
      ? null
      : _Frame(
          base.width,
          base.height,
          base.contentWidth ?? base.width,
          base.contentHeight ?? base.height,
        );
  if (base != null && frame != null && o.values.every((v) => v == 0)) {
    return FinishedPhoto(
      before: before,
      after: base.png,
      width: frame.width,
      height: frame.height,
      contentWidth: frame.w,
      contentHeight: frame.h,
    );
  }

  // Resolve image dimensions during decode, limiting both camera scans and
  // previews to the target. Process each side in series to bound peak memory.
  Future<Uint8List> render(
    Uint8List bytes, {
    required bool padded,
    required bool adjust,
  }) async {
    check();
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    late final TransferableTypedData raw;
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        check();
        frame ??= _Frame.fit(
          qhd ? 2560 : 1920,
          qhd ? 1440 : 1080,
          descriptor.width / descriptor.height,
        );
        final f = quick ? frame!.preview() : frame!;
        final rgba = await _read(
          descriptor,
          padded ? f.width : f.w,
          padded ? f.height : f.h,
          ui.ImageByteFormat.rawRgba,
        );
        check();
        raw = TransferableTypedData.fromList([rgba]);
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
    final src = quick ? frame!.preview() : frame!;
    final dest = src.reframe(o);
    final pixels = await _worker(raw, src, dest, padded, geometry, adjust, o);
    check();
    final out = await ui.ImmutableBuffer.fromUint8List(pixels);
    try {
      final descriptor = ui.ImageDescriptor.raw(
        out,
        width: dest.width,
        height: dest.height,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      try {
        return await _read(
          descriptor,
          dest.width,
          dest.height,
          ui.ImageByteFormat.png,
        );
      } finally {
        descriptor.dispose();
      }
    } finally {
      out.dispose();
    }
  }

  final result = await render(
    base?.png ?? before,
    padded: base != null,
    adjust: true,
  );
  final left = geometry
      ? await render(before, padded: false, adjust: false)
      : before;
  check();
  final dest = (quick ? frame!.preview() : frame!).reframe(o);
  return FinishedPhoto(
    before: left,
    after: result,
    width: dest.width,
    height: dest.height,
    contentWidth: dest.w,
    contentHeight: dest.h,
    beforePadded: geometry,
  );
}

Future<Uint8List> _read(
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
      final bytes = await image.toByteData(format: format);
      if (bytes == null || image.width != w || image.height != h) {
        throw const FormatException('Không đọc được khung ảnh.');
      }
      return Uint8List.sublistView(bytes);
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

// Keep UI state, callbacks and image handles out of isolate captures.
Future<Uint8List> _worker(
  TransferableTypedData raw,
  _Frame src,
  _Frame dest,
  bool padded,
  bool geometry,
  bool adjust,
  Map<String, double> o,
) => Isolate.run(() {
  final rgba = raw.materialize().asUint8List();
  var pixels = rgba;
  if (padded && (src.w != src.width || src.h != src.height)) {
    pixels = Uint8List(src.w * src.h * 4);
    for (int y = 0; y < src.h; y++) {
      final start = y * src.w * 4;
      pixels.setRange(
        start,
        start + 4 * src.w,
        rgba,
        ((y + src.top) * src.width + src.left) * 4,
      );
    }
  } else if (!padded) {
    // Same white matte for transparent scans as in the Core decode.
    for (int i = 0; i < pixels.length; i += 4) {
      final white = 255 - pixels[i + 3];
      if (white == 0) continue;
      for (int k = i; k < i + 3; k++) {
        pixels[k] = math.min(255, pixels[k] + white);
      }
      pixels[i + 3] = 255;
    }
  }
  if (geometry) pixels = _project(pixels, src, dest, o);
  if (adjust) _finish(pixels, dest.w, dest.h, o);
  if (dest.w == dest.width && dest.h == dest.height) return pixels;
  final output = Uint8List(4 * dest.width * dest.height);
  final words = Uint32List.view(output.buffer);
  words.fillRange(
    0,
    words.length,
    Endian.host == Endian.little ? 0xff151614 : 0x141615ff,
  );
  for (int y = 0; y < dest.h; y++) {
    final start = ((y + dest.top) * dest.width + dest.left) * 4;
    output.setRange(start, start + dest.w * 4, pixels, y * dest.w * 4);
  }
  return output;
});

// Inverse mapping, one bilinear sample per output pixel. k bounds the
// projective denominator from below so even an extreme tilt stays in frame.
Uint8List _project(
  Uint8List p,
  _Frame src,
  _Frame dest,
  Map<String, double> o,
) {
  final w = src.w, h = src.h;
  final turns = (o['turns'] ?? 0).round() % 4;
  final flip = (o['mirror'] ?? 0) != 0;
  final oriented = turns.isOdd ? h / w : w / h;
  final ratio = (o['shape'] ?? 0) > 0 ? o['shape']! : oriented;
  final zoom = 1 + (o['zoom'] ?? 0).clamp(0, 200) / 100;
  final xs = math.min(1.0, ratio / oriented) / zoom,
      ys = math.min(1.0, oriented / ratio) / zoom;
  final cx = .5 + (o['offsetX'] ?? 0).clamp(-1, 1) * (1 - xs) / 2;
  final cy = .5 + (o['offsetY'] ?? 0).clamp(-1, 1) * (1 - ys) / 2;
  final vx = (o['horizontal'] ?? 0).clamp(-100, 100) * .002;
  final vy = (o['vertical'] ?? 0).clamp(-100, 100) * .002;
  final k = 1 + vx.abs() + vy.abs();
  final out = Uint8List(dest.w * dest.h * 4);
  int dst = 0;
  for (int j = 0; j < dest.h; j++) {
    final y = (j + .5) / dest.h - .5;
    for (int i = 0; i < dest.w; i++) {
      final x = (i + .5) / dest.w - .5;
      final den = k + 2 * (x * vx + y * vy);
      var u = cx + x * xs / den;
      final v = cy + y * ys / den;
      if (flip) u = 1 - u;
      final sx = switch (turns) {
        1 => v,
        2 => 1 - u,
        3 => 1 - v,
        _ => u,
      };
      final sy = switch (turns) {
        1 => 1 - u,
        2 => 1 - v,
        3 => u,
        _ => v,
      };
      final fx = (sx * w - .5).clamp(0.0, w - 1.0),
          fy = (sy * h - .5).clamp(0.0, h - 1.0);
      final ix = fx.toInt(), iy = fy.toInt();
      final dx = fx - ix, dy = fy - iy;
      final a = (iy * w + ix) * 4, b = a + (ix < w - 1 ? 4 : 0);
      final down = iy < h - 1 ? w * 4 : 0;
      for (int c = 0; c < 3; c++) {
        out[dst++] = _byte(
          (p[a + c] * (1 - dx) + p[b + c] * dx) * (1 - dy) +
              (p[a + down + c] * (1 - dx) + p[b + down + c] * dx) * dy,
        );
      }
      out[dst++] = 255;
    }
  }
  return out;
}

// Browser ImageData rounds exact halves to even.
int _byte(double x) {
  if (x <= 0) return 0;
  if (x >= 255) return 255;
  final lower = x.toInt(), half = lower + .5;
  return x > half || (x == half && lower.isOdd) ? lower + 1 : lower;
}

void _luma(Uint8List p, Uint8List luma) {
  for (int i = 0, k = 0; i < luma.length; i++, k += 4) {
    luma[i] = (54 * p[k] + 183 * p[k + 1] + 19 * p[k + 2] + 128) >> 8;
  }
}

// Read original neighbors from three scan lines. For spot repair, require
// agreeing opposite samples on three axes to protect edges from smoothing.
void _clean(
  Uint8List p,
  int w,
  int h,
  Uint8List y,
  double scratch,
  double denoise,
) {
  if (w < 3 || h < 3) return;
  final dirs = [1, w, w + 1, w - 1],
      limit = 35 - 24 * scratch,
      scale = 9 + 18 * denoise;
  final weights = Float32List(256);
  if (denoise > 0) {
    for (var i = 0; i < 256; i++) {
      weights[i] = math.exp(-.5 * i * i / (scale * scale));
    }
  }
  final stride = w * 4;
  final rows = Uint8List(stride * 3)..setRange(0, stride * 2, p);
  for (int row = 1; row < h - 1; row++) {
    if (row > 1) rows.setRange(0, stride * 2, rows, stride);
    rows.setRange(2 * stride, 3 * stride, p, (row + 1) * stride);
    for (int x = 1; x < w - 1; x++) {
      final i = row * w + x, k = i * 4, start = (w + x) * 4;
      final center = y[i], r = p[k], g = p[k + 1], b = p[k + 2];
      int votes = 0;
      double wr = 0, wg = 0, wb = 0, weight = 0;
      double nr = 1.6 * r, ng = 1.6 * g, nb = 1.6 * b, total = 1.6;
      for (int j = 0; j < 4; j++) {
        final q = dirs[j], a = start - q * 4, z = start + q * 4;
        final dl = y[i - q] - center, du = y[i + q] - center;
        if (scratch > 0 &&
            ((dl > limit && du > limit) || (dl < -limit && du < -limit))) {
          final diff = (dl - du).abs();
          if (diff < 17 + .4 * math.min(dl.abs(), du.abs())) {
            final s = 1 / (1 + .04 * diff);
            votes += dl > 0 ? 1 : -1;
            wr += s * (rows[a] + rows[z]);
            wg += s * (rows[a + 1] + rows[z + 1]);
            wb += s * (rows[a + 2] + rows[z + 2]);
            weight += 2 * s;
          }
        }
        if (denoise > 0) {
          final d = j < 2 ? 1.0 : .65;
          final aa = weights[dl.abs()] * d, zz = weights[du.abs()] * d;
          total += aa + zz;
          nr += aa * rows[a] + zz * rows[z];
          ng += aa * rows[a + 1] + zz * rows[z + 1];
          nb += aa * rows[a + 2] + zz * rows[z + 2];
        }
      }
      if (votes.abs() >= 3) {
        final amount = scratch * (1.35 - .35 * scratch);
        p[k] = _byte(r + (wr / weight - r) * amount);
        p[k + 1] = _byte(g + (wg / weight - g) * amount);
        p[k + 2] = _byte(b + (wb / weight - b) * amount);
      } else if (denoise > 0) {
        p[k] = _byte(r + (nr / total - r) * denoise);
        p[k + 1] = _byte(g + (ng / total - g) * denoise);
        p[k + 2] = _byte(b + (nb / total - b) * denoise);
      }
    }
  }
}

// Two separable passes with replicated edges. The sliding window keeps work
// proportional to image area regardless of the selected detail radius.
Uint8List _blur(Uint8List luma, int w, int h, int radius, Uint8List tmp) {
  final size = radius * 2 + 1;
  final out = Uint8List(luma.length);
  final row = Int32List(w);
  var src = luma;
  for (int pass = 0; pass < 2; pass++) {
    for (int y = 0; y < luma.length; y += w) {
      int sum = (radius + 1) * src[y];
      for (int j = 1; j <= radius; j++) {
        sum += src[y + math.min(w - 1, j)];
      }
      for (int x = 0; x < w; x++) {
        tmp[y + x] = (sum + radius) ~/ size;
        sum +=
            src[y + math.min(x + radius + 1, w - 1)] -
            src[y + math.max(0, x - radius)];
      }
    }
    for (int x = 0; x < w; x++) {
      row[x] = tmp[x] * (radius + 1);
    }
    for (int j = 1; j <= radius; j++) {
      final offset = math.min(h - 1, j) * w;
      for (int x = 0; x < w; x++) {
        row[x] += tmp[offset + x];
      }
    }
    for (int y = 0; y < h; y++) {
      final a = w * math.min<int>(h - 1, y + radius + 1),
          b = w * math.max<int>(0, y - radius),
          k = y * w;
      for (int x = 0; x < w; x++) {
        out[k + x] = (row[x] + radius) ~/ size;
        row[x] += tmp[a + x] - tmp[b + x];
      }
    }
    src = out;
  }
  return out;
}

Float32List _toneCurve(
  Uint8List y,
  double fade,
  double exposure,
  double shadows,
  double lights,
  double contrast,
) {
  double black = 0, white = 255;
  if (fade > 0) {
    // Use robust tails and limit the stretch on nearly blank scans.
    final hist = Uint32List(256);
    for (final v in y) {
      hist[v]++;
    }
    int b = 0, f = 255;
    double cut = y.length * .008;
    while (b < 255 && (cut -= hist[b]) >= 0) {
      b++;
    }
    cut = y.length * .008;
    while (f > 0 && (cut -= hist[f]) >= 0) {
      f--;
    }
    final range = ((f - b - 8) / 45).clamp(0.0, 1.0);
    black = (b - 5).clamp(0, 60) * range * fade;
    white = 255 - (250 - f).clamp(0, 45) * range * fade;
  }
  final lut = Float32List(256);
  final gain = math.pow(2, 1.65 * exposure).toDouble();
  for (int i = 0; i < 256; i++) {
    double x = ((i - black) / (white - black)).clamp(0.0, 1.0);
    if (exposure != 0) x *= math.sqrt(gain / (1 + (gain - 1) * x * x));
    final hi = x * x * (3 - 2 * x), lo = 1 - hi;
    x +=
        .38 *
        (shadows * lo * (.21 + x) * (1 - x) + lights * hi * (1.21 - x) * x);
    x += (x - .5) * (.73 * contrast + .14 * fade) * (.35 + 2.6 * x * (1 - x));
    lut[i] = 255 * x.clamp(0.0, 1.0) - i;
  }
  return lut;
}

void _finish(Uint8List p, int w, int h, Map<String, double> o) {
  double value(String key, [double min = -1]) =>
      ((o[key] ?? 0) / 100).clamp(min, 1.0);
  final exposure = value('exposure'), contrast = value('contrast');
  final lights = value('highlights'), shadows = value('shadows');
  final temp = value('temperature'), tint = value('tint');
  final saturation = value('saturation'), vibrance = value('vibrance');
  final clarity = value('clarity'),
      sharp = value('sharp', 0),
      deblur = value('deblur', 0);
  final denoise = value('denoise', 0),
      scratch = value('scratch', 0),
      fade = value('fade', 0);
  final detail = clarity != 0 || sharp > 0 || deblur > 0;
  final color =
      temp != 0 || tint != 0 || saturation != 0 || vibrance != 0 || fade > 0;
  final tone =
      contrast != 0 || exposure != 0 || lights != 0 || shadows != 0 || fade > 0;
  final clean = denoise > 0 || scratch > 0;
  if (!tone && !detail && !color && !clean) return;
  final n = w * h;
  final luma = Uint8List(n);
  _luma(p, luma);
  if (clean) {
    _clean(p, w, h, luma, scratch, denoise);
    if (!tone && !detail && !color) return;
    _luma(p, luma);
  }
  final lut = _toneCurve(luma, fade, exposure, shadows, lights, contrast);
  Uint8List? local, mid;
  if (clarity != 0 || deblur > 0) {
    final tmp = Uint8List(n), edge = math.max(w, h);
    if (clarity != 0) {
      local = _blur(luma, w, h, math.max(3, (edge * .009).round()), tmp);
    }
    if (deblur > 0) {
      mid = _blur(luma, w, h, (edge * .00125).round().clamp(1, 3), tmp);
    }
  }
  final red = 30 * temp + 18 * tint,
      green = -5 * temp - 7 * tint,
      blue = -40 * temp + 17 * tint;
  for (int i = 0, k = 0; i < n; i++, k += 4) {
    double r = p[k].toDouble(),
        g = p[k + 1].toDouble(),
        b = p[k + 2].toDouble();
    final y = luma[i];
    var delta = lut[y];
    if (local != null) {
      final c = y - local[i];
      delta += clarity * c * .88 / (1 + c.abs() * .032);
    }
    if (sharp > 0 || mid != null) {
      final left = i % w > 0 ? i - 1 : i, right = i % w == w - 1 ? i : i + 1;
      final u = i >= w ? i - w : i, d = i < n - w ? i + w : i;
      final high = y - .25 * (luma[left] + luma[right] + luma[u] + luma[d]);
      final coarse = mid == null ? 0 : y - mid[i];
      final gain = sharp * high * 1.12 + deblur * (coarse * .97 - high * .24);
      final v = gain.abs();
      delta += gain * (v / (v + 1.8)) / (1 + .04 * v);
    }
    if (color) {
      final t = .25 + .75 * (y / 255) * (2 - y / 255);
      r += t * red;
      g += t * green;
      b += t * blue;
      final spread = math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
      final s = math.max(
        0.0,
        (1 + saturation) *
            (1 + vibrance * (1 - math.min(1.0, spread / 218)) + .14 * fade),
      );
      final neutral = (54 * r + 183 * g + 19 * b) / 256;
      r = neutral + (r - neutral) * s;
      g = neutral + (g - neutral) * s;
      b = neutral + (b - neutral) * s;
    }
    p[k] = _byte(r + delta);
    p[k + 1] = _byte(g + delta);
    p[k + 2] = _byte(b + delta);
  }
}
