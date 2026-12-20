import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// [file] always refers to an app-owned preview. An imported album photo also
/// has an app-owned copy so it can be restored after picker access expires.
class MemoryPhoto {
  const MemoryPhoto._(this.id, this.file, this.title, this.album, this.source);
  final String id;
  final File file;
  final String title;
  final String album; // First album, for entries from the original catalogue.
  final File? source;
  File get restored =>
      File.fromUri(file.parent.uri.resolve('restored-$id.png'));
  DateTime get date => DateTime.fromMicrosecondsSinceEpoch(int.parse(id));
}

class MemoryAlbum {
  MemoryAlbum(this.title, Iterable<String> members, [String? requested])
    : ids = List.unmodifiable(members.toSet()) {
    cover = ids.contains(requested) ? requested : ids.firstOrNull;
  }
  final String title;
  final List<String> ids;
  late final String? cover;
  MemoryAlbum without(String id) =>
      MemoryAlbum(title, ids.where((s) => s != id), cover);
}

typedef AlbumImport = ({String title, File file});

/// Open once before use. Photos and albums use keys, never filenames supplied
/// by the user. Serial writes keep settings, editor saves and albums in sync.
class MemoryStore {
  MemoryStore(this._directory);
  final Directory _directory;
  List<MemoryPhoto> _photos = const [];
  List<MemoryAlbum> _albums = const [];
  Set<String> _favorites = const <String>{};
  bool _light = false, _qhd = false, _welcomed = false;
  List<MemoryPhoto> get photos => _photos;
  List<MemoryAlbum> get albums => _albums;
  Set<String> get favorites => _favorites;
  bool get light => _light;
  bool get qhd => _qhd;
  bool get welcomed => _welcomed;

  File _file(String name) => File.fromUri(_directory.uri.resolve(name));
  File get _index => _file('memories.json');

  Future<void> _tail = Future.value();
  Future<void> _serial(Future<void> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.catchError((Object _) {});
    return next;
  }

  Future<void> load() => _serial(() async {
    await _directory.create(recursive: true);
    final data = await _index.exists()
        ? jsonDecode(await _index.readAsString()) as Map<String, dynamic>
        : <String, dynamic>{};
    final labels = data['labels'] as Map<String, dynamic>? ?? {};
    final entries = <MemoryPhoto>[];
    final pattern = RegExp(r'^preview-(\d{16,17})\.png$');
    await for (final entry in _directory.list(followLinks: false)) {
      if (entry is! File) continue;
      final id = pattern.firstMatch(entry.uri.pathSegments.last)?.group(1);
      if (id == null) continue;
      final label = labels[id];
      final source = _file('import-$id.bin');
      entries.add(
        MemoryPhoto._(
          id,
          entry,
          label?['title'] as String? ?? _defaultTitle(id),
          label?['album'] as String? ?? '',
          await source.exists() ? source : null,
        ),
      );
    }
    entries.sort((a, b) => b.date.compareTo(a.date));
    // Only IDs with a real preview belong to the user's library. Older
    // catalogues may still refer to bundled examples in albums and favorites.
    final valid = entries.map((photo) => photo.id).toSet();
    final books = <MemoryAlbum>[];
    final stored = data['albums'];
    if (stored is List) {
      for (final a in stored) {
        books.add(
          MemoryAlbum(
            a['title'] as String,
            (a['ids'] as List).whereType<String>().where(valid.contains),
            a['cover'] as String?,
          ),
        );
      }
    } else {
      // Migrate the original one-album-per-photo format without renaming any
      // user album, even when it has the same title as an example album.
      final groups = <String, List<String>>{};
      for (final photo in entries) {
        if (photo.album.isNotEmpty) (groups[photo.album] ??= []).add(photo.id);
      }
      for (final group in groups.entries) {
        books.add(MemoryAlbum(group.key, group.value));
      }
    }
    _albums = List.unmodifiable(books);
    _photos = _labelled(entries, books);
    _favorites = Set.unmodifiable(
      (data['favorites'] as List?)?.whereType<String>().where(valid.contains) ??
          const <String>{},
    );
    _light = data['light'] == true;
    _qhd = data['qhd'] == true;
    _welcomed = data['welcomed'] == true;
  });

  String _defaultTitle(String id) {
    final time = DateTime.fromMicrosecondsSinceEpoch(int.parse(id));
    return 'Ảnh ${time.toIso8601String().substring(11, 19)}';
  }

  List<MemoryPhoto> _labelled(
    List<MemoryPhoto> photos,
    List<MemoryAlbum> books,
  ) {
    final first = <String, String>{
      for (final b in books.reversed)
        for (final id in b.ids) id: b.title,
    };
    return List.unmodifiable([
      for (final p in photos)
        MemoryPhoto._(p.id, p.file, p.title, first[p.id] ?? '', p.source),
    ]);
  }

  Future<void> _commit({
    List<MemoryPhoto>? photos,
    List<MemoryAlbum>? albums,
    Set<String>? favorites,
    bool? light,
    bool? qhd,
    bool? welcomed,
  }) async {
    final books = albums ?? _albums;
    final entries = _labelled(photos ?? _photos, books);
    final json = jsonEncode({
      'light': light ?? _light,
      'qhd': qhd ?? _qhd,
      'welcomed': welcomed ?? _welcomed,
      'labels': {
        for (final p in entries) p.id: {'title': p.title, 'album': p.album},
      },
      'albums': [
        for (final b in books)
          {'title': b.title, 'ids': b.ids, 'cover': b.cover},
      ],
      'favorites': (favorites ?? _favorites).toList(),
    });
    final staged = _file('memories.json.tmp');
    await staged.writeAsString(json, flush: true);
    await staged.rename(_index.path);
    _photos = entries;
    _albums = List.unmodifiable(books);
    _favorites = Set.unmodifiable(favorites ?? _favorites);
    _light = light ?? _light;
    _qhd = qhd ?? _qhd;
    _welcomed = welcomed ?? _welcomed;
  }

  Future<void> preferences({required bool light, required bool qhd}) =>
      _serial(() => _commit(light: light, qhd: qhd));
  Future<void> markWelcomed() => _serial(() => _commit(welcomed: true));

  Future<void> toggleFavorite(String id) => _serial(() async {
    if (!_photos.any((p) => p.id == id)) return;
    final ids = _favorites.toSet();
    if (!ids.add(id)) ids.remove(id);
    await _commit(favorites: ids);
  });

  String _next(List<MemoryPhoto> entries) {
    final now = DateTime.now().microsecondsSinceEpoch;
    final last = entries.isEmpty ? 0 : int.parse(entries.first.id);
    return (now > last ? now : last + 1).toString();
  }

  Future<void> add(Uint8List png) => _serial(() async {
    final preview = await _thumbnail(png);
    final id = _next(_photos);
    final file = _file('preview-$id.png');
    final staged = _file('preview.png.tmp');
    await staged.writeAsBytes(preview, flush: true);
    final photo = MemoryPhoto._(id, file, _defaultTitle(id), '', null);
    try {
      await photo.restored.writeAsBytes(png, flush: true);
      await staged.rename(file.path);
    } catch (_) {
      if (await photo.restored.exists()) await photo.restored.delete();
      rethrow;
    }
    _photos = List.unmodifiable([photo, ..._photos]);
  });

  Future<void> edit(
    MemoryPhoto photo, {
    required String title,
    String? album,
  }) => _serial(() async {
    final entries = _photos.toList();
    final index = entries.indexWhere((p) => p.id == photo.id);
    if (index < 0) return;
    final p = entries[index];
    entries[index] = MemoryPhoto._(
      p.id,
      p.file,
      title.trim().isEmpty ? p.title : title.trim(),
      p.album,
      p.source,
    );
    var books = _albums;
    if (album != null) {
      final name = album.trim();
      books = [
        for (final b in _albums)
          if (b.title == name)
            MemoryAlbum(name, [...b.ids, p.id], b.cover)
          else
            b.without(p.id),
        if (name.isNotEmpty && !_albums.any((b) => b.title == name))
          MemoryAlbum(name, [p.id]),
      ];
    }
    await _commit(photos: entries, albums: books);
  });

  /// A new book, a rename, picture imports and an optional move are committed
  /// together. Picked files are copied only after the user confirms.
  Future<void> saveAlbum(
    MemoryAlbum album, {
    String? previous,
    Map<String, AlbumImport> imports = const {},
    String? moveFrom,
    String? moveId,
  }) => _serial(() async {
    final name = album.title.trim();
    if (name.isEmpty ||
        _albums.any(
          (b) =>
              b.title != previous &&
              b.title.toLowerCase() == name.toLowerCase(),
        )) {
      throw const FormatException('Hãy chọn một tên album khác.');
    }
    if (previous != null && !_albums.any((b) => b.title == previous)) {
      throw StateError('Album đã bị xóa.');
    }
    final entries = _photos.toList();
    final available = entries.map((item) => item.id).toSet();
    final ids = <String>[];
    String? cover = album.cover;
    final created = <File>[];
    try {
      for (final key in album.ids) {
        final input = imports[key];
        if (input == null) {
          if (available.contains(key)) ids.add(key);
          continue;
        }
        final id = _next(entries);
        final file = _file('preview-$id.png');
        final source = _file('import-$id.bin');
        final preview = await _thumbnail(await input.file.readAsBytes());
        final tmp = _file('preview.png.tmp');
        await tmp.writeAsBytes(preview, flush: true);
        created.add(source);
        await input.file.copy(source.path);
        await tmp.rename(file.path);
        created.add(file);
        entries.insert(0, MemoryPhoto._(id, file, input.title, name, source));
        ids.add(id);
        if (cover == key) cover = id;
      }
      final next = MemoryAlbum(name, ids, cover);
      final books = [
        for (final b in _albums)
          if (b.title == previous)
            next
          else if (b.title == moveFrom &&
              moveId != null &&
              album.ids.contains(moveId))
            b.without(moveId)
          else
            b,
        if (previous == null) next,
      ];
      await _commit(photos: entries, albums: books);
    } catch (_) {
      for (final f in created) {
        try {
          if (await f.exists()) await f.delete();
        } on FileSystemException {
          /* Repair on next scan. */
        }
      }
      rethrow;
    }
  });

  Future<void> deleteAlbum(String title) => _serial(
    () => _commit(albums: _albums.where((b) => b.title != title).toList()),
  );

  Future<void> remove(MemoryPhoto photo) => _serial(() async {
    final index = _photos.indexWhere((p) => p.id == photo.id);
    if (index == -1) return;
    final entries = _photos.toList();
    final item = entries.removeAt(index);
    if (item.source != null && await item.source!.exists()) {
      await item.source!.delete();
    }
    if (await item.restored.exists()) await item.restored.delete();
    await item.file.delete();
    _photos = List.unmodifiable(entries);
    await _commit(
      photos: entries,
      albums: [for (final a in _albums) a.without(item.id)],
      favorites: _favorites.toSet()..remove(item.id),
    );
  });

  static Future<Uint8List> _thumbnail(Uint8List png) async {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(png),
      getTargetSize: (w, h) {
        if (w <= 960 && h <= 960) return const ui.TargetImageSize();
        return w >= h
            ? const ui.TargetImageSize(width: 960)
            : const ui.TargetImageSize(height: 960);
      },
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) {
          throw const FormatException('Không tạo được ảnh xem trước.');
        }
        return Uint8List.sublistView(data);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
}
