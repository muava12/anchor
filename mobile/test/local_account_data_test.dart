import 'dart:io';

import 'package:anchor/core/database/app_database.dart';
import 'package:anchor/features/auth/data/local_account_data.dart';
import 'package:anchor/features/notes/data/repository/note_attachments_repository.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _FakePhotoCache extends Fake implements BaseCacheManager {
  int emptied = 0;

  @override
  Future<void> emptyCache() async {
    emptied++;
  }
}

/// Holds the removal on the attachments step, so a test can slip a change in
/// before the profile-photo step runs.
class _SlowAttachments extends Fake implements NoteAttachmentsRepository {
  @override
  Future<void> deleteLocalFilesForNote(String noteId) =>
      Future<void>.delayed(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory documents;
  late AppDatabase database;

  setUp(() async {
    documents = Directory.systemTemp.createTempSync('anchor-documents');
    addTearDown(() => documents.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => documents.path,
        );
    database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
  });

  test('a removal empties the cache it started with', () async {
    final started = _FakePhotoCache();
    final swapped = _FakePhotoCache();
    CachedNetworkImageProvider.defaultCacheManager = started;

    final data = await LocalAccountData.read(
      'user-1',
      db: database,
      attachments: _SlowAttachments(),
    );
    final removal = data.remove();
    // The next test's setUp would swap the global while this removal is still
    // on its attachments step.
    CachedNetworkImageProvider.defaultCacheManager = swapped;

    await removal;

    expect(started.emptied, 1);
    expect(
      swapped.emptied,
      0,
      reason: 'a removal must not empty a cache another screen just installed',
    );
  });
}
