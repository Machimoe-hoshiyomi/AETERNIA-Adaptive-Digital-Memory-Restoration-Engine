import 'package:aeternia/studio_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Strength wheel selects on release and wraps both ways', (
    t,
  ) async {
    var strength = 1.0;
    var changes = 0;
    var sharp = 70;
    var strokes = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, update) => SizedBox(
              width: 320,
              child: StudioBasicTools(
                sharpness: sharp,
                strength: strength,
                tone: true,
                qhd: false,
                onSharpness: (v) => update(() => sharp = v),
                onStrength: (v) => update(() {
                  strength = v;
                  changes++;
                }),
                onTone: (_) {},
                onQhd: (_) {},
                onStart: () => strokes++,
                onEnd: () => strokes--,
              ),
            ),
          ),
        ),
      ),
    );
    final wheel = find.byKey(const Key('strength-wheel'));
    final step = t.getSize(wheel).height / 3.12;
    final gesture = await t.startGesture(t.getCenter(wheel));
    await gesture.moveBy(Offset(0, -step));
    await t.pump();
    expect(changes, 0);
    await gesture.up();
    await t.pumpAndSettle();
    expect(strength, 1.35);
    expect(changes, 1);
    await t.tapAt(t.getCenter(wheel) + Offset(0, step));
    await t.pumpAndSettle();
    expect(strength, .55);
    await t.tapAt(t.getCenter(wheel) - Offset(0, step));
    await t.pumpAndSettle();
    expect(strength, 1.35);
    expect(changes, 3);
    await t.drag(find.byKey(const Key('detail')), const Offset(40, 0));
    await t.pumpAndSettle();
    expect(sharp, greaterThan(70));
    expect(strokes, 0);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'The dock previews and commits one tool per touch with stable targets',
    (t) async {
      var tool = 'exposure';
      final edits = <String, double>{};
      var selections = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, update) => SizedBox(
                width: 320,
                child: StudioFineTools(
                  values: edits,
                  tool: tool,
                  onTool: (s) => update(() {
                    tool = s;
                    selections++;
                  }),
                  onEdit: (k, v) => update(() => edits[k] = v.toDouble()),
                  onStart: () {},
                  onEnd: () {},
                  onReset: () => update(() => edits.remove(tool)),
                ),
              ),
            ),
          ),
        ),
      );
      Finder cell(String id) => find.byKey(Key('tool-$id'));
      final start = t.getCenter(cell('exposure')),
          end = t.getCenter(cell('shadows'));
      final sun = find.descendant(
        of: cell('exposure'),
        matching: find.byIcon(Icons.wb_sunny_outlined),
      );
      final resting = t.getCenter(sun);
      final gesture = await t.startGesture(start);
      await t.pump();
      await t.pump(const Duration(milliseconds: 95));
      expect(t.getCenter(sun).dy, lessThan(resting.dy));
      await t.pump(const Duration(milliseconds: 250));
      await gesture.moveTo(end);
      await t.pump(const Duration(milliseconds: 160));
      expect(t.getCenter(cell('exposure')), start);
      expect(tool, 'exposure');
      await gesture.up();
      await t.pumpAndSettle();
      expect(selections, 1);
      expect(tool, 'shadows');
      final contrast = find.descendant(
        of: cell('contrast'),
        matching: find.byIcon(Icons.contrast),
      );
      final neutral = t.getCenter(contrast);
      await t.tap(cell('contrast'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(t.getCenter(contrast).dy, lessThan(neutral.dy));
      await t.pumpAndSettle();
      expect(tool, 'contrast');
      await t.drag(find.byKey(const Key('fine')), const Offset(60, 0));
      await t.pumpAndSettle();
      expect(edits['contrast'], greaterThan(0));
      await t.tap(find.byKey(const Key('clear-one')));
      await t.pumpAndSettle();
      expect(edits, isEmpty);
      await t.tap(find.text('Hình học'));
      await t.pumpAndSettle();
      expect(tool, 'zoom');
      await t.tap(find.text('3:4'));
      await t.pumpAndSettle();
      await t.tap(cell('turn'));
      await t.pumpAndSettle();
      expect(edits, {'shape': .75, 'turns': 1.0});
      expect(tool, 'zoom');
      final cancelled = await t.startGesture(t.getCenter(cell('vertical')));
      await cancelled.moveBy(const Offset(-44, 0));
      await cancelled.cancel();
      await t.pumpAndSettle();
      expect(tool, 'zoom');
      expect(t.takeException(), isNull);
    },
  );
}
