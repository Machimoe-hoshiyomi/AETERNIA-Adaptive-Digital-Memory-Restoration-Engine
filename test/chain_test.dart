import 'dart:typed_data';

import 'package:aeternia/engine/chain.dart';
import 'package:aeternia/engine/core.dart';
import 'package:aeternia/engine/guard.dart';
import 'package:flutter_test/flutter_test.dart';

Plan90 _plan({
  String kind = 'balanced',
  int noise = 1,
  double edge = .5,
  bool skip = false,
}) => Plan90(
  kind: kind,
  label: '',
  reason: '',
  strength: 1,
  detail: 50,
  tone: true,
  skip: skip,
  signals: {'noise': noise, 'edge': edge},
);

const _native = Geometry100(32, 32, 32, 32, 32, 32, 1920, 1080);
const _large = Geometry100(32, 32, 32, 32, 48, 48, 1920, 1080);

Uint8List _pixels(int value, [int size = 32]) {
  final bytes = Uint8List(size * size * 4);
  for (int i = 0; i < bytes.length; i += 4) {
    bytes[i] = bytes[i + 1] = bytes[i + 2] = value;
    bytes[i + 3] = 255;
  }
  return bytes;
}

void main() {
  group('Plan the AI route once per source', () {
    test('Exact manual selections override auto and keep SR last', () {
      final clean = _plan(kind: 'clear', skip: true);
      for (final mode in ['dn', 'deb', 'sr', 'dn+deb', 'dn+sr', 'deb+sr']) {
        expect(route110(mode, clean, _large), mode.split('+'));
      }
      expect(route110('all', clean, _native), ['dn', 'deb', 'sr']);
      for (final mode in ['sr+dn', 'deb+dn', 'dn+dn', 'fake', '']) {
        expect(() => route110(mode, clean, _large), throwsArgumentError);
      }
    });

    test('No automatic model for flat, clear or skipped inputs', () {
      for (final p in [
        _plan(skip: true),
        _plan(kind: 'flat'),
        _plan(kind: 'clear'),
      ]) {
        expect(route110('auto', p, _large), isEmpty);
      }
      expect(route110('auto', _plan(), _native), isEmpty);
    });

    test('Apply noise and edge thresholds at boundaries', () {
      expect(route110('auto', _plan(kind: 'noise'), _native), ['dn']);
      expect(route110('auto', _plan(kind: 'blur'), _native), ['deb']);
      expect(route110('auto', _plan(kind: 'motion', noise: 12), _large), [
        'dn',
        'deb',
      ]);
      expect(route110('auto', _plan(noise: 4, edge: .45), _native), isEmpty);
      expect(route110('auto', _plan(noise: 5, edge: .45), _native), ['dn']);
      expect(route110('auto', _plan(noise: 6, edge: .44), _large), [
        'dn',
        'deb',
        'sr',
      ]);
      expect(route110('auto', _plan(noise: 7, edge: .44), _large), [
        'dn',
        'sr',
      ]);
      expect(route110('auto', _plan(noise: 10), _large), ['dn', 'sr']);
      expect(route110('auto', _plan(noise: 11), _large), ['dn']);
    });

    test('SR threshold uses both content axes, not the PNG frame', () {
      const less = Geometry100(32, 32, 32, 32, 48, 47, 1920, 1080);
      expect(route110('auto', _plan(), less), isEmpty);
      expect(route110('auto', _plan(), _large), ['sr']);
    });
  });
  group('Protected sequential stages', () {
    test(
      'A later result is measured against the original, not the display',
      () {
        final source = _pixels(100), core = _pixels(125);
        final first = stage110(
          core,
          source,
          source,
          _pixels(106),
          _native,
          'dn',
        )!;
        expect(first.next, orderedEquals(_pixels(106)));
        expect(first.mixed, orderedEquals(_pixels(127)));
        final second = stage110(
          core,
          source,
          first.next,
          _pixels(112),
          _native,
          'deb',
        )!;
        expect(second.next, orderedEquals(_pixels(112)));
        expect(second.mixed, orderedEquals(_pixels(128)));
        expect(source, orderedEquals(_pixels(100)));
        expect(core, orderedEquals(_pixels(125)));
        expect(first.next, orderedEquals(_pixels(106)));
      },
    );

    test(
      'RGB no-op, hidden alpha-only changes and negligible fusion are rejected',
      () {
        final source = _pixels(90), core = _pixels(100);
        expect(stage110(core, source, source, source, _native, 'deb'), isNull);
        final alphaOnly = _pixels(90)..[3] = 0;
        expect(
          stage110(core, source, source, alphaOnly, _native, 'deb'),
          isNull,
        );
        expect(
          stage110(core, source, source, _pixels(91), _native, 'dn'),
          isNull,
        );
      },
    );

    test(
      'Large raw exposure or tint shifts cannot bypass the guard by halving',
      () {
        final source = _pixels(100);
        final tint = _pixels(100);
        for (int i = 0; i < tint.length; i += 4) {
          tint[i] = 119;
        }
        expect(stage110(source, source, source, tint, _native, 'dn'), isNull);
        expect(
          stage110(source, source, source, _pixels(113), _native, 'deb'),
          isNull,
        );
        expect(
          stage110(source, source, source, _pixels(112), _native, 'deb'),
          isNotNull,
        );
      },
    );

    test(
      'Only one half-strength retry for cumulative drift, rounded upwards',
      () {
        final source = _pixels(100),
            prior = _pixels(111),
            output = _pixels(122);
        final accepted = stage110(
          source,
          source,
          prior,
          output,
          _native,
          'deb',
        )!;
        expect(accepted.next, orderedEquals(_pixels(117)));
        expect(accepted.mixed, orderedEquals(_pixels(104)));
        expect(output, orderedEquals(_pixels(122)));
        expect(prior, orderedEquals(_pixels(111)));
        expect(
          stage110(source, source, _pixels(117), _pixels(128), _native, 'deb'),
          isNull,
        );
      },
    );

    test('SR checks drift on the upscaled grid and keeps the content size', () {
      final source = _pixels(100), core = _pixels(110, 48);
      final result = stage110(
        core,
        source,
        _pixels(104),
        _pixels(110, 48),
        _large,
        'sr',
      )!;
      expect(result.next, orderedEquals(_pixels(110, 48)));
      expect(result.mixed, orderedEquals(_pixels(112, 48)));
      expect(
        stage110(core, source, source, _pixels(100, 48), _large, 'sr'),
        isNull,
      );
      expect(
        stage110(core, source, _pixels(107), _pixels(107, 48), _large, 'sr'),
        isNull,
      );
      final dn = stage110(core, source, source, _pixels(104), _large, 'dn')!;
      expect(dn.next.length, 4 * 32 * 32);
      expect(dn.mixed.length, 4 * 48 * 48);
    });

    test('Artificial alternating grain is rejected even at low mean drift', () {
      final source = _pixels(120), noisy = _pixels(120);
      for (var i = 0; i < 32 * 32; i++) {
        final value = (i + i ~/ 32).isEven ? 123 : 117;
        noisy.fillRange(4 * i, 4 * i + 3, value);
      }
      expect(stage110(source, source, source, noisy, _native, 'dn'), isNull);
    });

    test('Reject incompatible model IDs, grids, and buffer sizes', () {
      final source = _pixels(100), core = _pixels(110, 48);
      expect(
        () => stage110(core, source, source, source, _large, 'sr'),
        throwsArgumentError,
      );
      expect(
        () => stage110(core, source, source, core, _large, 'deb'),
        throwsArgumentError,
      );
      expect(
        () => stage110(core, source, core, source, _large, 'dn'),
        throwsArgumentError,
      );
      expect(
        () => stage110(source, source, source, core, _large, 'sr'),
        throwsArgumentError,
      );
      expect(
        () => stage110(core, source, source, source, _large, 'other'),
        throwsArgumentError,
      );
    });
  });
}
