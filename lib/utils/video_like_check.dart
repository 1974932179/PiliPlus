import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/local_like_marks.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';

export 'package:PiliPlus/utils/local_like_marks.dart' show LocalLikeEvidence;

enum RemoteVideoLike {
  liked,
  notLiked,
  unknown,
  failed,
  notLoggedIn,
  accountChanged,
  invalidVideo,
}

final class VideoLikeCheckResult {
  const VideoLikeCheckResult(this.local, this.remote);
  final LocalLikeEvidence local;
  final RemoteVideoLike remote;
}

abstract final class VideoLikeCheck {
  static final _endpoint = Uri.parse(
    '${HttpString.apiBaseUrl}/x/web-interface/archive/has/like',
  );
  static const _changed = VideoLikeCheckResult(.unavailable, .accountChanged);

  static String? _normalize(String? input) {
    if (input == null ||
        input.length != 12 ||
        !IdUtils.bvRegexExact.hasMatch(input) ||
        !input.codeUnits.skip(3).every(IdUtils.invData.containsKey)) {
      return null;
    }
    final bv = 'BV${input.substring(2)}';
    final aid = IdUtils.bv2av(bv);
    return aid > 0 && IdUtils.av2bv(aid) == bv ? bv : null;
  }

  static bool validBvid(String? input) => _normalize(input) != null;

  /// Read a snapshot without opening the video or invoking the relation
  /// observer (which may save a mark). Never retain the snapshot or raw reply.
  static Future<VideoLikeCheckResult> check(String bvid) async {
    final bv = _normalize(bvid);
    if (bv == null) {
      return const VideoLikeCheckResult(.unavailable, .invalidVideo);
    }
    final owner = Accounts.main;
    if (owner is! LoginAccount) {
      return const VideoLikeCheckResult(.unavailable, .notLoggedIn);
    }
    final int mid;
    try {
      mid = owner.mid;
      if (mid <= 0)
        return const VideoLikeCheckResult(.unavailable, .notLoggedIn);
    } catch (_) {
      return const VideoLikeCheckResult(.unavailable, .notLoggedIn);
    }
    bool stillMain() => identical(Accounts.main, owner) && owner.mid == mid;
    var local = LocalLikeEvidence.unavailable;
    try {
      local = GStorage.localLikeMarks.evidenceFor(
        LocalLikeMarks.keyFor(mid, bv)!,
      );
    } catch (_) {
      // An unavailable box does not prevent a separately labelled server check.
    }
    VideoLikeCheckResult finish(RemoteVideoLike status) =>
        stillMain() ? VideoLikeCheckResult(local, status) : _changed;
    try {
      final cookies = await owner.cookieJar.loadForRequest(_endpoint);
      if (!stillMain()) return _changed;
      final sessions = cookies
          .where((c) => c.name == 'SESSDATA')
          .map((c) => c.value)
          .toSet();
      final owners = cookies
          .where((c) => c.name == 'DedeUserID')
          .map((c) => c.value)
          .toSet();
      if (owners.isNotEmpty &&
          (owners.length != 1 || owners.single != mid.toString())) {
        return _changed;
      }
      if (owners.isEmpty || sessions.length != 1 || sessions.single.isEmpty) {
        return finish(.notLoggedIn);
      }
      // Same adapter, TLS, proxy, deadlines and decoder as normal playback.
      // No retries, redirects, response-cookie writes or error toasts. Leave
      // the shared adapter open: other services own its connections.
      final client = Request.dio.clone(interceptors: Interceptors());
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (!stillMain()) {
              return handler.reject(
                DioException.requestCancelled(
                  requestOptions: options,
                  reason: null,
                ),
              );
            }
            handler.next(options);
          },
        ),
      );
      final response = await client.getUri<dynamic>(
        _endpoint.replace(queryParameters: {'bvid': bv}),
        options: Options(
          headers: {
            'cookie': 'SESSDATA=${sessions.single}; DedeUserID=$mid',
            'referer': HttpString.baseUrl,
          },
          extra: {'account': owner},
          followRedirects: false,
          maxRedirects: 0,
        ),
      );
      if (!stillMain() ||
          !identical(response.requestOptions.extra['account'], owner)) {
        return _changed;
      }
      final body = response.data;
      if (body is! Map || body['code'] is! int) return finish(.unknown);
      if (body['code'] == -101) return finish(.notLoggedIn);
      if (body['code'] != 0) return finish(.failed);
      final flag = body['data'];
      if (flag is! int || (flag != 0 && flag != 1)) return finish(.unknown);
      return finish(flag == 1 ? .liked : .notLiked);
    } on DioException catch (error) {
      return finish(error.response?.statusCode == 401 ? .notLoggedIn : .failed);
    } catch (_) {
      return finish(.failed);
    }
  }
}
