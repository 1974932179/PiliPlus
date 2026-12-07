import 'dart:io' show Platform;

import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:nm/nm.dart';

abstract final class ConnectivityUtils {
  static Future<bool> get isWiFi async => (await playbackNetwork).isWiFi;

  // Take a single snapshot for track selection and per-file buffering.
  static Future<({bool isWiFi, bool androidCellular})>
  get playbackNetwork async {
    try {
      if (Platform.isLinux) {
        final client = NetworkManagerClient();
        try {
          await client.connect();
          final isWiFi = switch (client.metered) {
            NetworkManagerMetered.yes ||
            NetworkManagerMetered.guessYes => false,
            _ => true,
          };
          return (isWiFi: isWiFi, androidCellular: false);
        } finally {
          await client.close();
        }
      }
      if (!PlatformUtils.isMobile) {
        return (isWiFi: false, androidCellular: false);
      }
      final types = await Connectivity().checkConnectivity();
      return (
        isWiFi: types.contains(ConnectivityResult.wifi),
        androidCellular:
            Platform.isAndroid &&
            types.length == 1 &&
            types.single == ConnectivityResult.mobile,
      );
    } catch (_) {
      return (isWiFi: true, androidCellular: false);
    }
  }
}
