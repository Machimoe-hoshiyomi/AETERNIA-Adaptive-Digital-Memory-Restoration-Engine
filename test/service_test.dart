import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aeternia/restoration_service.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const native = bool.fromEnvironment('TEST_NATIVE_AI');
  const timeout = Timeout(Duration(minutes: 2));
  late Uint8List photo;
  late Uint8List crop;
  late Uint8List small;
  setUpAll(() async {
    photo = Uint8List.sublistView(
      await rootBundle.load('assets/mark_i/14.jpg'),
    );
    final original = img.decodeJpg(photo)!;
    final tile = img.copyCrop(
      original,
      x: original.width ~/ 2 - 128,
      y: original.height ~/ 2 - 128,
      width: 256,
      height: 256,
    );
    crop = img.encodePng(tile);
    small = img.encodePng(
      img.copyCrop(tile, x: 64, y: 64, width: 128, height: 128),
    );
  });

  test(
    'All offline Mark I models are included in the Flutter bundle',
    () async {
      const sizes = {'dn': 62448376, 'deb': 38307724, 'sr': 3549000};
      for (final entry in sizes.entries) {
        final path = 'assets/mark_i/${entry.key}.tflite';
        final weights = await rootBundle.load(path);
        expect(weights.lengthInBytes, entry.value, reason: path);
        expect(
          ascii.decode(Uint8List.sublistView(weights, 4, 8)),
          'TFL3',
          reason: path,
        );
      }
    },
  );

  test(
    'Automatic portrait restoration preserves input, layout and settings',
    () async {
      final before = Uint8List.fromList(photo);
      final result = await restorePhoto(photo);
      expect(photo, orderedEquals(before));
      expect(result.width, 1080);
      expect(result.height, 1920);
      expect(result.detail, inInclusiveRange(0, 80));
      expect(result.style, anyOf(0, 1));
      expect(result.strength, isIn([.55, 1.0, 1.35]));
      expect(result.label, isNotEmpty);
      expect(result.steps, hasLength(3));
      expect(result.steps, everyElement(contains('Đã bỏ qua')));
      expect(result.recommended, contains('sr'));
      expect(result.note, isNotEmpty);
      expect(result.coreMs, greaterThan(0));
      expect(result.elapsedMs, greaterThanOrEqualTo(result.coreMs));
      expect(result.rssDeltaBytes, greaterThanOrEqualTo(0));
      expect((result.aiMs, result.total, result.held), (0, 0, 0));
      final image = img.decodePng(result.png)!;
      expect((image.width, image.height), (1080, 1920));
      final border = image.getPixel(0, 0);
      expect((border.r, border.g, border.b, border.a), (20, 22, 21, 255));
      final face = image.getPixel(image.width ~/ 2, image.height ~/ 2);
      expect(face.a, 255);
      expect((face.r, face.g, face.b), isNot((20, 22, 21)));
    },
    timeout: timeout,
  );

  test('Manual mode exports QHD and honors all selected values', () async {
    final result = await restorePhoto(
      crop,
      qhd: true,
      detail: 150,
      tone: false,
      strength: .55,
      style: 0,
    );
    expect(
      (result.detail, result.tone, result.strength, result.style),
      (150, false, .55, 0),
    );
    expect((result.width, result.height), (2560, 1440));
    final image = img.decodePng(result.png)!;
    expect((image.width, image.height), (2560, 1440));
    expect(image.getPixel(0, 720).r, 20);
    expect(image.getPixel(2559, 720).b, 21);
  }, timeout: timeout);

  test(
    'Malformed images, bad modes and invalid controls fail explicitly',
    () async {
      await expectLater(
        restorePhoto(Uint8List.fromList([1, 2, 3])),
        throwsA(anything),
      );
      await expectLater(
        restorePhoto(crop, ai: 'nonexistent'),
        throwsArgumentError,
      );
      await expectLater(restorePhoto(crop, detail: 151), throwsArgumentError);
    },
  );

  test(
    'Cancellation works before decode and while a request is in flight',
    () async {
      await expectLater(
        restorePhoto(photo, cancelled: () => true),
        throwsA(isA<RestorationCancelled>()),
      );
      var stop = false;
      final task = restorePhoto(photo, ai: 'deb', cancelled: () => stop);
      stop = true;
      await expectLater(task, throwsA(isA<RestorationCancelled>()));
    },
  );

  test('Transparent input is composited on white before analysis', () async {
    final tiny = img.Image(width: 4, height: 3, numChannels: 4);
    final stages = <String>[];
    final result = await restorePhoto(
      img.encodePng(tiny),
      ai: 'auto',
      onStage: stages.add,
    );
    expect(result.recommended, isEmpty);
    expect(stages, isEmpty);
    expect(result.total, 0);
    final image = img.decodePng(result.png)!;
    final middle = image.getPixel(image.width ~/ 2, image.height ~/ 2);
    expect((middle.r, middle.g, middle.b, middle.a), (255, 255, 255, 255));
    expect(result.detail, 0);
  }, timeout: timeout);

  // Linux host tests opt in only with a TFLite runtime installed next to
  // flutter_tester. A Core fallback is explicitly a failure in this test.
  test(
    'Native deblurring processes a real 256 px crop and changes the output',
    () async {
      final before = Uint8List.fromList(crop);
      final core = await restorePhoto(crop);
      final events = <(int, int, int)>[];
      final result = await restorePhoto(
        crop,
        ai: 'deb',
        onProgress: (done, total, held) {
          events.add((done, total, held));
        },
      );
      expect(crop, orderedEquals(before));
      expect(events, [(1, 1, 0)], reason: result.note);
      expect(result.steps[0], contains('Đã bỏ qua'));
      expect(result.steps[1], contains('Đã áp dụng'));
      expect(result.steps[2], contains('Đã bỏ qua'));
      expect((result.total, result.held), (1, 0), reason: result.note);
      expect(result.aiMs, greaterThan(0));
      expect((result.width, result.height), (1920, 1080));
      final a = img.decodePng(core.png)!, b = img.decodePng(result.png)!;
      var changed = 0;
      for (var y = 0; y < b.height; y += 4) {
        for (var x = 0; x < b.width; x += 4) {
          final p = a.getPixel(x, y), q = b.getPixel(x, y);
          if (p.r != q.r || p.g != q.g || p.b != q.b) changed++;
        }
      }
      expect(changed, greaterThan(0), reason: result.note);
    },
    skip: !native || !Platform.isLinux,
    timeout: timeout,
  );

  test(
    'Native cancellation after the first SR tile suppresses further progress',
    () async {
      var stop = false;
      final events = <(int, int)>[];
      final request = restorePhoto(
        crop,
        ai: 'sr',
        cancelled: () => stop,
        onProgress: (done, total, held) {
          events.add((done, total));
          stop = true;
        },
      );
      await expectLater(request, throwsA(isA<RestorationCancelled>()));
      // 256 px, 128 px tiles with at least 32 px overlap on both axes.
      expect(events, [(1, 9)]);
    },
    skip: !native || !Platform.isLinux,
    timeout: timeout,
  );
  test('Automatic routing requests the recommended models and survives missing assets', () async {
    final core = await restorePhoto(small);
    expect(core.recommended, isNotEmpty);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final requested = <String>[];
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      requested.add(utf8.decode(Uint8List.sublistView(message!)));
      return null;
    });
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    final result = await restorePhoto(small, ai: 'auto');
    expect(requested, [
      for (final id in core.recommended) 'assets/mark_i/$id.tflite',
    ]);
    expect(result.recommended, core.recommended);
    expect(
      result.steps.where((s) => s.contains('Không chạy được')),
      hasLength(requested.length),
    );
    expect(result.total, 0);
    expect(result.png, orderedEquals(core.png));
  }, timeout: timeout);

  test(
    'Native all-stage mode runs the three models sequentially on a real 128 px crop',
    () async {
      final before = Uint8List.fromList(small);
      final stages = <String>[];
      final progress = <(int, int, int, int)>[];
      final core = await restorePhoto(small);
      final result = await restorePhoto(
        small,
        ai: 'all',
        onStage: stages.add,
        onProgress: (done, total, held) =>
            progress.add((stages.length, done, total, held)),
      );
      expect(small, orderedEquals(before));
      expect(stages, ['1/3 · Khử nhiễu', '2/3 · Giảm mờ', '3/3 · Phóng ảnh']);
      expect(result.steps, hasLength(3));
      expect(
        result.steps,
        everyElement(anyOf(contains('Đã áp dụng'), contains('Đã từ chối'))),
      );
      expect(result.steps, contains(contains('Đã áp dụng')));
      expect(progress.map((e) => (e.$1, e.$2, e.$3)), [
        (1, 1, 1),
        (2, 1, 1),
        (3, 1, 1),
      ], reason: result.steps.join(' '));
      expect(result.total, 3);
      expect(result.held, progress.fold<int>(0, (sum, p) => sum + p.$4));
      expect(result.held, lessThan(3));
      expect(result.recommended, core.recommended);
      expect(result.png, isNot(orderedEquals(core.png)));
    },
    skip: !native || !Platform.isLinux,
    timeout: timeout,
  );

  test(
    'A later missing model keeps the previous accepted deblurred image',
    () async {
      final reference = await restorePhoto(crop, ai: 'deb');
      expect(reference.steps[1], contains('Đã áp dụng'));
      final model = await rootBundle.load('assets/mark_i/deb.tflite');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMessageHandler('flutter/assets', (message) async {
        final path = utf8.decode(Uint8List.sublistView(message!));
        return path == 'assets/mark_i/deb.tflite' ? model : null;
      });
      addTearDown(
        () => messenger.setMockMessageHandler('flutter/assets', null),
      );
      final result = await restorePhoto(crop, ai: 'all');
      expect(result.steps[0], contains('Không chạy được'));
      expect(result.steps[1], contains('Đã áp dụng'));
      expect(result.steps[2], contains('Không chạy được'));
      expect(result.png, orderedEquals(reference.png));
    },
    skip: !native || !Platform.isLinux,
    timeout: timeout,
  );
}
