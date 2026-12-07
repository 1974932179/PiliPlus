# PiliPlus

中文 | [English](README.en.md)

你刷视频的时候，是不是也总被推荐回那几个视频，又想不起来自己到底看没看过、点没点过赞？你 B 的点赞列表和历史记录都有上限，旧记录被顶下去以后就难找了。这个版本把「看过」和「之前点过赞」直接标在封面上，下次刷到一眼就知道。

**从你开始在这台设备上用这个版本起，才会记录点赞和「看过」。** 以前的点赞列表和观看历史不会自动导入。

这是基于 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus/tree/217fb54f51f6764176319bbdedab2a7522d75401) 的非官方 Android 分支。欢迎大家试试，遇到问题可以在本仓库提 Issue。

## 这个分支加了什么

设置入口在「我的」页右上角，点齿轮就能找到下面这些选项。

- **之前点过赞**：点赞成功就自动按账号记在本机，首页、历史、搜索、UP 主页和合集的封面都能看到标记。  
  「隐私设置 → 打开视频时补记旧赞」默认开启。开着时，你重新点开一条旧视频，如果 B 站仍显示已赞，就会把这个赞补记到本机。某条视频没标？在同一页点「检查单条视频的点赞记录」，输入 BV 号就能查。
- **看过**：同一条投稿累计看够 10 秒，封面就会标上「看过」。  
  「隐私设置 → 在本机记录看过」默认开启。
- **原画质多线路播放**：同时加载同一视频的多个片段，有备用线路时也会用。原画质看着卡的话，可以试试。  
  「音视频设置 → 原画质多线路播放（实验）」默认关闭，改完重新点开视频就生效。
- **4K 优先 HEVC**：选「4K 超高清」时优先用 HEVC，没有就按原来的编码顺序播放。  
  「音视频设置 → 4K 优先 HEVC」默认开启。
- **片尾推荐**：和 B 站官方客户端样式相同。  
  想让普通视频播完后停在推荐页，选「播放器设置 → 播放顺序 → 播完暂停」。

> [!IMPORTANT]
> **一定不要先卸载！** 点赞和「看过」标记都存在这台设备的应用数据里，卸载或清除应用数据会把它们一起删掉。更新时直接用本分支同签名的新版 APK 覆盖安装，就能保留记录。

## 声明与致谢

本分支新增功能的想法来自本人，实现为 **vibecoding**。原客户端来自 PiliPlus，沿用 [GPLv3](LICENSE)。

多线路播放改自 [lemonteaau 的 Dart 移植](https://github.com/lemonteaau/PiliPlus/tree/34980a14569d376dbc7158bea7d26b086eba5a3d/lib/services/thread_ripper)，算法来自 [MrTangLuyao 的线程撕裂者](https://github.com/MrTangLuyao/Bilibili-thread-ripper)。[移植说明](lib/plugin/pl_player/utils/btr/NOTICE.md) · [原 MIT 许可](lib/plugin/pl_player/utils/btr/LICENSE-MIT.txt)

[从源码构建 Android 版](tool/README.md)
