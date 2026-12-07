import 'package:PiliPlus/services/background_notices.dart';
import 'package:PiliPlus/utils/permission_handler.dart' show openAppSettings;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _categories = [
  (1, '私信'),
  (2, '回复我的'),
  (4, '关注的 UP 主发动态'),
  (8, '关注的 UP 主开播'),
];

String _timeLabel(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.month}月${time.day}日 ${two(time.hour)}:${two(time.minute)}';
}

class BackgroundNoticesPage extends StatefulWidget {
  const BackgroundNoticesPage({super.key});

  @override
  State<BackgroundNoticesPage> createState() => _BackgroundNoticesPageState();
}

class _BackgroundNoticesPageState extends State<BackgroundNoticesPage>
    with WidgetsBindingObserver {
  final notices = BackgroundNotices.controller;
  String _owner = '';
  int _mask = 0;
  bool _busy = false;
  bool _ready = false;
  bool _permission = false;
  NoticeHealth _health = const NoticeHealth();
  String? _feedback;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _read();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _read();
  }

  Future<void> _read() async {
    final revision = ++_revision;
    final owner = BackgroundNotices.mid;
    try {
      final mask = await notices.savedMask(owner);
      final permission = await notices.hasPermission();
      final health = mask == 0
          ? const NoticeHealth()
          : await notices.health(owner);
      if (!mounted || revision != _revision || BackgroundNotices.mid != owner)
        return;
      setState(() {
        _owner = owner;
        _mask = mask;
        _permission = permission;
        _health = health;
        _ready = true;
      });
    } on PlatformException {
      _unavailable(revision);
    } on MissingPluginException {
      _unavailable(revision);
    }
  }

  void _unavailable(int revision) {
    if (!mounted || revision != _revision) return;
    setState(() {
      _ready = false;
      _feedback = '没读到系统通知状态，退出这个页面再进来试试。';
    });
  }

  Future<void> _apply(int nextMask) async {
    if (_busy || !_ready) return;
    setState(() => _busy = true);
    final result = await notices.setMask(_owner, nextMask);
    if (!mounted) return;
    setState(() {
      _feedback = switch (result) {
        NoticeResult.saved => null,
        NoticeResult.denied => '系统没允许通知。想收提醒，就去应用的系统设置里打开通知；不想收，也可以直接关掉全部提醒。',
        NoticeResult.accountChanged => '主账号换了，给现在这个账号重新选一下要收哪些提醒。',
        NoticeResult.noSession => '没拿到这个账号有效的登录信息，重新登录再开提醒。',
        NoticeResult.unavailable => '系统没能保存这次修改，过一会儿再试试。',
      };
    });
    await _read();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final canChange = _ready && !_busy && _owner.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('后台通知')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const ListTile(
            title: Text('本机定期检查'),
            subtitle: Text(
              '每类提醒第一次只记下现在的状态，不会把旧消息都提醒一遍。打开或切回留赞时会补查。留在前台，私信和回复大约每分钟查一次，UP 动态和开播大约每 5 分钟查一次。退到后台后由 Android 安排，最快每 15 分钟查一次，锁屏省电时可能更久。',
            ),
          ),
          const ListTile(
            title: Text('只为当前主账号开启'),
            subtitle: Text(
              '开了提醒，留赞会把检查用的登录信息加密存在这台手机上，只连 B 站。通知只说是哪类消息，不放正文。关掉所有提醒、退出或切换账号，后台授权就会清掉。',
            ),
          ),
          if (_ready && _owner.isEmpty)
            const ListTile(title: Text('请先登录并设置主账号。')),
          for (final (bit, label) in _categories)
            SwitchListTile(
              title: Text(label),
              subtitle: (_mask & bit) == 0
                  ? null
                  : Text(switch (_health.success[bit]) {
                      final time? => '上次成功检查：${_timeLabel(time)}',
                      null => '还没有成功查过',
                    }),
              value: _mask & bit != 0,
              onChanged: canChange
                  ? (on) => _apply(on ? _mask | bit : _mask & ~bit)
                  : null,
            ),
          if (_mask != 0)
            ListTile(
              title: Text(_health.scheduled ? '系统已登记后台检查' : '系统未登记后台检查'),
              subtitle: Text(
                _health.backoffUntil != null &&
                        _health.backoffUntil!.isAfter(DateTime.now())
                    ? '这次检查先暂停，到 ${_timeLabel(_health.backoffUntil!)} 之后再试。'
                    : '在系统里强行停止留赞，后台任务也会停。重新打开 App 就能恢复。点这里刷新检查状态。',
              ),
              onTap: _busy ? null : _read,
            ),
          if (_mask != 0)
            ListTile(
              title: const Text('关闭全部并清除后台授权'),
              onTap: canChange ? () => _apply(0) : null,
            ),
          if (_feedback != null)
            Padding(padding: const EdgeInsets.all(16), child: Text(_feedback!)),
          if (_ready && !_permission)
            ListTile(
              title: const Text('打开应用的系统设置'),
              subtitle: const Text('收不到提醒的话，看看系统通知和对应的通知类别是不是都开着。'),
              onTap: _busy ? null : openAppSettings,
            ),
        ],
      ),
    );
  }
}
