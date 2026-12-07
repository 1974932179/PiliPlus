import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:get/get.dart';

class RelatedController
    extends CommonListController<List<HotVideoItemModel>?, HotVideoItemModel> {
  RelatedController({this.autoQuery = true, String? initialBvid})
    : bvid = initialBvid ?? Get.arguments['bvid'];
  String bvid;
  final bool autoQuery;
  String? _requestedBvid;
  int _generation = 0;
  Future<LoadingState<List<HotVideoItemModel>?>>? _inFlight;

  static RelatedController forVideoTag(String heroTag, String bvid) =>
      Get.putOrFind(
        () => RelatedController(autoQuery: false, initialBvid: bvid),
        tag: heroTag,
      );

  @override
  void onInit() {
    super.onInit();
    if (autoQuery) {
      queryData();
    }
  }

  @override
  Future<LoadingState<List<HotVideoItemModel>?>> customGetData() =>
      VideoHttp.relatedVideoList(bvid: bvid);

  /// Share the filtered list (including in-flight requests) between the
  /// description, autoplay and end page. A late response for another video
  /// may resolve its own future, but cannot replace the current video's list.
  Future<LoadingState<List<HotVideoItemModel>?>> relatedFor(
    String videoId, {
    bool refresh = false,
  }) {
    if (_requestedBvid == videoId) {
      final pending = _inFlight;
      if (pending != null) return pending;
      if (!refresh) return Future.value(loadingState.value);
    }
    bvid = videoId;
    _requestedBvid = videoId;
    final generation = ++_generation;
    isLoading = true;
    loadingState.value = LoadingState<List<HotVideoItemModel>?>.loading();
    final result = Future.sync(customGetData)
        .onError((_, _) => const Error('相关推荐加载失败'))
        .then((state) {
          if (_generation == generation) {
            loadingState.value = state;
            isLoading = false;
            _inFlight = null;
          }
          return state;
        });
    return _inFlight = result;
  }

  @override
  Future<void> queryData([bool isRefresh = true]) async {
    // This endpoint has one list; it does not support pagination.
    await relatedFor(bvid, refresh: isRefresh);
  }

  @override
  void onClose() {
    ++_generation;
    super.onClose();
  }
}
