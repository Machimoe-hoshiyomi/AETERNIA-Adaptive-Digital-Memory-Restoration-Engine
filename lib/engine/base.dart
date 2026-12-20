// Base pass of the AETERNIA I restoration engine.
// Direct RGBA implementation of the 0.6 tone and 0.5 denoise stages.
import 'dart:math' as math;
import 'dart:typed_data';

/// Process opaque RGBA8. The returned image owns its storage.
/// Input bytes stay unchanged for comparisons and model inference.
({Uint8List base, double noise, int hits, String action}) process06(
  Uint8List bytes,
  int w,
  int h,
  double strength,
  bool tone,
) {
  if (w < 3 ||
      h < 3 ||
      w > bytes.length ~/ 4 ~/ h ||
      bytes.length != w * h * 4) {
    throw ArgumentError('Cần ảnh RGBA8 với mỗi cạnh từ 3 pixel trở lên.');
  }
  if (!strength.isFinite || strength < 0) {
    throw ArgumentError('Mức xử lý không hợp lệ.');
  }
  final noise = _noiseMedian(bytes, w, h);
  final range = _denoiseRange(noise, strength);
  final base = Uint8List.fromList(bytes);
  final hits = _filter(bytes, base, w, h, range, noise, strength);
  var action = '';
  if (tone) {
    action = _color06(base, w, h, strength);
    if (action.isEmpty) action = _treatTone(base, strength);
  }
  return (base: base, noise: noise.toDouble(), hits: hits, action: action);
}

// Each value follows ECMAScript ToUint8Clamp, including ties to even.
int _byte(double value) {
  if (value <= 0) return 0;
  if (value >= 255) return 255;
  final lower = value.toInt();
  final half = lower + .5;
  return value > half || (value == half && lower.isOdd) ? lower + 1 : lower;
}

int _atRank(List<int> hist, int rank) {
  for (var i = 0; i < hist.length; i++) {
    rank -= hist[i];
    if (rank <= 0) return i;
  }
  throw StateError('Histogram thiếu dữ liệu.');
}

int _rank(List<int> hist, int n, int percent) =>
    _atRank(hist, (n * percent + 99) ~/ 100);

// The noise histogram needs two scan lines, not a full luminance buffer.
int _noiseMedian(Uint8List bytes, int w, int h) {
  final diff = Uint32List(511);
  var top = Uint8List(w);
  var bottom = Uint8List(w);
  var i = w * 4;
  for (var y = 1; y < h; y++) {
    for (var x = 0; x < w; x++, i += 4) {
      bottom[x] =
          (77 * bytes[i] + 150 * bytes[i + 1] + 29 * bytes[i + 2] + 128) >> 8;
    }
    if (y > 1) {
      for (var x = 1; x < w - 1; x++) {
        diff[(top[x] - top[x + 1] - bottom[x] + bottom[x + 1]).abs()]++;
      }
    }
    final swap = top;
    top = bottom;
    bottom = swap;
  }
  return _rank(diff, (w - 2) * (h - 2), 50);
}

int _denoiseRange(int noise, double strength) {
  if (noise < 4) return 0;
  final limit = math.min(72, 5 * noise + 8);
  return math.min(90.0, math.max(1.0, limit * strength)).round();
}

// For a 3×3 pass the current row is updated in place. Keep its original
// neighbors here so output never propagates in the direction of scanning.
class _Rows {
  final Uint8List source;
  final Uint8List window;
  final int stride;
  _Rows(this.source, this.stride) : window = Uint8List(3 * stride) {
    window.setRange(0, 2 * stride, source);
  }
  void center(int row) {
    if (row > 1) window.setRange(0, 2 * stride, window, stride);
    window.setRange(2 * stride, 3 * stride, source, (row + 1) * stride);
  }
}

int _filter(
  Uint8List original,
  Uint8List pixels,
  int w,
  int h,
  int range,
  int noiseLevel,
  double strength,
) {
  if (w < 3 || h < 3 || pixels.length != w * h * 4 || range < 0 || range > 90) {
    throw ArgumentError('Thông số lọc RGBA không hợp lệ.');
  }
  final stride = w * 4;
  final offsets = <int>[
    -stride - 4,
    -stride,
    -stride + 4,
    -4,
    4,
    stride - 4,
    stride,
    stride + 4,
  ];
  final samples = List<int>.filled(8, 0);
  final candidates = <int>[];
  // Một đốm trên ảnh rất nhỏ không đủ để kết luận ảnh có mật độ đốm cao.
  final area = math.max(1024, w * h);
  var count = 0;

  // Đọc lân cận từ cùng một bản gốc để tránh lan truyền lỗi theo hướng quét.
  // Không sửa đường viền ngoài cùng. Giữ điểm có ít nhất hai láng giềng cùng sáng/tối,
  // ví dụ dây điện, nét chữ hoặc cạnh khung ảnh.
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final p = (y * w + x) * 4;
      final dark =
          original[p] <= 8 && original[p + 1] <= 8 && original[p + 2] <= 8;
      final light =
          original[p] >= 247 &&
          original[p + 1] >= 247 &&
          original[p + 2] >= 247;
      if (!dark && !light) continue;
      var matches = 0;
      for (var k = 0; k < 8; k++) {
        final j = p + offsets[k];
        final sum = original[j] + original[j + 1] + original[j + 2];
        // Bảo vệ nét mảnh bị nhiễu. Hai điểm cùng hướng ở hai phía
        // có thể khác cường độ nhưng vẫn thuộc cùng một nét.
        if (k < 4 && ((dark && sum <= 180) || (light && sum >= 585))) {
          final opposite = p - offsets[k];
          final across =
              original[opposite] +
              original[opposite + 1] +
              original[opposite + 2];
          if ((dark && across <= 180) || (light && across >= 585)) {
            matches = 2;
            break;
          }
        }
        if ((dark && sum <= 108) || (light && sum >= 657)) {
          matches++;
          if (matches > 1) break;
        }
      }
      if (matches > 1) continue;
      for (var c = 0; c < 3; c++) {
        for (var k = 0; k < 8; k++) {
          samples[k] = original[p + offsets[k] + c];
        }
        samples.sort();
        pixels[p + c] = (samples[3] + samples[4] + 1) >> 1;
      }
      count++;
      // Chỉ lưu vị trí để xét lại khi mật độ ứng viên dưới 1%.
      if (100 * count < area) candidates.add(p);
    }
  }

  // Với đốm thưa, tâm phải khác cả 8 láng giềng. Nền càng phức tạp
  // càng cần bằng chứng mạnh, để giữ đầu nét và vùng sáng trên biên.
  // Nới dần điều kiện đến 1%, sau đó dùng quy tắc đốm dày của v0.4.
  if (count > 0 && 100 * count < area) {
    final caution = (area - 100 * count) / area;
    final margin = strength < 1.0 ? 48 : (strength > 1.0 ? 24 : 36);
    for (final p in candidates) {
      final center = original[p] + original[p + 1] + original[p + 2];
      var low = 765;
      var high = 0;
      for (var k = 0; k < 8; k++) {
        final j = p + offsets[k];
        final value = original[j] + original[j + 1] + original[j + 2];
        low = math.min(low, value);
        high = math.max(high, value);
      }
      final gap = math.max(low - center, center - high);
      if (gap < caution * (3 * margin + (high - low) * 0.5)) {
        for (var c = 0; c < 3; c++) {
          pixels[p + c] = original[p + c];
        }
        count--;
      }
    }
  }
  if (range == 0) return count;
  // Đốm dày có thể đẩy chỉ số hạt lên cao. Đo lại sau bước khử đốm.
  if (count * 100 > w * h && _noiseMedian(pixels, w, h) < 4) {
    return count;
  }
  final rows = _Rows(pixels, stride);
  final stage = rows.window;
  // Với hạt liên tục, lấy trung bình có trọng số trên vùng màu gần giống.
  // So từng kênh giúp tách hai vùng màu có cùng độ sáng.
  final centerWeight = range;
  // Khi hạt nặng, không nhầm mọi dao động lớn với đường biên.
  final edgeLimit = (noiseLevel * 2 + 4).clamp(36, 54).toInt();
  for (var y = 1; y < h - 1; y++) {
    rows.center(y);
    for (var x = 1; x < w - 1; x++) {
      final dst = (y * w + x) * 4;
      final p = stride + x * 4;
      final r = stage[p];
      final g = stage[p + 1];
      final b = stage[p + 2];
      var sr = r * centerWeight;
      var sg = g * centerWeight;
      var sb = b * centerWeight;
      var total = centerWeight;
      var used = 0;
      var peak = 0;
      for (var k = 0; k < 8; k++) {
        final j = p + offsets[k];
        final dr = (stage[j] - r).abs();
        final dg = (stage[j + 1] - g).abs();
        final db = (stage[j + 2] - b).abs();
        final distance = math.max(dr, math.max(dg, db));
        peak = math.max(peak, distance);
        if (distance >= range) continue;
        final weight = range - distance;
        sr += weight * stage[j];
        sg += weight * stage[j + 1];
        sb += weight * stage[j + 2];
        total += weight;
        used++;
      }
      if (used < 3) continue;
      // Giảm trộn tại biên kể cả khi vẫn còn đủ hàng xóm gần màu.
      if (peak > edgeLimit) {
        final keep = total * 5;
        sr += r * keep;
        sg += g * keep;
        sb += b * keep;
        total += keep;
      }
      final half = total >> 1;
      pixels[dst] = (sr + half) ~/ total;
      pixels[dst + 1] = (sg + half) ~/ total;
      pixels[dst + 2] = (sb + half) ~/ total;
    }
  }
  return count;
}

// Require a strong, image-wide color cast with valid tonal support.
// Ignore scan borders and clipped shadows/highlights when estimating it.
String _color06(Uint8List rgba, int w, int h, double strength) {
  if (w < 16 || h < 16) return '';
  final xpad = (.035 * w).floor(), ypad = (.035 * h).floor();
  final hist = List<Uint32List>.generate(4, (_) => Uint32List(256));
  var n = 0, warm = 0, red = 0;
  for (var y = ypad; y < h - ypad; y++) {
    for (var x = xpad; x < w - xpad; x++) {
      final i = (y * w + x) * 4;
      if (rgba[i + 3] < 230) continue;
      final r = rgba[i],
          g = rgba[i + 1],
          b = rgba[i + 2],
          v = (77 * r + 150 * g + 29 * b + 128) >> 8;
      if (v < 22 || v >= 251) continue;
      if (r - b >= 75 && g - b >= 42 && r >= g - 6) warm++;
      if (r - g >= 29 && r - b >= 29) red++;
      hist[0][r]++;
      hist[1][g]++;
      hist[2][b]++;
      hist[3][v]++;
      n++;
    }
  }
  if (n < (w - 2 * xpad) * (h - 2 * ypad) * .45 ||
      (warm < n * .73 && red < n * .73)) {
    return '';
  }
  const fractions = [.005, .08, .5, .92, .995];
  final levels = [
    for (final channel in hist)
      [for (final t in fractions) _atRank(channel, (t * n).ceil())],
  ];
  final r = levels[0], g = levels[1], b = levels[2], v = levels[3];
  final orange = warm >= n * .73 && r[2] - b[2] >= 92 && g[2] - b[2] >= 54;
  final pink = red >= n * .73 && r[2] - g[2] >= 36 && (g[2] - b[2]).abs() < 25;
  if ((!orange && !pink) ||
      v[4] - v[0] < 64 ||
      levels.any((k) => k[3] - k[1] < 24)) {
    return '';
  }
  final amount = (.84 * strength).clamp(.15, 1.0);
  final frac = (v[2] - v[0]) / (v[4] - v[0]);
  final target = (frac + (orange ? 0.06 : 0)).clamp(.49, .77);
  final lut = List<Float32List>.generate(3, (channel) {
    final q = levels[channel], range = q[4] - q[0];
    final ratio = (q[2] - q[0]) / range;
    final gamma = (math.log(target) / math.log(ratio.clamp(.01, .99))).clamp(
      .72,
      1.38,
    );
    final z = Float32List(256);
    for (var x = 0; x < 256; x++) {
      final t = (x - q[0]) / range;
      z[x] = t < 0
          ? math.max(3.0, 32.0 + (x - q[0]) * .48)
          : t > 1
          ? math.min(252.0, 238.0 + (x - q[4]) * .48)
          : 32.0 + 206 * math.pow(t, gamma);
    }
    return z;
  });
  final channelWeight = orange ? 0.45 : .62;
  final grayWeight = orange ? 0.55 : .38;
  const cast = [18.0, -1.0, -10.0];
  for (var i = 0; i < rgba.length; i += 4) {
    final a = lut[0][rgba[i]], b = lut[1][rgba[i + 1]], c = lut[2][rgba[i + 2]];
    final m = .299 * a + .587 * b + .114 * c;
    final normalized = math.min(1.0, m / 245);
    final warmBias = orange ? 1 - normalized * normalized : 0.0;
    for (var k = 0; k < 3; k++) {
      final old = rgba[i + k];
      rgba[i + k] = _byte(
        old +
            amount *
                (channelWeight * lut[k][old] +
                    grayWeight * m +
                    cast[k] * warmBias -
                    old),
      );
    }
  }

  if (!orange) return 'Giảm ám đỏ';
  final stride = 4 * w;
  final rows = _Rows(rgba, stride);
  final src = rows.window;
  for (var y = 1; y < h - 1; y++) {
    rows.center(y);
    for (var x = 1; x < w - 1; x++) {
      final dst = y * stride + x * 4;
      final i = stride + x * 4;
      var rr = 0.0, gg = 0.0, bb = 0.0, nw = 0.0;
      final center = (src[i] + 2 * src[i + 1] + src[i + 2]) * .25;
      for (var dy = -stride; dy <= stride; dy += stride) {
        for (var k = i + dy - 4; k <= i + dy + 4; k += 4) {
          final diff = ((src[k] + 2 * src[k + 1] + src[k + 2]) * .25 - center)
              .abs();
          if (diff > 38) continue;
          final weight = 39 - diff;
          rr += src[k] * weight;
          gg += src[k + 1] * weight;
          bb += src[k + 2] * weight;
          nw += weight;
        }
      }
      final bias = (center - (rr + 2 * gg + bb) * .25 / nw) * .38;
      rgba[dst] = _byte(src[i] + amount * .8 * (rr / nw + bias - src[i]));
      rgba[dst + 1] = _byte(
        src[i + 1] + amount * .8 * (gg / nw + bias - src[i + 1]),
      );
      rgba[dst + 2] = _byte(
        src[i + 2] + amount * .8 * (bb / nw + bias - src[i + 2]),
      );
    }
  }
  return 'Giảm ám cam';
}

// Detect faded midtones, underexposure, or a reliable weak warm cast.
// These mutually exclusive branches ensure only one transform is applied.
String _treatTone(Uint8List p, double strength) {
  final hist = Uint32List(256), cast = Uint32List(257), bands = Uint32List(4);
  var candidates = 0, sum = 0;
  final n = p.length ~/ 4;
  for (var i = 0; i < p.length; i += 4) {
    final r = p[i], g = p[i + 1], b = p[i + 2];
    final y = (77 * r + 150 * g + 29 * b + 128) >> 8;
    hist[y]++;
    sum += y;
    final diff = r - b;
    if (y >= 24 &&
        y <= 232 &&
        diff.abs() <= 112 &&
        (r + b - 2 * g).abs() <= 14) {
      cast[diff + 128]++;
      bands[y >> 6]++;
      candidates++;
    }
  }
  final low = _rank(hist, n, 2), high = _rank(hist, n, 98);
  final span = high - low, mid = sum / n;
  if (span < 35) return '';
  final dim = high < 192 && low < 24 && mid < 112;
  final faded =
      !dim && low > 22 && high < 235 && span < 172 && mid > 72 && mid < 185;
  final amount = math.min(1.0, strength);
  if (!dim && !faded) {
    final supported = bands.where((v) => v > n * .012).length;
    if (supported >= 2 && candidates >= n * .08) {
      final median = _rank(cast, candidates, 50) - 128;
      final spread = _rank(cast, candidates, 75) - _rank(cast, candidates, 25);
      if (median >= 14 && median <= 76 && spread <= 50) {
        final shift = math.min(32.0, median * .43) * amount;
        final red = Uint8List(256), blue = Uint8List(256);
        for (var v = 0; v < 256; v++) {
          red[v] = ((v - shift - 128) + 128).round().clamp(0, 255);
          blue[v] = ((v + shift - 128) + 128).round().clamp(0, 255);
        }
        for (var i = 0; i < p.length; i += 4) {
          p[i] = red[p[i]];
          p[i + 2] = blue[p[i + 2]];
        }
      }
    }
    // As in process06, a weak cast pass has no separate action label.
    return '';
  }
  final gain = dim ? 1.0 + (math.min(1.65, 232 / high) - 1.0) * amount : 1.0;
  final contrast = faded
      ? 1.0 + (math.min(1.7, 214 / span) - 1.0) * amount
      : 1.0;
  if (gain <= 1 && contrast <= 1) return '';
  final lut = Uint8List(256);
  for (var v = 0; v < 256; v++) {
    var t = v / 255;
    if (gain > 1) {
      final k = .46 / gain;
      t = t <= k
          ? gain * t
          : .46 + .54 * (1 - math.pow((1 - t) / (1 - k), gain * (1 - k) / .54));
    }
    if (contrast > 1) t += 4 * (contrast - 1) * (t - .5) * t * (1 - t) * .68;
    lut[v] = _byte(255 * t);
  }
  for (var i = 0; i < p.length; i += 4) {
    p[i] = lut[p[i]];
    p[i + 1] = lut[p[i + 1]];
    p[i + 2] = lut[p[i + 2]];
  }
  return gain > 1
      ? 'Nâng vùng tối, giữ vùng sáng'
      : 'Tăng tương phản nhẹ ở vùng trung gian';
}
