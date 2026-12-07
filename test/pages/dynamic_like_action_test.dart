import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Account extends Fake implements LoginAccount {
  _Account(this.mid);
  @override
  final int mid;
  @override
  String get csrf => 'fixture';
}

// A local in-memory adapter. No socket or production credentials are used.
class _Replies implements HttpClientAdapter {
  int code = 0;
  LoginAccount? bound;
  final requests = <(String?, int?)>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/x/frontend/finger/spi' && options.method == 'GET') {
      // Accounts' anonymous placeholder initializes once alongside the fake
      // logged-in account; it too must stay entirely in memory.
      return ResponseBody.fromString(
        '{"code":-1}',
        200,
        headers: {
          'content-type': ['application/json'],
        },
      );
    }
    expect(options.path, Api.thumbDynamic);
    expect(options.method, 'POST');
    requests.add((
      options.data['dyn_id_str'] as String?,
      options.data['up'] as int?,
    ));
    if (bound != null) options.extra['account'] = bound;
    return ResponseBody.fromString(
      jsonEncode({'code': code, 'message': 'fixture'}),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final owner = _Account(42), other = _Account(55);
  const aid = 170001;
  final bv = IdUtils.av2bv(aid);
  late LocalLikeMarks marks;
  final ownerKey = LocalLikeMarks.keyFor(owner.mid, bv)!;
  final otherKey = LocalLikeMarks.keyFor(other.mid, bv)!;
  final replies = _Replies();
  late Directory dir;
  DynamicItemModel card(
    String id,
    String type,
    String field,
    Map<String, dynamic> data, {
    Map<String, dynamic>? orig,
  }) => DynamicItemModel.fromJson({
    'id_str': id,
    'type': 'DYNAMIC_TYPE_$type',
    'orig': ?orig,
    'modules': {
      'module_dynamic': {
        'major': {field: data},
      },
    },
  });
  late final video = card('101', 'AV', 'archive', {'bvid': bv});
  late final seasonVideo = card('102', 'UGC_SEASON', 'ugc_season', {
    'aid': aid,
    'id': 999,
  });
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('pili_dynamic_action_');
    Hive.init(dir.path);
    GStorage.setting = await Hive.openBox('setting');
    final box = await Hive.openBox<dynamic>('marks');
    GStorage.localLikeMarks = marks = LocalLikeMarks(box);
    Request();
    Request.dio
      ..interceptors.clear()
      ..httpClientAdapter.close(force: true)
      ..httpClientAdapter = replies;
    Accounts.accountMode[AccountType.main.index] = other;
  });
  setUp(() async {
    await marks.box.clear();
    replies.code = 0;
    replies.bound = owner;
    replies.requests.clear();
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('only the successful sending account gets the mark and no video-like POST is made', () async {
    expect(
      (await DynamicsHttp.thumbDynamicItem(video, liked: true)).isSuccess,
      true,
    );
    expect(marks.contains(ownerKey), true);
    expect(marks.contains(otherKey), false);
    await DynamicsHttp.thumbDynamicItem(seasonVideo, liked: true);
    await DynamicsHttp.thumbDynamicItem(video, liked: false);
    expect(marks.contains(ownerKey), true);
    await DynamicsHttp.thumbDynamicItem(seasonVideo, liked: false);
    expect(marks.contains(ownerKey), false);
    expect(replies.requests, [('101', 1), ('102', 1), ('101', 2), ('102', 2)]);
  });

  test(
    'failed likes, failed unlikes, duplicate responses and missing account',
    () async {
      replies.code = -1;
      expect(
        (await DynamicsHttp.thumbDynamicItem(video, liked: true)).isSuccess,
        false,
      );
      expect(marks.box.isEmpty, true);
      replies.code = 0;
      replies.bound = null;
      await DynamicsHttp.thumbDynamicItem(video, liked: true);
      expect(marks.box.isEmpty, true);
      replies.bound = owner;
      await DynamicsHttp.thumbDynamicItem(video, liked: true);
      await DynamicsHttp.thumbDynamicItem(video, liked: true);
      replies.code = -1;
      await DynamicsHttp.thumbDynamicItem(video, liked: false);
      expect(marks.contains(ownerKey), true);
      replies.code = 0;
      await DynamicsHttp.thumbDynamicItem(video, liked: false);
      expect(marks.box.isEmpty, true);
    },
  );

  test(
    'non-video, ambiguous targets and article calls never mark a video',
    () async {
      for (final item in [
        card('101', 'DRAW', 'archive', {'aid': aid}),
        card('101', 'PGC', 'pgc', {'aid': aid}),
        card('101', 'AV', 'archive', {'aid': aid, 'type': 2}),
        card('101', 'AV', 'archive', {'aid': aid, 'epid': 123}),
        card('101', 'AV', 'archive', {'bvid': bv, 'aid': aid + 1}),
        card('101', 'UGC_SEASON', 'ugc_season', {'id': aid}),
        card(
          '101',
          'FORWARD',
          'archive',
          {'aid': aid},
          orig: {
            'type': 'DYNAMIC_TYPE_AV',
            'modules': {
              'module_dynamic': {
                'major': {
                  'archive': {'bvid': bv},
                },
              },
            },
          },
        ),
      ]) {
        await DynamicsHttp.thumbDynamicItem(item, liked: true);
        expect(marks.box.isEmpty, true);
      }
      await DynamicsHttp.thumbDynamic(dynamicId: '101', up: 1);
      expect(marks.box.isEmpty, true);
    },
  );
}
