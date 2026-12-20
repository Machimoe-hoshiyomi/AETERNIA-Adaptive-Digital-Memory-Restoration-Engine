import 'dart:typed_data';

import 'package:aeternia/main.dart';
import 'package:aeternia/studio_share.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'A comparison keeps both photos, swaps layout and preserves the source',
    () async {
      Uint8List frame(int w, int h, int red, int green) => img.encodePng(
        img.fill(
          img.Image(width: w, height: h),
          color: img.ColorRgb8(red, green, 10),
        ),
      );
      final original = frame(240, 240, 220, 0);
      final copy = Uint8List.fromList(original);
      for (final (w, h) in [(640, 360), (360, 640)]) {
        final output = await comparisonPng(original, frame(w, h, 0, 210));
        final png = img.decodePng(output)!;
        expect((png.width, png.height), (h, w));
        final first = png.getPixel(
          w > h ? h ~/ 2 : h ~/ 4,
          w > h ? w ~/ 4 : w ~/ 2,
        );
        final second = png.getPixel(
          w > h ? h ~/ 2 : 3 * h ~/ 4,
          w > h ? 3 * w ~/ 4 : w ~/ 2,
        );
        expect(first.r, greaterThan(200));
        expect(second.g, greaterThan(190));
        expect(original, orderedEquals(copy));
      }
    },
  );

  testWidgets(
    'Welcome works on first launch and settings omit the two demo actions',
    (t) async {
      t.view.physicalSize = const Size(360, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        AeterniaApp(showWelcome: true, pick: () async => null),
      );
      await t.pump(const Duration(seconds: 3));
      expect(find.text('Bắt đầu'), findsOneWidget);
      await t.tap(find.byKey(const Key('welcome-start')));
      await t.pumpAndSettle();
      expect(find.text('Bắt đầu'), findsNothing);
      await t.tap(find.byKey(const Key('settings')));
      await t.pumpAndSettle();
      expect(find.text('Biểu tượng AETERNIA'), findsNothing);
      expect(find.text('Xem lại màn chào'), findsNothing);
      expect(find.text('Giao diện'), findsOneWidget);
      expect(find.text('Độ phân giải mặc định'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Bắt đầu'), findsNothing);
      await t.tap(find.byKey(const Key('restore')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('device')), findsOneWidget);
    },
  );
}
