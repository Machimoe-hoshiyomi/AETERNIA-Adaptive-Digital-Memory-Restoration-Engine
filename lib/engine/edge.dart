import 'dart:math' as math;
import 'dart:typed_data';

/// Computes the correction at the reference gain, plus an independent
/// edge-only component. Neither output aliases the caller's RGBA input.
({Float32List field, Float32List boost}) structure83(
  Uint8List base,
  int w,
  int h,
  double noise,
  int style,
) {
  _check(base, w, h);
  if (!noise.isFinite || noise < 0) throw ArgumentError.value(noise, 'noise');
  final n = w * h;
  final field = Float32List(n), boost = Float32List(n);
  if (w >= 9 && h >= 9) {
    // The eight iterations expand support by 48 rows. Two smoothing
    // passes then require up to another three rows. Reuse buffers across
    // overlapping strips, committing only interior rows to the output.
    const rows = 512, halo = 52;
    final scratch = _Strip(w, math.min(h, rows + 2 * halo));
    for (var row = 0; row < h; row += rows) {
      final start = math.max(0, row - halo), stop = math.min(h, row + rows);
      final end = math.min(h, stop + halo);
      scratch.compute(base, start * w, end - start, noise, style == 0);
      field.setRange(row * w, stop * w, scratch.field, (row - start) * w);
      boost.setRange(row * w, stop * w, scratch.boost, (row - start) * w);
    }
  }
  return (field: field, boost: boost);
}

void _check(Uint8List bytes, int w, int h) {
  if (w < 1 || h < 1 || bytes.length != 4 * w * h) {
    throw ArgumentError('Expected a positive size and RGBA8 data.');
  }
}

final _exp208 = _weights(208);
final _exp220 = _weights(220);
Float32List _weights(int den) {
  final lut = Float32List(256);
  for (var i = 0; i < 256; ++i) {
    lut[i] = math.exp(-i * i / den);
  }
  return lut;
}

class _Strip {
  final int w;
  final Float32List x, y, temp, fine, mid, broad, grain, err, ax, ay;
  Float32List get field => err;
  Float32List get boost => grain;

  _Strip(this.w, int rows)
    : x = Float32List(w * rows),
      y = Float32List(w * rows),
      temp = Float32List(w * rows),
      fine = Float32List(w * rows),
      mid = Float32List(w * rows),
      broad = Float32List(w * rows),
      grain = Float32List(w * rows),
      err = Float32List(w * rows),
      ax = Float32List(w * rows),
      ay = Float32List(w * rows);

  void compute(Uint8List base, int offset, int h, double noise, bool soft) {
    final n = w * h;
    for (var i = 0, p = 4 * offset; i < n; ++i, p += 4) {
      y[i] = x[i] = (77 * base[p] + 150 * base[p + 1] + 29 * base[p + 2]) / 256;
    }
    _blur(y, fine, temp, w, h);
    _smooth(fine, mid, temp, w, h, 3);
    _smooth(mid, broad, temp, w, h, 6);
    _smooth(broad, broad, temp, w, h, 5);
    _smooth(y, err, temp, w, h, 1);
    for (var i = 0; i < n; i++) {
      grain[i] = (y[i] - err[i]).abs();
    }
    _smooth(grain, grain, temp, w, h, 2);

    // Regularized Landweber iterations.
    for (var it = 0; it < 8; it++) {
      if (it == 0) {
        err.setRange(0, n, fine);
      } else {
        _blur(x, err, temp, w, h);
      }
      for (var i = 0; i < n; i++) {
        err[i] = y[i] - err[i];
      }
      _blur(err, err, temp, w, h);
      for (var i = 0; i < n; i++) {
        x[i] += 1.67 * err[i] + .043 * (y[i] - x[i]);
      }
    }
    ax.fillRange(0, n, 0);
    ay.fillRange(0, n, 0);
    err.fillRange(0, n, 0);
    for (var j = 1; j < h - 1; j++) {
      for (var i = j * w + 1; i < (j + 1) * w - 1; i++) {
        final u = (fine[i + 1] - fine[i - 1]) * .5,
            v = (fine[i + w] - fine[i - w]) * .5;
        ax[i] = u * u - v * v;
        ay[i] = 2 * u * v;
        err[i] = u * u + v * v;
      }
    }
    for (final f in [ax, ay, err]) {
      _smooth(f, f, temp, w, h, 2);
      _smooth(f, f, temp, w, h, 1);
    }

    // Once each tensor has been read, its horizontal component becomes
    // a temporary buffer for the positive detail response.
    final floor = 1.9 + .12 * math.min(10.0, noise);
    final radius = soft ? 18.0 : 33.0;
    final offsets = [
      -2,
      2,
      -2 * w,
      2 * w,
      -2 * w - 2,
      2 * w + 2,
      2 * w - 2,
      -2 * w + 2,
    ];
    for (var j = 0, i = 0; j < h; j++) {
      for (var k = 0; k < w; k++, i++) {
        if (j < 3 || j >= h - 3 || k < 3 || k >= w - 3) {
          x[i] = 0;
          ax[i] = 0;
          continue;
        }
        final v = y[i], a = fine[i], m = mid[i], g = grain[i];
        final energy = err[i];
        final anis = math.min(
          1.0,
          math.sqrt(ax[i] * ax[i] + ay[i] * ay[i]) / (energy + .015),
        );
        final snr = floor + .68 * g;
        final useful = energy / (energy + snr * snr);
        final orientation = anis * anis;
        final edgeX = fine[i + 1] - fine[i - 1],
            edgeY = fine[i + w] - fine[i - w];
        final direct = (edgeX * edgeX + edgeY * edgeY) * .25;
        final central = direct / (direct + .35 * energy + 1);
        final focus = direct / (direct + snr * snr * 2.45 + 6);
        final support =
            useful * (.09 + .38 * orientation + .53 * anis) +
            .86 * focus * (1 - anis) * useful;
        final softEdge = 1 / (1 + direct / 550);
        final shape = direct + energy;
        final emphasis = shape / (shape + 85 + 4 * g * g);
        final strengthGate = .58 + 1.33 * emphasis;
        final gate =
            support *
            strengthGate *
            (.62 + .74 * central) *
            (.65 + .35 * softEdge) /
            (1 + .005 * g * g);
        final inverse = x[i] - v;
        final raw =
            gate *
            ((soft ? 2.12 : 2.65) * inverse + (soft ? .40 : 1.04) * (a - m));
        final lift =
            (soft ? .16 : .62) *
            (m - broad[i]) *
            (.06 + .94 * support) *
            (.55 + 1.12 * emphasis);
        final d = raw / (1 + raw.abs() / radius) + lift / (1 + lift.abs() / 8);
        var qmin = v, qmax = v;
        for (var d = 0; d < 8; d++) {
          final value = y[i + offsets[d]];
          if (value < qmin) qmin = value;
          if (value > qmax) qmax = value;
        }
        final margin = .45 + (soft ? 1.0 : 1.8) * support;
        final room = margin + (d < 0 ? v - qmin : qmax - v);
        final r = d / room;
        final edge = d / math.sqrt(1 + r * r);
        final micro = v - a;
        final strength = (soft ? .63 : .49) * (1 - support);
        final calm =
            strength * micro / (1 + micro * micro / 275) +
            (.22 + .16 * (soft ? 1 : 0)) *
                (1 - support) *
                (a - m) /
                (1 + (a - m) * (a - m) / 72);
        final dist = math.min(
          math.min(j - 2, h - 3 - j),
          math.min(k - 2, w - 3 - k),
        );
        final blend = math.min(1.0, dist * .33333);
        x[i] = (edge - calm) * blend;
        ax[i] = edge * blend;
      }
    }
    final near = [-w - 1, -w, -w + 1, -1, 1, w - 1, w, w + 1];
    final scale = soft ? .56 : .44;
    temp.fillRange(0, n, 0);
    fine.fillRange(0, n, 0);
    for (var j = 1; j < h - 1; j++) {
      for (var i = j * w + 1; i < (j + 1) * w - 1; i++) {
        final v = y[i], a = x[i];
        var num = 0.0, den = 2.0, boostDelta = 0.0;
        for (var d = 0; d < 8; d++) {
          final p = i + near[d],
              diff = y[p] - v,
              weight = _exp208[diff.abs().toInt()];
          num += weight * (x[p] - a + diff);
          den += weight;
          boostDelta += weight * (ax[p] - ax[i]);
        }
        temp[i] = a + scale * num / den;
        fine[i] = ax[i] + scale * boostDelta / den;
      }
    }

    field.setRange(0, n, temp);
    boost.setRange(0, n, fine);
    if (w >= 11 && h >= 11) _reduceSpecks(h, soft);
  }

  void _reduceSpecks(int h, bool soft) {
    final l = y, g = x, mu = mid;
    final f = temp, bf = fine;
    final out = field, boostOut = boost;
    for (var j = 0, i = 0; j < h; j++) {
      for (var k = 0; k < w; k++, i++) {
        g[i] = (j == 0 || j == h - 1 || k == 0 || k == w - 1)
            ? l[i]
            : (4 * l[i] +
                      2 * (l[i + 1] + l[i - 1] + l[i + w] + l[i - w]) +
                      l[i - w - 1] +
                      l[i - w + 1] +
                      l[i + w - 1] +
                      l[i + w + 1]) /
                  16;
      }
    }
    _smooth(g, mu, broad, w, h, 1);
    final d1 = [1, -1, w, -w, w - 1, -w + 1, w + 1, -w - 1];
    final all = [
      ...d1,
      2,
      -2,
      w * 2,
      -w * 2,
      w - 2,
      -w + 2,
      w + 2,
      -w - 2,
      w * 2 + 1,
      -w * 2 - 1,
      w * 2 - 1,
      -w * 2 + 1,
      2 * w + 2,
      -2 * w - 2,
      2 * w - 2,
      -2 * w + 2,
    ];
    final d4 = [
      4,
      -4,
      w * 4,
      -w * 4,
      3 * w - 3,
      -3 * w + 3,
      3 * w + 3,
      -3 * w - 3,
    ];
    final small = [2, -2, w * 2, -w * 2, w - 1, -w + 1, w + 1, -w - 1];
    for (var j = 4; j < h - 4; j++) {
      for (var i = j * w + 4; i < (j + 1) * w - 4; i++) {
        final m = mu[i], v = l[i], b = g[i], curr = f[i];
        final dx = mu[i + 1] - mu[i - 1], dy = mu[i + w] - mu[i - w];
        final flat = 1 / (1 + (dx * dx + dy * dy) / 110);
        final compact = math.max(
          _ring(l, i, d1),
          math.max(_ring(g, i, small), _ring(mu, i, d4)),
        );
        final uv = v - m, guard = 1 / (1 + uv * uv / 950);
        var sum = 0.0, total = 1.45, rel = 0.0, deltaBoost = 0.0;
        for (var k = 0; k < 24; k++) {
          final q = i + all[k];
          final dm = mu[q] - m, dl = l[q] - v;
          final u =
              (k < 8 ? 1.0 : .48) *
              _exp220[dm.abs().toInt()] /
              (1 + dl * dl / 2000);
          sum += u * (f[q] - curr + dl);
          rel += u * (f[q] - curr);
          total += u;
          deltaBoost += u * (bf[q] - bf[i]);
        }
        final local = b - m;
        final active =
            (local * local + curr * curr) / (local * local + curr * curr + 8);
        final rate = (soft ? .64 : .52) * (.35 + .14 * flat + .74 * active);
        final amount = math.min(.95, rate + .44 * compact);
        final step =
            amount * (sum / total) + (1 - amount) * .12 * (rel / total);
        final change = guard * step;
        final attenuation = 1 + change.abs() / 14;
        out[i] = math.max(-38.0, math.min(38.0, curr + change / attenuation));
        boostOut[i] =
            bf[i] +
            guard *
                (amount + (1 - amount) * .12) *
                deltaBoost /
                (total * attenuation);
      }
    }
  }
}

// An extreme relative to at least seven of eight neighbors is more likely
// to be a small speckle than a continuous edge.
double _ring(Float32List y, int i, List<int> ds) {
  var hi = -999.0, low = 999.0, hi2 = -999.0, low2 = 999.0;
  for (var k = 0; k < 8; k++) {
    final v = y[i + ds[k]];
    if (v < low) {
      low2 = low;
      low = v;
    } else if (v < low2) {
      low2 = v;
    }
    if (v > hi) {
      hi2 = hi;
      hi = v;
    } else if (v > hi2) {
      hi2 = v;
    }
  }
  final mid = y[i];
  final u = math.max(0.0, math.max(mid - hi2, low2 - mid));
  return u * u / (u * u + 6);
}

void _blur(Float32List src, Float32List dst, Float32List temp, int w, int h) {
  final n = w * h;
  for (var j = 0, k = 0; j < h; j++, k += w) {
    for (var i = 0; i < 3; i++) {
      temp[k + i] = src[k + i];
      temp[k + w - i - 1] = src[k + w - i - 1];
    }
    for (var i = k + 3; i < k + w - 3; ++i) {
      temp[i] =
          (20 * src[i] +
              15 * (src[i - 1] + src[i + 1]) +
              6 * (src[i - 2] + src[i + 2]) +
              src[i - 3] +
              src[i + 3]) /
          64;
    }
  }
  dst.setRange(0, 3 * w, temp);
  dst.setRange(n - 3 * w, n, temp, n - 3 * w);
  for (var i = 3 * w; i < n - 3 * w; ++i) {
    dst[i] =
        (20 * temp[i] +
            15 * (temp[i - w] + temp[i + w]) +
            6 * (temp[i - 2 * w] + temp[i + 2 * w]) +
            temp[i - 3 * w] +
            temp[i + 3 * w]) /
        64;
  }
}

void _smooth(
  Float32List src,
  Float32List dst,
  Float32List temp,
  int w,
  int h,
  int rad,
) {
  final k = 2 * rad + 1;
  for (var y = 0; y < h; y++) {
    final row = y * w;
    var v = src[row] * (rad + 1);
    for (var x = 1; x <= rad; x++) {
      v += src[row + math.min(w - 1, x)];
    }
    for (var x = 0; x < w; x++) {
      temp[row + x] = v / k;
      v +=
          src[row + math.min(w - 1, x + rad + 1)] -
          src[row + math.max(0, x - rad)];
    }
  }
  // Accumulate vertical sums in row order to avoid striding through RAM
  // by a full image width for every pixel.
  final sums = Float64List(w);
  for (var x = 0; x < w; x++) {
    var v = temp[x] * (rad + 1);
    for (var y = 1; y <= rad; y++) {
      v += temp[x + math.min(h - 1, y) * w];
    }
    sums[x] = v;
  }
  for (var y = 0; y < h; y++) {
    final next = math.min(h - 1, y + rad + 1) * w,
        prev = math.max(0, y - rad) * w;
    for (var x = 0; x < w; x++) {
      dst[x + y * w] = sums[x] / k;
      sums[x] += temp[x + next] - temp[x + prev];
    }
  }
}

/// Exact JS-compatible gain and highlight/shadow guards, including
/// rounding half-way signed corrections toward positive infinity.
Uint8List adjust83(
  Uint8List base,
  Float32List field,
  Float32List boost,
  int amount,
) {
  if (field.length != boost.length || base.length != 4 * field.length) {
    throw ArgumentError('Correction fields must match the RGBA image.');
  }
  final out = Uint8List.fromList(base);
  final gain = math.min(1.5, math.max(0.0, amount / 100));
  for (var i = 0, p = 0; i < field.length; i++, p += 4) {
    var d = field[i] + (gain - 1) * boost[i];
    if (d.abs() < .5) continue;
    if (d > 0) {
      final high = math.max(base[p], math.max(base[p + 1], base[p + 2]));
      d = math.min(d, math.max(0.0, (249 - high) * .56));
    } else {
      final low = math.min(base[p], math.min(base[p + 1], base[p + 2]));
      d = math.max(d, math.min(0.0, (6 - low) * .56));
    }
    final e = (d + .5).floor();
    out[p] += e;
    out[p + 1] += e;
    out[p + 2] += e;
  }
  return out;
}

/// Fits the content only. The output frame and its padding are separate.
/// An identity fit returns the input without allocating another image.
Uint8List align07(Uint8List bytes, int w, int h, int W, int H) {
  _check(bytes, w, h);
  if (W < 1 || H < 1) {
    throw ArgumentError('Destination dimensions must be positive.');
  }
  if (w == W && h == H) return bytes;
  if (w > W || h > H) return _shrink(bytes, w, h, W, H);
  final ax = _Axis(w, W), ay = _Axis(h, H), out = Uint8List(W * H * 4);
  final rows = List.generate(4, (_) => Float32List(3 * W)),
      keys = [-1, -1, -1, -1];
  Float32List scan(int y) {
    final slot = y % 4, row = rows[slot];
    if (keys[slot] == y) return row;
    keys[slot] = y;
    for (var x = 0, k = 0; x < W; x++, k += 3) {
      final i = ax.index[x], t = ax.f[x];
      final b = 4 * (y * w + i),
          a = b - (i > 0 ? 4 : 0),
          c = b + (i + 1 < w ? 4 : 0),
          d = c + (i + 2 < w ? 4 : 0);
      for (var j = 0; j < 3; j++) {
        row[k + j] = _cubic(
          bytes[a + j].toDouble(),
          bytes[b + j].toDouble(),
          bytes[c + j].toDouble(),
          bytes[d + j].toDouble(),
          t,
        );
      }
    }
    return row;
  }

  for (var y = 0, p = 0; y < H; y++) {
    final i = ay.index[y], t = ay.f[y];
    final a = scan(math.max(0, i - 1)),
        b = scan(i),
        c = scan(math.min(h - 1, i + 1)),
        d = scan(math.min(h - 1, i + 2));
    for (var k = 0; k < W * 3; k += 3, p += 4) {
      for (var ch = 0; ch < 3; ch++) {
        final m = k + ch;
        out[p + ch] = _byteEven(_cubic(a[m], b[m], c[m], d[m], t));
      }
      out[p + 3] = 255;
    }
  }
  return out;
}

class _Axis {
  final Int32List index;
  final Float32List f;
  _Axis(int n, int k) : index = Int32List(k), f = Float32List(k) {
    for (var j = 0; j < k; j++) {
      final pos = math.min(n - 1.0, math.max(0.0, (j + .5) * n / k - .5));
      index[j] = pos.floor();
      f[j] = pos - index[j];
    }
  }
}

@pragma('vm:prefer-inline')
double _cubic(double a, double b, double c, double d, double t) {
  final s =
      b +
      .5 *
          t *
          (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)));
  return math.max(math.min(b, c), math.min(math.max(b, c), s));
}

// JS Uint8ClampedArray rounds midpoint values to the nearest even integer.
@pragma('vm:prefer-inline')
int _byteEven(double value) {
  final a = value.floor(), fraction = value - a;
  return fraction > .5 || (fraction == .5 && a.isOdd) ? a + 1 : a;
}

// Exact area reduction when at least one axis is halved. Using integer
// overlap lengths preserves both border pixels for odd input dimensions.
// Smaller reductions use pixel-centered bilinear sampling.
Uint8List _shrink(Uint8List bytes, int w, int h, int W, int H) {
  if (w >= 2 * W || h >= 2 * H) {
    final tw = math.min(w, W), th = math.min(h, H);
    final small = Uint8List(tw * th * 4), den = w * h, half = den ~/ 2;
    for (var j = 0, p = 0; j < th; j++) {
      final top = j * h, bottom = top + h, y0 = top ~/ th;
      for (var i = 0; i < tw; i++, p += 4) {
        final left = i * w, right = left + w, x0 = left ~/ tw;
        var r = 0, g = 0, b = 0;
        for (var y = y0; y * th < bottom; y++) {
          final dy =
              math.min<int>(bottom, (y + 1) * th) - math.max<int>(top, y * th);
          for (var x = x0; x * tw < right; x++) {
            final dx =
                math.min<int>(right, (x + 1) * tw) -
                math.max<int>(left, x * tw);
            final q = 4 * (y * w + x), weight = dx * dy;
            r += bytes[q] * weight;
            g += bytes[q + 1] * weight;
            b += bytes[q + 2] * weight;
          }
        }
        small[p] = (r + half) ~/ den;
        small[p + 1] = (g + half) ~/ den;
        small[p + 2] = (b + half) ~/ den;
        small[p + 3] = 255;
      }
    }
    bytes = small;
    w = tw;
    h = th;
  }
  if (w == W && h == H) return bytes;
  final ax = _Axis(w, W), ay = _Axis(h, H), out = Uint8List(W * H * 4);
  for (var y = 0, p = 0; y < H; y++) {
    final i = ay.index[y], t = ay.f[y], dy = i + 1 < h ? 4 * w : 0;
    for (var x = 0; x < W; x++, p += 4) {
      final j = ax.index[x],
          f = ax.f[x],
          a = 4 * (i * w + j),
          b = a + (j + 1 < w ? 4 : 0);
      for (var ch = 0; ch < 3; ch++) {
        final top = bytes[a + ch] * (1 - f) + bytes[b + ch] * f;
        final bottom = bytes[a + dy + ch] * (1 - f) + bytes[b + dy + ch] * f;
        out[p + ch] = (top * (1 - t) + bottom * t + .5).floor();
      }
      out[p + 3] = 255;
    }
  }
  return out;
}
