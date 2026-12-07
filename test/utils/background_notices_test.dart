import 'dart:async';

import 'package:PiliPlus/services/background_notices.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/notices');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late String current;
  late String owner;
  late int mask, prompts, cookieReads, configured;
  late bool permitted, acceptConfigure;
  Completer<bool>? pendingPermission;
  late NoticeCoordinator notices;
  late int healthReads;
  setUp(() {
    current = '101';
    owner = '';
    mask = prompts = cookieReads = configured = 0;
    permitted = false;
    healthReads = 0;
    acceptConfigure = true;
    pendingPermission = null;
    notices = NoticeCoordinator(channel, () => current, (mid) {
      ++cookieReads;
      return mid == current && current.isNotEmpty ? 'dummy-session' : '';
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'mask':
          return owner.isEmpty || call.arguments['mid'] == owner ? mask : -1;
        case 'permission':
          return permitted;
        case 'health':
          ++healthReads;
          expect(call.arguments, {'mid': current});
          return {
            'scheduled': true,
            'success': {'1': 150000, '2': 0, '4': 'malformed', '8': -1},
          };
        case 'requestPermission':
          ++prompts;
          return pendingPermission?.future ?? false;
        case 'configure':
          if (!acceptConfigure) return false;
          ++configured;
          mask = call.arguments['mask'] as int;
          owner = call.arguments['mid'] as String;
          expect(call.arguments['sessdata'], mask == 0 ? '' : 'dummy-session');
          return true;
        default:
          throw UnimplementedError();
      }
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('status shows only valid successes; reading never schedules or reads a cookie', () async {
    final health = await notices.health(current);
    expect(health.scheduled, isTrue);
    expect(health.success, {1: DateTime.fromMillisecondsSinceEpoch(150000)});
    expect([healthReads, configured, cookieReads, prompts], [1, 0, 0, 0]);
  });

  test(
    'status for a signed out or former account is empty without native access',
    () async {
      expect((await notices.health('102')).success, isEmpty);
      current = '';
      expect((await notices.health('')).scheduled, isFalse);
      expect(healthReads, 0);
    },
  );

  test(
    'default is silent: no schedule, permission prompt or cookie access',
    () async {
      await notices.synchronize();
      expect([mask, configured, prompts, cookieReads], [0, 0, 0, 0]);
    },
  );
  test('refused permission does not authorize or save any session', () async {
    expect(await notices.setMask(current, 15), NoticeResult.denied);
    expect([configured, cookieReads, prompts], [0, 0, 1]);
  });
  test(
    'four categories, same owner resume and last category withdrawal',
    () async {
      permitted = true;
      expect(await notices.setMask(current, 15), NoticeResult.saved);
      expect(await notices.savedMask(current), 15);
      await notices.synchronize();
      expect(mask, 15);
      expect(await notices.setMask(current, 5), NoticeResult.saved);
      permitted = false;
      expect(await notices.setMask(current, 1), NoticeResult.denied);
      expect(prompts, 0);
      expect(await notices.setMask(current, 0), NoticeResult.saved);
      expect([owner, mask, prompts], ['', 0, 0]);
    },
  );
  test(
    'mismatch at startup withdraws old consent without reading new cookie',
    () async {
      mask = 15;
      owner = '102';
      await notices.synchronize();
      expect([owner, mask, cookieReads, prompts], ['', 0, 0, 0]);
    },
  );
  test(
    'switch is not blocked by permission prompt and cannot rearm old consent',
    () async {
      pendingPermission = Completer<bool>();
      final enabling = notices.setMask(current, 8);
      while (prompts == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      await notices.changingAccount(() async => current = '102');
      pendingPermission!.complete(true);
      expect(await enabling, NoticeResult.accountChanged);
      expect([owner, mask, cookieReads], ['', 0, 0]);
    },
  );
  test('failed native revocation cannot switch to another account', () async {
    owner = current;
    mask = 1;
    acceptConfigure = false;
    await expectLater(
      notices.changingAccount(() async => current = '102'),
      throwsStateError,
    );
    expect(current, '101');
  });
  test(
    'signed-out and never-enabled accounts do not require a native wipe',
    () async {
      acceptConfigure = false;
      await notices.changingAccount(() async => current = '');
      expect([current, configured], ['', 0]);
    },
  );
  test('hosts without a native scheduler can switch accounts', () async {
    messenger.setMockMethodCallHandler(channel, null);
    await notices.changingAccount(() async => current = '102');
    expect(current, '102');
  });
}
