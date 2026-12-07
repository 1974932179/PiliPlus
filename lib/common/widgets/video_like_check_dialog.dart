import 'package:PiliPlus/utils/video_like_check.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showVideoLikeCheckDialog(BuildContext context, {String? bvid}) {
  return showDialog<void>(
    context: context,
    builder: (_) => VideoLikeCheckDialog(bvid: bvid),
  );
}

class VideoLikeCheckDialog extends StatefulWidget {
  const VideoLikeCheckDialog({
    super.key,
    this.bvid,
    this.check = VideoLikeCheck.check,
  });

  final String? bvid;
  final Future<VideoLikeCheckResult> Function(String) check;

  @override
  State<VideoLikeCheckDialog> createState() => _VideoLikeCheckDialogState();
}

class _VideoLikeCheckDialogState extends State<VideoLikeCheckDialog> {
  String _input = '';
  bool _busy = false;
  bool _failed = false;
  VideoLikeCheckResult? _result;

  @override
  void initState() {
    super.initState();
    if (widget.bvid case final fixed?) {
      _input = fixed;
      _run();
    }
  }

  // Parse publicly shared long links locally: never visit a pasted URL.
  String? get _id {
    var s = _input.trim();
    if (s.startsWith('https://')) {
      final u = Uri.tryParse(s);
      if (u == null ||
          !const {
            'www.bilibili.com',
            'm.bilibili.com',
            'bilibili.com',
          }.contains(u.host) ||
          u.userInfo.isNotEmpty ||
          u.hasPort) {
        return null;
      }
      final path = u.path.split('/').where((p) => p.isNotEmpty).toList();
      if (path.length != 2 || path.first != 'video') return null;
      s = path.last;
    }
    return VideoLikeCheck.validBvid(s) ? 'BV${s.substring(2)}' : null;
  }

  Future<void> _run() async {
    final id = _id;
    if (_busy || id == null) return;
    setState(() {
      _busy = true;
      _result = null;
      _failed = false;
    });
    try {
      final result = await widget.check(id);
      if (mounted) setState(() => _result = result);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manual = widget.bvid == null;
    final result = _result;
    return AlertDialog(
      scrollable: true,
      title: const Text('检查点赞记录'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          const Text('只查当前主账号的这一条视频，不播放、不补记，也不改变点赞。'),
          if (manual)
            TextField(
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'BV 号或 B 站视频长链接',
                errorText: _input.trim().isNotEmpty && _id == null
                    ? '请输入完整 BV 号或视频长链接，不支持短链'
                    : null,
                errorMaxLines: 2,
              ),
              onChanged: (value) => setState(() {
                _input = value;
                _result = null;
                _failed = false;
              }),
              onSubmitted: (_) => _run(),
            )
          else
            Text('视频：${_id ?? '编号无效'}'),
          if (_busy) const Text('正在检查…'),
          if (_failed) const Text('检查未完成，请稍后重试。'),
          if (result != null) ...[
            Text('本机角标：${_localText(result.local)}'),
            Text('B 站视频点赞：${_remoteText(result.remote)}'),
            if (_explanation(result) case final note?) Text(note),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
        TextButton(
          onPressed: !_busy && _id != null ? _run : null,
          child: Text(result == null && !_failed ? '检查' : '重新检查'),
        ),
      ],
    );
  }
}

String _localText(LocalLikeEvidence s) => switch (s) {
  LocalLikeEvidence.video => '有（视频点赞）',
  LocalLikeEvidence.dynamicPost => '有（动态点赞）',
  LocalLikeEvidence.both => '有（视频和动态点赞）',
  LocalLikeEvidence.none => '未找到',
  LocalLikeEvidence.unavailable => '无法读取',
};

String _remoteText(RemoteVideoLike s) => switch (s) {
  RemoteVideoLike.liked => '已赞',
  RemoteVideoLike.notLiked => '未赞',
  RemoteVideoLike.unknown => '未能确认',
  RemoteVideoLike.failed => '查询失败',
  RemoteVideoLike.notLoggedIn => '主账号未登录或登录已失效',
  RemoteVideoLike.accountChanged => '账号不一致，请确认主账号后重新检查',
  RemoteVideoLike.invalidVideo => '视频编号无效',
};

String? _explanation(VideoLikeCheckResult r) => switch (r.local) {
  LocalLikeEvidence.none when r.remote == RemoteVideoLike.liked =>
    'B 站仍显示已赞，但本机当前账号没有这条角标记录。仅凭这次检查无法判断它何时、为何消失。',
  LocalLikeEvidence.dynamicPost => '这条角标来自对动态的点赞，和给视频本身点赞是两件事。',
  LocalLikeEvidence.video ||
  LocalLikeEvidence.both => '本机有这条角标记录。如果同一个视频的封面仍没有标记，应再查那个页面的显示。',
  _ => null,
};
