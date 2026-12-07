import 'dart:io';

import 'package:PiliPlus/utils/accounts.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

enum NoticeResult { saved, denied, accountChanged, noSession, unavailable }

/// Only scheduling state and successful check times, never message contents.
final class NoticeHealth {
  const NoticeHealth({
    this.scheduled = false,
    this.success = const {},
    this.backoffUntil,
  });
  final bool scheduled;
  final Map<int, DateTime> success;
  final DateTime? backoffUntil;

  static DateTime? _time(Object? value) =>
      value is int && value > 0 && value <= 8640000000000000
      ? DateTime.fromMillisecondsSinceEpoch(value)
      : null;

  factory NoticeHealth.fromMap(Map<Object?, Object?>? raw) {
    final values = raw?['success'];
    return NoticeHealth(
      scheduled: raw?['scheduled'] == true,
      success: {
        if (values is Map)
          for (final bit in [1, 2, 4, 8])
            if (_time(values['$bit']) case final value?) bit: value,
      },
      backoffUntil: _time(raw?['backoffUntil']),
    );
  }
}

/// All persisted consent belongs to Android, not to exportable Dart settings.
/// Only an explicit settings action can start notifications for an account.
final class NoticeCoordinator {
  NoticeCoordinator(this.channel, this.currentMid, this.sessionFor);

  final MethodChannel channel;
  final String Function() currentMid;
  final String Function(String mid) sessionFor;
  Future<void> _tail = Future.value();
  int _generation = 0;
  int _changing = 0;

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<int> _mask(String mid) async =>
      await channel.invokeMethod<int>('mask', {'mid': mid}) ?? 0;

  Future<bool> hasPermission() async =>
      await channel.invokeMethod<bool>('permission') ?? false;

  Future<int> savedMask(String mid) async {
    final mask = await _mask(mid);
    return mask < 0 ? 0 : mask & 15;
  }

  Future<NoticeHealth> health(String mid) async {
    final generation = _generation;
    bool valid() =>
        mid.isNotEmpty &&
        currentMid() == mid &&
        generation == _generation &&
        _changing == 0;
    if (!valid()) return const NoticeHealth();
    final result = await channel.invokeMapMethod<Object?, Object?>('health', {
      'mid': mid,
    });
    return valid() ? NoticeHealth.fromMap(result) : const NoticeHealth();
  }

  Future<bool> _configure(int mask, String mid, String session) async =>
      await channel.invokeMethod<bool>('configure', {
        'mask': mask,
        'mid': mid,
        'sessdata': session,
      }) ??
      false;

  /// Never prompt, grant a new account consent, or read an unused cookie.
  Future<void> synchronize() async {
    final generation = _generation;
    try {
      await _serial(() async {
        final mid = currentMid();
        final mask = await _mask(mid);
        if (_changing != 0 ||
            generation != _generation ||
            currentMid() != mid) {
          return;
        }
        if (mask == 0) return;
        if (mask < 0 || mid.isEmpty) {
          await _configure(0, '', '');
          return;
        }
        final session = sessionFor(mid);
        if (session.isEmpty) {
          await _configure(0, '', '');
        } else if (await hasPermission() &&
            generation == _generation &&
            currentMid() == mid) {
          await _configure(mask & 15, mid, session);
        }
      });
    } on PlatformException {
      // No prompt or credential diagnostics on background initialization.
    } on MissingPluginException {
      // No native work can be scheduled in host-only runtimes.
    }
  }

  Future<NoticeResult> setMask(String mid, int mask) async {
    if (mask < 0 || mask > 15) return NoticeResult.unavailable;
    final generation = _generation;
    bool active() =>
        _changing == 0 &&
        generation == _generation &&
        mid.isNotEmpty &&
        mid == currentMid();
    if (!active()) return NoticeResult.accountChanged;
    try {
      // A permission prompt can outlive an account switch: never hold the
      // revocation queue while waiting for the person or the OS.
      if (mask != 0 && !await hasPermission()) {
        final prior = await savedMask(mid);
        if (!active()) return NoticeResult.accountChanged;
        if ((mask & ~prior) == 0 ||
            await channel.invokeMethod<bool>('requestPermission') != true) {
          return NoticeResult.denied;
        }
      }
      return await _serial(() async {
        if (!active()) return NoticeResult.accountChanged;
        final session = mask == 0 ? '' : sessionFor(mid);
        if (mask != 0 && session.isEmpty) return NoticeResult.noSession;
        return await _configure(mask, mask == 0 ? '' : mid, session)
            ? NoticeResult.saved
            : NoticeResult.unavailable;
      });
    } on PlatformException {
      return NoticeResult.unavailable;
    } on MissingPluginException {
      return NoticeResult.unavailable;
    }
  }

  /// Clear native jobs, displayed notifications and encrypted credentials
  /// *before* changing the main account. Invalidate even a pending OS prompt.
  Future<void> changingAccount(Future<void> Function() change) async {
    ++_generation;
    ++_changing;
    try {
      await _serial(() async {
        final int mask;
        try {
          mask = await _mask(currentMid());
        } on MissingPluginException {
          // No native bridge/runner on this host. Once a nonzero grant is
          // observed, the configure call below must succeed before switching.
          return;
        }
        if (mask != 0 && !await _configure(0, '', '')) {
          throw StateError('无法撤销后台通知授权');
        }
      });
      await change();
    } finally {
      --_changing;
      ++_generation;
    }
  }
}

abstract final class BackgroundNotices {
  static String get mid => Accounts.main.isLogin && Accounts.main.mid > 0
      ? Accounts.main.mid.toString()
      : '';

  static final controller = NoticeCoordinator(
    const MethodChannel('piliplus/background_notices'),
    () => mid,
    (owner) {
      if (owner.isEmpty || mid != owner) return '';
      final cookie = Accounts
          .main
          .cookieJar
          .domainCookies['bilibili.com']?['/']?['SESSDATA'];
      if (cookie == null || cookie.isExpired()) return '';
      return cookie.cookie.value;
    },
  );

  static Future<void> synchronize() =>
      Platform.isAndroid ? controller.synchronize() : Future.value();

  static AppLifecycleListener? _listener;

  /// Install once, after the main account is loaded. This observes every route,
  /// including a return directly to a video rather than the home screen.
  static Future<void> accountsReady() {
    if (!Platform.isAndroid) return Future.value();
    _listener ??= AppLifecycleListener(onResume: synchronize);
    return synchronize();
  }

  static Future<void> changingAccount(Future<void> Function() change) =>
      Platform.isAndroid ? controller.changingAccount(change) : change();
}
