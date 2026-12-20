import 'dart:convert';
import 'dart:io';

import 'package:aeternia/main.dart';
import 'package:aeternia/memory_store.dart';
import 'package:aeternia/restoration_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final family = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/type/Inter_400Regular.ttf'))
      ..addFont(rootBundle.load('assets/type/Inter_700Bold.ttf'));
    await family.load();
  });
  void screen(WidgetTester t, double w, double h) {
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  testWidgets(
    'Landing has no status badge, slider works and the raised button is centered and tappable',
    (t) async {
      screen(t, 320, 640);
      int launches = 0;
      await t.pumpWidget(
        AeterniaApp(
          pick: () async {
            launches++;
            return null;
          },
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('AETERNIA'), findsOneWidget);
      expect(find.textContaining('Offline'), findsNothing);
      expect(find.text('Nhà thờ Đức Bà Sài Gòn'), findsOneWidget);
      expect(find.text('Sài Gòn xưa'), findsNothing);
      expect(
        t.getCenter(find.byKey(const Key('settings'))).dx,
        greaterThan(255),
      );
      final handle = find.byKey(const Key('before-after'));
      await t.tapAt(t.getTopLeft(handle) + const Offset(9, 90));
      await t.pump();
      expect(find.text('ẢNH GỐC'), findsNothing);
      await t.dragFrom(
        t.getTopLeft(handle) + const Offset(10, 90),
        const Offset(175, 0),
      );
      await t.pumpAndSettle();
      expect(find.text('ẢNH GỐC'), findsOneWidget);
      final btn = find.byKey(const Key('restore'));
      for (final w in [320.0, 360.0, 390.0, 430.0]) {
        t.view.physicalSize = Size(w, w * 2);
        await t.pumpAndSettle();
        expect(t.getCenter(btn).dx, closeTo(w / 2, 0.1));
      }
      final logo = find.byKey(const Key('restore-logo'));
      final y = t.getCenter(logo).dy;
      final press = await t.startGesture(
        t.getRect(btn).topCenter + const Offset(0, 8),
      );
      await t.pump(const Duration(milliseconds: 130));
      await t.pump(const Duration(milliseconds: 90));
      expect(t.getCenter(logo).dy, greaterThan(y + 1));
      await press.up();
      await t.pumpAndSettle();
      expect(find.text('Bưu ảnh Sài Gòn'), findsOneWidget);
      expect(find.text('Nhà thờ nhìn từ trên cao'), findsOneWidget);
      await t.tap(find.byKey(const Key('device')));
      await t.pumpAndSettle();
      expect(launches, 1);
      expect(find.text('AETERNIA'), findsOneWidget);
    },
  );
  testWidgets(
    'Appearance and export settings apply to a picked photo. Memories starts empty.',
    (t) async {
      screen(t, 390, 844);
      bool? fullSize;
      final data = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      await t.pumpWidget(
        AeterniaApp(
          pick: () async => data,
          restore:
              (
                bytes, {
                qhd = false,
                detail,
                tone,
                strength,
                style,
                ai,
                onStage,
                onProgress,
                cancelled,
              }) async {
                fullSize = qhd;
                expect(bytes, same(data));
                return RestorationResult(
                  png: data,
                  width: 2560,
                  height: 1440,
                  detail: 40,
                  style: 1,
                  strength: 1,
                  tone: true,
                  elapsedMs: 100,
                  rssDeltaBytes: 0,
                  held: 0,
                  total: 0,
                  coreMs: 100,
                  aiMs: 0,
                  label: 'Cân bằng',
                  note: '',
                );
              },
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Vừa phục hồi'), findsNothing);
      await t.tap(find.byKey(const Key('settings')));
      await t.pumpAndSettle();
      await t.tap(find.text('Sáng'));
      await t.pumpAndSettle();
      await t.tap(find.text('2K'));
      await t.pumpAndSettle();
      expect(find.text('2560 × 1440 px · PNG'), findsOneWidget);
      await t.tap(find.text('Xong'));
      await t.pumpAndSettle();
      expect(
        Theme.of(t.element(find.text('AETERNIA'))).brightness,
        Brightness.light,
      );
      await t.tap(find.byKey(const Key('pick-photo')));
      await t.pumpAndSettle();
      expect(fullSize, isTrue);
      expect(find.text('Phục hồi ảnh'), findsOneWidget);
      await t.tap(find.byTooltip('Quay lại'));
      await t.pumpAndSettle();
      await t.tap(find.text('Kỷ niệm'));
      await t.pumpAndSettle();
      expect(find.text('Bộ sưu tập'), findsOneWidget);
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.text('Trong vòng tay mẹ'), findsNothing);
      expect(find.text('Chưa có ảnh trong Kỷ niệm'), findsOneWidget);
      expect(find.text('Chưa có ảnh yêu thích'), findsNothing);
      expect(find.text('Sài Gòn xưa'), findsNothing);
      await t.tap(find.text('Trang chủ'));
      await t.pumpAndSettle();
      expect(find.text('Phục hồi ảnh cũ'), findsOneWidget);
    },
  );
  testWidgets('New installations only show two empty built-in collections', (
    t,
  ) async {
    screen(t, 320, 568);
    final root = (await t.runAsync(
      () => Directory.systemTemp.createTemp('aeternia-new-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final store = MemoryStore(root);
    await t.runAsync(store.load);
    await t.pumpWidget(AeterniaApp(store: store, pick: () async => null));
    await t.pumpAndSettle();
    expect(find.text('Nhà thờ Đức Bà Sài Gòn'), findsOneWidget);
    expect(find.text('Sài Gòn xưa'), findsNothing);
    await t.ensureVisible(find.text('Tạo album cá nhân'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tạo album cá nhân'));
    await t.pumpAndSettle();
    expect(find.text('Thêm từ máy'), findsOneWidget);
    expect(find.byType(GridView), findsNothing);
    await t.tap(find.byTooltip('Đóng'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kỷ niệm'));
    await t.pumpAndSettle();
    expect(find.text('Của bạn · 0 ảnh'), findsOneWidget);
    expect(find.text('Sài Gòn xưa'), findsNothing);
    await t.ensureVisible(find.bySemanticsLabel('Mục yêu thích').first);
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Mục yêu thích').first);
    await t.pumpAndSettle();
    expect(find.text('Mục yêu thích'), findsOneWidget);
    expect(find.text('Chưa có ảnh yêu thích.'), findsOneWidget);
    await t.ensureVisible(find.text('Mở'));
    await t.pumpAndSettle();
    await t.tap(find.text('Mở'));
    await t.pumpAndSettle();
    expect(find.text('Chưa có ảnh yêu thích'), findsOneWidget);
  });
  testWidgets('Personal photos and existing albums remain available', (
    t,
  ) async {
    screen(t, 360, 760);
    late Directory root;
    late MemoryStore store;
    await t.runAsync(() async {
      root = await Directory.systemTemp.createTemp('aeternia-ui-');
      store = MemoryStore(root);
      await store.load();
      await store.add(
        Uint8List.sublistView(
          await rootBundle.load('assets/archive/saigon.jpg'),
        ),
      );
      await store.edit(
        store.photos.single,
        title: 'Ảnh của nhà',
        album: 'Gia đình',
      );
    });
    addTearDown(() => root.delete(recursive: true));
    await t.pumpWidget(AeterniaApp(store: store, pick: () async => null));
    await t.pumpAndSettle();
    expect(find.text('Vừa phục hồi'), findsOneWidget);
    await t.tap(find.text('Kỷ niệm'));
    await t.pumpAndSettle();
    expect(find.text('Bộ sưu tập'), findsOneWidget);
    expect(find.text('Ảnh'), findsNothing);
    await t.tap(find.byTooltip('Tạo album cá nhân'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Gia đình');
    await t.tap(find.text('Tạo album'));
    await t.pumpAndSettle();
    expect(find.textContaining('Tên này đã được dùng'), findsOneWidget);
    await t.tap(find.byTooltip('Đóng'));
    await t.pumpAndSettle();
    await t.tap(find.text('Mở'));
    await t.pumpAndSettle();
    expect(find.text('Ảnh của nhà'), findsOneWidget);
    expect(find.byTooltip('Thêm vào album'), findsOneWidget);
    await t.tap(find.byTooltip('Thêm vào album'));
    await t.pumpAndSettle();
    expect(find.text('Tạo album mới'), findsOneWidget);
    expect(find.text('Gia đình'), findsOneWidget);
    expect(find.text('Đã có ảnh này'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Về bộ sưu tập'));
    await t.pumpAndSettle();
    expect(find.text('Bộ sưu tập'), findsOneWidget);
    expect(await t.runAsync(() => store.photos.first.file.exists()), isTrue);
  });
}
