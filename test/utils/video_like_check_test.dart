import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/local_like_marks.dart' show LocalLikeMarks;
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/video_like_check.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _host = 'api.bilibili.com';
const _path = '/x/web-interface/archive/has/like';
final _bv = IdUtils.av2bv(170001);

class _Jar extends Fake implements DefaultCookieJar {
  late List<Cookie> cookies;
  void Function()? loadHook;
  int loads = 0;
  @override
  Future<List<Cookie>> loadForRequest(Uri uri) async {
    expect(uri.toString(), 'https://$_host$_path');
    ++loads;
    loadHook?.call();
    return cookies;
  }
}

class _Owner extends Fake implements LoginAccount {
  _Owner(this.mid);
  @override
  final int mid;
  @override
  final _Jar cookieJar = _Jar();
}

// Track exactly which keys are read, and allow real Hive to be closed and
// reopened like it would be across app runs. Writes are never mocked.
class _Archive extends Fake implements Box<dynamic> {
  late Box<dynamic> backing;
  final keysRead = <dynamic>{};
  int writes = 0;
  @override
  bool get isOpen => backing.isOpen;
  @override
  dynamic get(dynamic key, {dynamic defaultValue}) {
    keysRead.add(key);
    return backing.get(key, defaultValue: defaultValue);
  }

  @override
  bool containsKey(dynamic key) {
    keysRead.add(key);
    return backing.containsKey(key);
  }

  @override
  Future<void> put(dynamic key, dynamic value) {
    ++writes;
    return backing.put(key, value);
  }

  @override
  Future<void> delete(dynamic key) {
    ++writes;
    return backing.delete(key);
  }
}

// Never delegates to a socket. The anonymous placeholder only initializes
// once for the account subsystem; isolate that unrelated startup request.
class _Adapter implements HttpClientAdapter {
  late _Owner expected;
  Object? body;
  int calls = 0, status = 200;
  Future<void> Function(RequestOptions)? hook;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.uri.path == '/x/frontend/finger/spi') {
      return ResponseBody.fromString(
        '{"code":-1}',
        200,
        headers: {
          'content-type': ['application/json'],
        },
      );
    }
    ++calls;
    expect(options.method, 'GET');
    expect(options.uri.scheme, 'https');
    expect(options.uri.host, _host);
    expect(options.uri.path, _path);
    expect(options.uri.queryParameters, {'bvid': _bv});
    expect(options.followRedirects, false);
    expect(options.maxRedirects, 0);
    expect(options.data, null);
    expect(options.extra['account'], same(expected));
    expect(
      options.headers['cookie'],
      'SESSDATA=fixture; DedeUserID=${expected.mid}',
    );
    await hook?.call(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json'],
        'set-cookie': ['not_to_be_saved=fixture; Path=/'],
        if (status == 302) 'location': ['https://redirect.invalid/'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final owner = _Owner(42), other = _Owner(55);
  final key = LocalLikeMarks.keyFor(owner.mid, _bv)!;
  final dynamicKey = 'dynamic:$key';
  final adapter = _Adapter();
  final archive = _Archive();
  late Directory dir;
  final mode = AccountType.main.index;
  Future<void> expectResult(
    LocalLikeEvidence local,
    RemoteVideoLike remote, [
    String? input,
  ]) async {
    final result = await VideoLikeCheck.check(input ?? _bv);
    expect(result.local, local);
    expect(result.remote, remote);
  }

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('pili_read_only_like_check_');
    Hive.init(dir.path);
    GStorage.setting = await Hive.openBox('setting');
    await GStorage.setting.put(SettingBoxKey.rememberOpenedLikes, true);
    GStorage.localLikeMarks = LocalLikeMarks(archive);
    Request();
    Request.dio
      ..interceptors.clear()
      ..httpClientAdapter.close(force: true)
      ..httpClientAdapter = adapter;
    Accounts.accountMode[mode] = owner;
    Accounts.accountMode[AccountType.heartbeat.index] = other;
  });
  setUp(() async {
    archive.backing = await Hive.openBox<dynamic>('marks');
    await archive.backing.clear();
    archive.keysRead.clear();
    archive.writes = 0;
    Accounts.accountMode[mode] = owner;
    owner.cookieJar
      ..loadHook = null
      ..loads = 0
      ..cookies = [
        Cookie('DedeUserID', '42'),
        Cookie('SESSDATA', 'fixture'),
        Cookie('bili_jct', 'not-sent'),
      ];
    adapter
      ..hook = null
      ..expected = owner
      ..status = 200
      ..calls = 0
      ..body = {'code': 0, 'data': 1};
  });
  test(
    'an unset backfill preference defaults on; an explicit opt-out wins',
    () async {
      try {
        await GStorage.setting.delete(SettingBoxKey.rememberOpenedLikes);
        expect(Pref.rememberOpenedLikes, isTrue);
        expect(Pref.rememberWatchedVideos, isTrue);
        await GStorage.setting.put(SettingBoxKey.rememberOpenedLikes, false);
        expect(Pref.rememberOpenedLikes, isFalse);
      } finally {
        await GStorage.setting.put(SettingBoxKey.rememberOpenedLikes, true);
      }
    },
  );
  tearDown(() {
    expect(archive.writes, 0);
    expect(GStorage.localLikeMarks.actionRevision, 0);
    expect(GStorage.setting.toMap(), {SettingBoxKey.rememberOpenedLikes: true});
    expect(other.cookieJar.loads, 0);
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'two checks and a Hive reopen do not backfill, even with the preference on',
    () async {
      final unrelated = {'55:$_bv': true, '42:${IdUtils.av2bv(88)}': true};
      await archive.backing.putAll(unrelated);
      await expectResult(.none, .liked);
      await expectResult(.none, .liked, _bv.replaceFirst('BV', 'bv'));
      await archive.backing.close();
      archive.backing = await Hive.openBox<dynamic>('marks');
      await expectResult(.none, .liked);
      expect(archive.backing.toMap(), unrelated);
      expect(archive.keysRead, {key, dynamicKey});
      expect(adapter.calls, 3);
    },
  );
  test(
    'preserves video and post evidence independently of official status',
    () async {
      adapter.body = {'code': 0, 'data': 0};
      await archive.backing.put(dynamicKey, ['101']);
      await expectResult(.dynamicPost, .notLiked);
      await archive.backing.put(key, true);
      await expectResult(.both, .notLiked);
      await archive.backing.delete(dynamicKey);
      await expectResult(.video, .notLiked);
      expect(archive.backing.toMap(), {key: true});
    },
  );
  test('closed, corrupt and explicitly null evidence are not absent', () async {
    await archive.backing.put(key, null);
    await expectResult(.unavailable, .liked);
    await archive.backing.delete(key);
    await archive.backing.put(dynamicKey, [false]);
    await expectResult(.unavailable, .liked);
    await archive.backing.close();
    await expectResult(.unavailable, .liked);
  });
  test(
    'reads local before network; later legitimate activity is not reverted',
    () async {
      adapter.hook = (_) => archive.backing.put(key, true);
      await expectResult(.none, .liked);
      adapter.hook = null;
      await expectResult(.video, .liked);
    },
  );
  test(
    'server failures, stale auth and malformed replies never mean not liked',
    () async {
      await archive.backing.put(key, true);
      for (final data in [
        null,
        true,
        false,
        '0',
        0.1,
        2,
        {'like': false},
      ]) {
        adapter.body = {'code': 0, 'data': data};
        await expectResult(.video, .unknown);
      }
      for (final body in [
        null,
        {},
        {'code': '0'},
        {'code': 0},
      ]) {
        adapter.body = body;
        await expectResult(.video, .unknown);
      }
      adapter.body = {'code': -101};
      await expectResult(.video, .notLoggedIn);
      adapter.body = {'code': -412};
      await expectResult(.video, .failed);
      adapter.status = 401;
      await expectResult(.video, .notLoggedIn);
      adapter.status = 302;
      final before = adapter.calls;
      await expectResult(.video, .failed);
      expect(adapter.calls, before + 1);
      adapter.hook = (options) async => throw DioException(
        requestOptions: options,
        type: DioExceptionType.receiveTimeout,
      );
      await expectResult(.video, .failed);
    },
  );
  test('a switch before sending, in flight or in response attribution discards both panels', () async {
    await archive.backing.put(key, true);
    owner.cookieJar.loadHook = () => Accounts.accountMode[mode] = other;
    await expectResult(.unavailable, .accountChanged);
    expect(adapter.calls, 0);
    Accounts.accountMode[mode] = owner;
    owner.cookieJar.loadHook = null;
    adapter.hook = (_) async => Accounts.accountMode[mode] = other;
    await expectResult(.unavailable, .accountChanged);
    Accounts.accountMode[mode] = owner;
    adapter.hook = (options) async => options.extra['account'] = other;
    await expectResult(.unavailable, .accountChanged);
  });
  test(
    'guest, bad session or mismatched UID does not send a request',
    () async {
      Accounts.accountMode[mode] = AnonymousAccount();
      await expectResult(.unavailable, .notLoggedIn);
      expect(archive.keysRead, isEmpty);
      expect(owner.cookieJar.loads, 0);
      Accounts.accountMode[mode] = owner;
      owner.cookieJar.cookies = [Cookie('DedeUserID', '42')];
      await expectResult(.none, .notLoggedIn);
      owner.cookieJar.cookies = [
        Cookie('DedeUserID', '55'),
        Cookie('SESSDATA', 'fixture'),
      ];
      await expectResult(.unavailable, .accountChanged);
      expect(adapter.calls, 0);
    },
  );
  test('invalid ids and URLs are not looked up', () async {
    expect(VideoLikeCheck.validBvid(null), false);
    expect(VideoLikeCheck.validBvid(_bv), true);
    for (final bad in [
      '',
      'av170001',
      '${_bv}x',
      'BV1000000000',
      ' $_bv',
      'https://b23.tv/$_bv',
    ]) {
      expect(VideoLikeCheck.validBvid(bad), false);
      await expectResult(.unavailable, .invalidVideo, bad);
    }
    expect(archive.keysRead, isEmpty);
    expect(owner.cookieJar.loads, 0);
    expect(adapter.calls, 0);
  });
}
