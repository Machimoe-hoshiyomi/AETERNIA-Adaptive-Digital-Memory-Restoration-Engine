import 'package:aeternia/album_carousel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets('Album and photo gestures, reduced motion: $reduced', (
      t,
    ) async {
      var index = 0, count = 9;
      int? opened;
      var albums = true;
      late StateSetter refresh;
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Center(
              child: SizedBox(
                width: 390,
                height: 375,
                child: StatefulBuilder(
                  builder: (context, set) {
                    refresh = set;
                    return AlbumCarousel(
                      albums: albums,
                      index: index,
                      count: count,
                      image: (_) => null,
                      title: (i) => 'Album $i',
                      onChanged: (i) => set(() => index = i),
                      onTap: (i) => opened = i,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final view = find.byType(AlbumCarousel);
      await t.pumpAndSettle();
      await t.drag(view, const Offset(147, 0));
      await t.pumpAndSettle();
      expect(index, 8);
      await t.tap(view);
      await t.pumpAndSettle();
      expect(opened, 8);
      refresh(() => index = 2);
      await t.pumpAndSettle();
      await t.tap(view);
      expect(opened, 2);
      refresh(() {
        count = 2;
        index = 0;
      });
      await t.pumpAndSettle();
      // With two albums, the left and right cards have distinct hit areas.
      await t.tapAt(t.getCenter(view) - const Offset(120, 0));
      await t.pumpAndSettle();
      expect(opened, 0);
      await t.tapAt(t.getCenter(view) + const Offset(120, 0));
      await t.pumpAndSettle();
      expect(index, 1);
      await t.tapAt(t.getCenter(view) + const Offset(120, 0));
      expect(opened, 1);
      await t.drag(view, const Offset(-147, 0));
      await t.pumpAndSettle();
      expect(index, 0);
      opened = null;
      refresh(() {
        index = 0;
        albums = false;
        count = 2;
      });
      await t.pumpAndSettle();
      await t.tapAt(t.getCenter(view) + const Offset(172, 0));
      await t.pumpAndSettle();
      expect(index, 1);
      expect(opened, isNull);
      refresh(() {
        index = 0;
        count = 1;
      });
      await t.pumpAndSettle();
      await t.drag(view, const Offset(-150, 0));
      await t.pumpAndSettle();
      await t.tap(view);
      expect(opened, 0);
    });
  }
}
