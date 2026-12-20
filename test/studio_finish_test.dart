import 'dart:typed_data';

import 'package:aeternia/restoration_service.dart';
import 'package:aeternia/studio_finish.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Uint8List scan;
  late RestorationResult base;
  setUpAll(() {
    // The same scan without and with a 1 px matte on each side.
    final source = img.Image(width: 10, height: 8);
    for (final p in source) {
      p.setRgb(30 + p.x * 14, 45 + p.y * 16, 124 + p.x * 3 - p.y * 9);
    }
    source.setPixelRgb(3, 3, 0, 0, 0);
    scan = img.encodePng(source);
    final framed = img.Image(width: 12, height: 8);
    img.fill(framed, color: img.ColorRgb8(20, 22, 21));
    img.compositeImage(framed, source, dstX: 1);
    base = RestorationResult(
      png: img.encodePng(framed),
      width: 12,
      height: 8,
      contentWidth: 10,
      contentHeight: 8,
      detail: 0,
      style: 0,
      strength: 1,
      tone: true,
      elapsedMs: 0,
      rssDeltaBytes: 0,
      held: 0,
      total: 0,
      coreMs: 0,
      aiMs: 0,
      label: '',
      note: '',
    );
  });
  (int, int, int) rgb(img.Image image, int x, int y) {
    final p = image.getPixel(x, y);
    return (p.r.toInt(), p.g.toInt(), p.b.toInt());
  }

  test(
    'Zero edits keep both source buffers. Cancellation discards stale work.',
    () async {
      final empty = await finishPhoto(scan, base, {'contrast': 0}, qhd: false);
      expect(empty.before, same(scan));
      expect(empty.after, same(base.png));
      expect(empty.beforePadded, isFalse);
      await expectLater(
        finishPhoto(
          scan,
          base,
          {'turns': 1},
          qhd: false,
          cancelled: () => true,
        ),
        throwsA(isA<RestorationCancelled>()),
      );
    },
  );
  test('The 14 adjustments match the Studio reference and leave padding alone', () async {
    final old = Uint8List.fromList(base.png);
    final edited = await finishPhoto(scan, base, const {
      'exposure': 23,
      'contrast': -13,
      'highlights': -40,
      'shadows': 21,
      'temperature': 43,
      'tint': -18,
      'saturation': -25,
      'vibrance': 45,
      'clarity': 34,
      'sharp': 31,
      'deblur': 43,
      'fade': 27,
      'denoise': 54,
      'scratch': 89,
    }, qhd: false);
    expect(base.png, orderedEquals(old));
    expect(edited.before, same(scan));
    final out = img.decodePng(edited.after)!;
    expect(rgb(out, 0, 2), (20, 22, 21));
    expect(rgb(out, 11, 6), (20, 22, 21));
    // RGB reference samples from the HTML prototype, including the dark speck.
    expect(rgb(out, 1, 0), (35, 45, 114));
    expect(rgb(out, 3, 2), (70, 83, 108));
    expect(rgb(out, 4, 3), (78, 91, 90));
    expect(rgb(out, 5, 3), (103, 102, 105));
    expect(rgb(out, 7, 3), (132, 101, 110));
    expect(rgb(out, 9, 6), (159, 149, 86));
    expect(rgb(out, 10, 7), (175, 167, 84));
  });
  test(
    'Rotate and mirror preserve bounds, placement and before/after alignment',
    () async {
      final rotated = await finishPhoto(scan, base, {'turns': 1}, qhd: false);
      expect((rotated.width, rotated.height), (8, 12));
      expect((rotated.contentWidth, rotated.contentHeight), (8, 10));
      expect(rotated.beforePadded, isTrue);
      expect(rotated.before, orderedEquals(rotated.after));
      final out = img.decodePng(rotated.after)!;
      expect(rgb(out, 0, 0), (20, 22, 21));
      expect(rgb(out, 0, 1), (30, 157, 61));
      final mirrored = await finishPhoto(scan, base, {
        'turns': 1,
        'mirror': 1,
      }, qhd: false);
      expect(rgb(img.decodePng(mirrored.after)!, 0, 1), (30, 45, 124));
    },
  );
  test(
    'Pan, zoom, crop and perspective use one projection on both sides',
    () async {
      final cropped = await finishPhoto(scan, base, {
        'shape': 1,
        'zoom': 80,
        'offsetX': -.6,
        'offsetY': .3,
        'horizontal': 95,
        'vertical': -100,
      }, qhd: false);
      expect((cropped.contentWidth, cropped.contentHeight), (8, 8));
      expect(cropped.before, orderedEquals(cropped.after));
      final out = img.decodePng(cropped.after)!;
      expect(rgb(out, 1, 5), (20, 22, 21));
      expect(rgb(out, 2, 5), isNot((20, 22, 21)));
      expect(rgb(out, 9, 5), isNot((20, 22, 21)));
      expect(rgb(out, 10, 5), (20, 22, 21));
    },
  );
  test(
    'Original-only edits keep the quick preview out of the QHD export',
    () async {
      final preview = await finishPhoto(
        scan,
        null,
        {'saturation': -100},
        qhd: true,
        quick: true,
      );
      expect(preview.width, 760);
      final full = await finishPhoto(scan, null, {
        'saturation': -100,
      }, qhd: true);
      expect((full.width, full.height), (2560, 1440));
      expect((full.contentWidth, full.contentHeight), (1800, 1440));
      final out = img.decodePng(full.after)!;
      expect((out.width, out.height), (2560, 1440));
      final (r, g, b) = rgb(out, 1280, 720);
      expect(g, r);
      expect(b, r);
    },
  );
}
