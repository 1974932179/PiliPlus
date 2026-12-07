import 'dart:io';

import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  const bvid = 'BV1WFoUY4EMd';
  const samePrefix = 'bv1WFoUY4EMd';
  const caseSensitiveId = 'BV1wFoUY4EMd';
  late Directory directory;
  late Box<dynamic> box;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('pili_like_marks_');
    Hive.init(directory.path);
    box = await Hive.openBox<dynamic>('localLikeMarks');
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('confirmed marks survive reopening and are scoped by account', () async {
    await LocalLikeMarks(box).record(42, samePrefix, liked: true);
    await box.close();
    final reopened = LocalLikeMarks(
      await Hive.openBox<dynamic>('localLikeMarks'),
    );

    expect(reopened.contains(LocalLikeMarks.keyFor(42, bvid)!), isTrue);
    expect(reopened.contains(LocalLikeMarks.keyFor(43, bvid)!), isFalse);
    expect(
      reopened.contains(LocalLikeMarks.keyFor(42, caseSensitiveId)!),
      isFalse,
    );
  });

  test(
    'existing cards can observe changes and cancelling removes the mark',
    () async {
      final marks = LocalLikeMarks(box);
      final key = LocalLikeMarks.keyFor(42, bvid)!;
      final changes = marks.watch(key).take(2).toList();

      await marks.record(42, bvid, liked: true);
      await marks.record(42, bvid, liked: true);
      await marks.record(42, bvid, liked: false);

      expect((await changes).map((event) => event.deleted), [false, true]);
      expect(marks.contains(key), isFalse);
      expect(box.isEmpty, isTrue);
    },
  );

  test('guest sessions and invalid video IDs cannot be marked', () async {
    final marks = LocalLikeMarks(box);
    await marks.record(0, bvid, liked: true);
    await marks.record(42, 'invalid', liked: true);
    expect(box.isEmpty, isTrue);
  });

  test('a card recognizes a dynamic-only mark after reopening', () async {
    // On-disk fixture: legacy video likes remain booleans, source IDs for
    // likes on a video post use their own namespaced entry.
    final key = LocalLikeMarks.keyFor(42, bvid)!;
    await box.put('dynamic:$key', ['1001']);
    await box.close();
    final reopened = LocalLikeMarks(
      await Hive.openBox<dynamic>('localLikeMarks'),
    );
    expect(reopened.contains(key), isTrue);
    expect(reopened.contains(LocalLikeMarks.keyFor(43, bvid)!), isFalse);
  });

  test(
    'legacy boolean survives upgrade and independent post unlikes',
    () async {
      final key = LocalLikeMarks.keyFor(42, bvid)!;
      await box.close();
      final legacy = await Hive.openBox<bool>('localLikeMarks');
      await legacy.put(key, true);
      await legacy.close();
      box = await Hive.openBox<dynamic>('localLikeMarks');
      final marks = LocalLikeMarks(box);
      expect(marks.contains(key), true);
      await marks.recordDynamic(42, bvid, '123', liked: true);
      await marks.recordDynamic(42, bvid, '123', liked: false);
      expect(marks.contains(key), true);
      await marks.recordDynamic(42, bvid, '123', liked: true);
      await marks.record(42, bvid, liked: false);
      expect(marks.contains(key), true);
      await box.close();
      final reopened = LocalLikeMarks(
        await Hive.openBox<dynamic>('localLikeMarks'),
      );
      expect(reopened.contains(key), true);
      await reopened.recordDynamic(42, bvid, '123', liked: false);
      expect(reopened.contains(key), false);
    },
  );

  test('existing card receives live post like and unlike, not from another account', () async {
    final key = LocalLikeMarks.keyFor(42, bvid)!;
    final marks = LocalLikeMarks(box);
    final changes = marks.watch(key).take(2).toList();
    for (final id in ['', '0', 'NaN', '999999999999999999999999999999']) {
      await marks.recordDynamic(42, bvid, id, liked: true);
    }
    await marks.recordDynamic(0, bvid, '123', liked: true);
    expect(box.isEmpty, true);
    await marks.recordDynamic(55, bvid, '123', liked: true);
    await marks.recordDynamic(42, bvid, '123', liked: true);
    await marks.recordDynamic(42, bvid, '123', liked: false);
    expect((await changes).map((e) => e.deleted), [false, true]);
    expect(marks.contains(key), false);
  });

  test(
    'a status read only imports a confirmed like for the responding account',
    () async {
      final marks = LocalLikeMarks(box);
      final revision = marks.actionRevision;
      for (final status in [null, false, true, false]) {
        await marks.observeStatus(42, bvid, liked: status, since: revision);
      }
      await marks.observeStatus(0, bvid, liked: true, since: revision);
      expect(marks.contains(LocalLikeMarks.keyFor(42, bvid)!), isTrue);
      expect(marks.contains(LocalLikeMarks.keyFor(43, bvid)!), isFalse);
      expect(box.length, 1);
    },
  );

  test('a stale positive status cannot resurrect a cancelled mark', () async {
    final marks = LocalLikeMarks(box);
    final revision = marks.actionRevision;
    await marks.record(42, bvid, liked: false);
    await marks.observeStatus(42, bvid, liked: true, since: revision);
    expect(box.isEmpty, isTrue);
  });
}
