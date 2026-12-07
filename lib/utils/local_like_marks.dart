import 'dart:developer' as developer;

import 'package:hive_ce/hive.dart';

enum LocalLikeEvidence { none, video, dynamicPost, both, unavailable }

/// Likes confirmed by the server while using this build, kept per account.
final class LocalLikeMarks {
  LocalLikeMarks(this.box);

  final Box<dynamic> box;
  int _actionRevision = 0;
  int get actionRevision => _actionRevision;

  static final _validVideoId = RegExp(
    r'^BV1[0-9a-zA-Z]{9}$',
    caseSensitive: false,
  );

  static String? keyFor(int accountId, String? bvid) {
    if (accountId <= 0 || bvid == null || !_validVideoId.hasMatch(bvid)) {
      return null;
    }
    // Normalize the BV prefix without folding the case-sensitive ID.
    return '$accountId:BV${bvid.substring(2)}';
  }

  static String _dynamicKey(String key) => 'dynamic:$key';
  static final _postId = RegExp(r'^[1-9][0-9]{0,23}$');

  bool contains(String key) =>
      box.containsKey(key) || box.containsKey(_dynamicKey(key));

  /// Inspect only these two keys. Missing/invalid storage is not a negative.
  LocalLikeEvidence evidenceFor(String key) {
    try {
      if (!box.isOpen) return .unavailable;
      final direct = box.get(key);
      final dynamicKey = _dynamicKey(key);
      final posts = box.get(dynamicKey);
      if ((direct == null && box.containsKey(key)) ||
          (posts == null && box.containsKey(dynamicKey)) ||
          (direct != null && direct != true) ||
          (posts != null &&
              (posts is! List ||
                  posts.isEmpty ||
                  !posts.every((id) => id is String && _postId.hasMatch(id))))) {
        return .unavailable;
      }
      return switch ((direct == true, posts != null)) {
        (true, true) => .both,
        (true, false) => .video,
        (false, true) => .dynamicPost,
        (false, false) => .none,
      };
    } catch (_) {
      return .unavailable;
    }
  }

  Stream<BoxEvent> watch(String key) {
    final dynamicKey = _dynamicKey(key);
    return box.watch().where((e) => e.key == key || e.key == dynamicKey);
  }

  /// A post thumbs-up is not a video thumbs-up. Keep its provenance separate
  /// from the legacy boolean; removal only withdraws this post's evidence.
  Future<void> recordDynamic(
    int accountId,
    String? bvid,
    String? postId, {
    required bool liked,
  }) async {
    final key = keyFor(accountId, bvid);
    if (key == null || postId == null || !_postId.hasMatch(postId)) return;
    try {
      if (!box.isOpen) return;
      final dynamicKey = _dynamicKey(key);
      final posts = <String>{
        ...?(box.get(dynamicKey) as List?)?.whereType<String>(),
      };
      if (!(liked ? posts.add(postId) : posts.remove(postId))) return;
      if (posts.isEmpty) {
        await box.delete(dynamicKey);
      } else {
        await box.put(dynamicKey, posts.toList(growable: false));
      }
    } catch (error, stackTrace) {
      _writeFailed(error, stackTrace);
    }
  }

  Future<void> record(int accountId, String bvid, {required bool liked}) async {
    final key = keyFor(accountId, bvid);
    if (key == null) return;
    ++_actionRevision;
    await _write(key, liked);
  }

  /// Status reads may only add marks; an older reply never overrides an action.
  Future<void> observeStatus(
    int accountId,
    String bvid, {
    required bool? liked,
    required int since,
  }) async {
    if (liked != true || since != _actionRevision) return;
    final key = keyFor(accountId, bvid);
    if (key != null) await _write(key, true);
  }

  Future<void> _write(String key, bool liked) async {
    try {
      if (!box.isOpen || box.containsKey(key) == liked) return;
      if (liked) {
        await box.put(key, true);
      } else {
        await box.delete(key);
      }
    } catch (error, stackTrace) {
      _writeFailed(error, stackTrace);
    }
  }

  // A local storage error must not turn a successful Bilibili like into an
  // apparent failed request.
  static void _writeFailed(Object error, StackTrace stackTrace) {
    developer.log(
      'Could not save the local like mark',
      name: 'LocalLikeMarks',
      error: error,
      stackTrace: stackTrace,
    );
  }
}
