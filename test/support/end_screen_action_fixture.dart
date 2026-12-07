import 'dart:async';

import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models_new/relation/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/stat.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Only local callbacks. No account, requests, dialogs or writes are created.
class EndScreenActionFixture extends Fake implements UgcIntroController {
  EndScreenActionFixture({this.bvid = 'fixture'})
    : videoDetail = VideoDetailData(
        bvid: bvid,
        owner: Owner(mid: 123),
        stat: VideoStat.fromJson({}),
      ).obs;

  @override
  String bvid;
  @override
  bool get isClosed => false;
  @override
  final Rx<VideoDetailData> videoDetail;
  @override
  final followStatus = RelationData().obs;
  @override
  final hasLike = true.obs, hasDislike = false.obs, hasFav = false.obs;
  final coins = false.obs;
  @override
  bool get hasCoin => coins.value;
  final calls = <String>[];
  @override
  Future<void> handleAction(FutureOr Function() action) async {
    calls.add('guard');
    await action();
  }

  @override
  Future<void> actionLikeVideo() async {
    calls.add('like');
    hasLike.toggle();
  }

  @override
  Future<void> actionDislikeVideo() async {
    calls.add('dislike');
    hasDislike.toggle();
  }

  @override
  void actionCoinVideo() => calls.add('coin dialog');
  @override
  void showFavBottomSheet(BuildContext context, {bool isLongPress = false}) =>
      calls.add('favorite:$isLongPress');
  @override
  Future<void> actionRelationMod(BuildContext context) async {
    calls.add('follow');
    followStatus.value = RelationData(attribute: 2);
  }
}
