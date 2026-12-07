import 'package:PiliPlus/models_new/fav/fav_detail/cnt_info.dart';
import 'package:PiliPlus/utils/id_utils.dart';

class SubDetailItemModel {
  int? id;
  int? type;
  String? title;
  String? cover;
  int? duration;
  int? pubtime;
  String? bvid;
  CntInfo? cntInfo;

  // A subscription's media id is an aid only for an ordinary archive.
  String? get archiveBvid => type == null || type == 2
      ? IdUtils.resolveVideoBvid(bvid, type == 2 ? id : null)
      : null;

  SubDetailItemModel({
    this.id,
    this.type,
    this.title,
    this.cover,
    this.duration,
    this.pubtime,
    this.bvid,
    this.cntInfo,
  });

  factory SubDetailItemModel.fromJson(Map<String, dynamic> json) =>
      SubDetailItemModel(
        id: json['id'] as int?,
        type: switch (json['type']) {
          null => null,
          final int n => n,
          final String s => int.tryParse(s) ?? -1,
          _ => -1,
        },
        title: json['title'] as String?,
        cover: json['cover'] as String?,
        duration: json['duration'] as int?,
        pubtime: json['pubtime'] as int?,
        bvid: (json['bvid'] ?? json['bv_id']) as String?,
        cntInfo: json['cnt_info'] == null
            ? null
            : CntInfo.fromJson(json['cnt_info'] as Map<String, dynamic>),
      );
}
