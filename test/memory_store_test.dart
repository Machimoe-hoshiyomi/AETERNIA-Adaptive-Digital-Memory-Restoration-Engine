import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aeternia/memory_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late MemoryStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('aeternia-store-');
    store = MemoryStore(Directory('${root.path}/memories'));
    await store.load();
  });
  tearDown(() async => root.delete(recursive: true));

  test('Concurrent saves, settings and album edits survive restart', () async {
    final wide = img.encodePng(img.Image(width: 1920, height: 1080));
    final tall = img.encodePng(img.Image(width: 1080, height: 1920));
    await Future.wait([
      store.add(wide),
      store.preferences(light: true, qhd: true),
      store.add(tall),
    ]);
    final old = store.photos.last;
    await store.edit(old, title: '  Bưu ảnh  ', album: 'Sài Gòn xưa');
    final folder = old.file.parent;
    await File('${folder.path}/memories.json.tmp').writeAsString('{');
    await File('${folder.path}/preview.png.tmp').writeAsBytes(wide);
    final fresh = MemoryStore(folder);
    await fresh.load();
    expect(fresh.light && fresh.qhd, isTrue);
    expect(fresh.photos, hasLength(2));
    expect(fresh.photos.last.id, old.id);
    expect(fresh.photos.last.title, 'Bưu ảnh');
    expect(fresh.photos.last.album, 'Sài Gòn xưa');
    expect(fresh.photos.first.album, '');
    final a = img.decodePng(await fresh.photos.first.file.readAsBytes())!;
    final b = img.decodePng(await old.file.readAsBytes())!;
    expect((a.width, a.height), (540, 960));
    expect((b.width, b.height), (960, 540));

    await fresh.remove(old);
    await store.load();
    expect(await old.file.exists(), isFalse);
    expect(store.photos, hasLength(1));
    expect(store.photos.first.id, fresh.photos.single.id);
  });

  test(
    'Invalid bytes do not block subsequent saves. Labels are never paths.',
    () async {
      final sentinel = File('${root.path}/original.png');
      await sentinel.writeAsString('untouched');
      await expectLater(store.add(Uint8List(3)), throwsA(anything));
      await store.add(img.encodePng(img.Image(width: 48, height: 32)));
      final photo = store.photos.single;
      expect(img.decodePng(await photo.file.readAsBytes())!.width, 48);
      await store.edit(photo, title: '../original.png', album: '../..');
      await store.load();
      expect(store.photos.single.file.path, photo.file.path);
      await store.remove(store.photos.single);
      expect(await sentinel.readAsString(), 'untouched');
      expect(store.photos, isEmpty);
    },
  );
  test('A legacy catalogue is migrated once. Album moves and favorites survive reload.', () async {
    final dir = Directory('${root.path}/memories');
    final small = img.encodePng(img.Image(width: 50, height: 40));
    const id = '1750000000000000';
    await File('${dir.path}/preview-$id.png').writeAsBytes(small);
    await File('${dir.path}/memories.json').writeAsString(
      '{"light":true,"labels":{"$id":{"title":"Nhà","album":"Gia đình"}}}',
    );
    await store.load();
    expect(store.albums.single.ids, [id]);
    expect(store.photos.single.title, 'Nhà');
    expect(store.welcomed, isFalse);
    await Future.wait([
      store.markWelcomed(),
      store.toggleFavorite(id),
      store.saveAlbum(MemoryAlbum('Mùa hè', [id], id)),
    ]);
    await store.load();
    expect(store.albums.last.cover, id);
    expect(store.photos.single.album, 'Gia đình');
    expect(store.favorites, contains(id));
    expect(store.welcomed && store.light, isTrue);
    await store.saveAlbum(
      MemoryAlbum('Bên sông', [id]),
      previous: 'Mùa hè',
      moveFrom: 'Gia đình',
      moveId: id,
    );
    await store.load();
    expect(store.albums.first.ids, isEmpty);
    expect(store.albums.last.title, 'Bên sông');
    expect(store.photos.single.album, 'Bên sông');
    await store.remove(store.photos.single);
    await store.load();
    expect(store.albums.last.cover, isNull);
    expect(store.favorites, isNot(contains(id)));
  });
  test('Albums keep imports local. Deleting a book preserves pictures. Removal never deletes a picked file.', () async {
    final file = File('${root.path}/phone.png');
    final small = img.encodePng(img.Image(width: 55, height: 45));
    await file.writeAsBytes(small);
    await store.add(small);
    final restored = store.photos.first;
    expect(await restored.restored.readAsBytes(), small);
    await store.saveAlbum(
      MemoryAlbum('Chuyến đi', ['new', restored.id]),
      imports: {'new': (title: 'Đồi', file: file)},
    );
    await store.load();
    final album = store.albums.single;
    final photo = store.photos.first;
    expect(album.cover, photo.id);
    expect(photo.source!.path, isNot(file.path));
    expect(await photo.source!.readAsBytes(), small);
    await store.deleteAlbum(album.title);
    await store.load();
    expect(store.albums, isEmpty);
    expect(store.photos, hasLength(2));
    await store.remove(photo);
    await store.remove(restored);
    expect(await restored.restored.exists(), isFalse);
    expect(await photo.source!.exists(), isFalse);
    expect(await file.readAsBytes(), small);
  });

  test('UI-03 sample IDs disappear from favorites, covers and personal albums, including after reload', () async {
    expect(store.favorites, isEmpty);
    expect(store.albums, isEmpty);
    final bytes = img.encodePng(img.Image(width: 18, height: 20));
    await store.add(bytes);
    final photo = store.photos.single;
    final id = photo.id;
    final folder = photo.file.parent;
    final index = File('${folder.path}/memories.json');
    await index.writeAsString(
      jsonEncode({
        'light': true,
        'welcomed': true,
        'qhd': true,
        'labels': {
          id: {'title': 'Phố nhà', 'album': 'Sài Gòn xưa'},
        },
        'favorites': ['m3', 'm7', 'm11', 'm15', 'm20', 'm26', id],
        'albums': [
          {
            'title': 'Sài Gòn xưa',
            'ids': ['m26', id, 'm27'],
            'cover': 'm26',
          },
          {
            'title': 'Gia đình',
            'ids': ['m0', 'm23'],
            'cover': 'm23',
          },
        ],
      }),
    );
    for (int i = 0; i < 2; i++) {
      final current = MemoryStore(folder);
      await current.load();
      expect(current.welcomed && current.qhd && current.light, isTrue);
      expect(current.favorites, {id});
      expect(current.photos.single.title, 'Phố nhà');
      expect(current.albums.map((a) => a.title), ['Sài Gòn xưa', 'Gia đình']);
      expect(current.albums.first.ids, [id]);
      expect(current.albums.first.cover, id);
      expect(current.albums.last.ids, isEmpty);
      expect(current.albums.last.cover, isNull);
      expect(await current.photos.single.restored.readAsBytes(), bytes);
      await current.preferences(light: true, qhd: true);
    }
    expect(await index.readAsString(), isNot(contains('"m26"')));
  });
}
