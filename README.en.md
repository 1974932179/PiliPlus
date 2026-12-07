# PiliPlus

[中文](README.md) | English

Ever get the same few videos in your feed and wonder whether you've already watched or liked them? Bilibili's likes list and watch history only go back so far. This version puts “Watched” and “Previously liked” badges on thumbnails so you can tell at a glance.

**This version starts tracking likes and watched videos when you first use it on this device.** Your earlier likes and watch history aren't imported automatically.

This is an unofficial Android fork of [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus). Give it a try and open an issue in this repository if something goes wrong.

## What this fork adds

Open the **我的** (Me) tab and tap the settings gear at the top right. The paths below use the labels shown in the app.

- **Previously liked:** Liking a video saves a mark on this device for the current account. The badge appears in the feed, watch history, search, creator pages and collections.  
  **隐私设置 → 打开视频时补记旧赞** (remember existing likes when opening a video) is on by default. With it on, reopening a video saves the like on this device if Bilibili still shows it as liked. To check a missing badge, enter the video's BV ID under **检查单条视频的点赞记录** on the same page.
- **Watched:** A regular upload gets a badge after 10 seconds of playback in total.  
  **隐私设置 → 在本机记录看过** (remember watched videos on this device) is on by default.
- **Parallel playback:** Loads several parts of a video at once and uses backup routes when available. Try it if playback stalls at your preferred quality.  
  **音视频设置 → 原画质多线路播放（实验）** (experimental parallel playback) is off by default. Reopen the video after changing it.
- **Prefer HEVC for 4K:** At **4K 超高清**, the player picks HEVC when available, then falls back to your usual codec order.  
  **音视频设置 → 4K 优先 HEVC** (prefer HEVC for 4K) is on by default.
- **End screen:** Matches the layout of the official Bilibili app.  
  To stay on the recommendations when a regular video ends, select **播放器设置 → 播放顺序 → 播完暂停** (pause at the end).

> [!IMPORTANT]
> **Don't uninstall before updating!** This device keeps your “Previously liked” and “Watched” badges in the app's data. Uninstalling or clearing that data deletes the records. To keep them, install this fork's new APK over the existing app. Both APKs must have the same signature.

## Credits

The ideas for this fork's additions are mine. I implemented them through **vibecoding**.

The parallel reader uses [lemonteaau’s Dart port](https://github.com/lemonteaau/PiliPlus/tree/34980a14569d376dbc7158bea7d26b086eba5a3d/lib/services/thread_ripper) of [MrTangLuyao’s Bilibili-thread-ripper](https://github.com/MrTangLuyao/Bilibili-thread-ripper). This fork keeps PiliPlus’s [GPLv3 license](LICENSE) and the [original MIT notice](lib/plugin/pl_player/utils/btr/LICENSE-MIT.txt).

[Android build instructions](tool/README.md)
