import 'package:PiliPlus/utils/id_utils.dart';

class History {
  int? oid;
  int? epid;
  String? bvid;
  int? page;
  int? cid;
  String? business;

  // For live rooms, articles and episodes, oid is not a video aid.
  String? get archiveBvid =>
      business == 'archive' ? IdUtils.resolveVideoBvid(bvid, oid) : null;

  History({
    this.oid,
    this.epid,
    this.bvid,
    this.page,
    this.cid,
    this.business,
  });

  factory History.fromJson(Map<String, dynamic> json) => History(
    oid: json['oid'],
    epid: json['epid'],
    bvid: json['bvid'],
    page: json['page'],
    cid: json['cid'] == 0 ? null : json['cid'],
    business: json['business'],
  );
}
