# 从源码构建 PiliPlus Android 版

先备好 Git、PowerShell 7、JDK 17 或 21、Android SDK Platform 37，以及和 Flutter 匹配的 NDK，并接受相应的 SDK 许可。项目锁定 Flutter **3.47.9** 和依赖版本，Gradle 用仓库里的 wrapper，不用为了编包专门装 Android Studio 界面。

上游给 Flutter 和 material_ui 打了补丁，所以别拿日常用的 SDK 直接跑。下面这些 PowerShell 命令从仓库根目录执行，会在旁边放一份专用 SDK 和 Pub 缓存。第一次拉依赖需要联网。

```powershell
git clone --depth 1 --branch 3.47.9 https://github.com/flutter/flutter.git ../flutter-pili
$sdk = (Resolve-Path ../flutter-pili).Path
$env:PUB_CACHE = [IO.Path]::GetFullPath((Join-Path $PWD '../pub-cache-pili'))
$env:PATH = (Join-Path $sdk 'bin') + [IO.Path]::PathSeparator + $env:PATH
$env:FLUTTER_WINDOWS = 'false'  # 只构建 Android，不需要 Windows 桌面插件符号链接
flutter pub get --enforce-lockfile
./tool/prepare_android.ps1 -FlutterSdk $sdk -PubCache $env:PUB_CACHE -Apply
flutter test --no-pub test/utils/local_like_marks_test.dart test/utils/local_watch_marks_test.dart test/player/parallel_vod_plan_test.dart test/pages/video_end_panel_test.dart test/pages/video_end_viewport_test.dart test/pages/video_end_session_test.dart test/pages/video_end_interactions_test.dart
flutter build apk --debug --target-platform android-arm64 --no-pub
```

第一次用 `-Apply` 会修改这份专用 SDK 和缓存里的 material_ui，已经打过的补丁不会重复打。以后只想检查，可以换成 `-VerifyOnly`。Windows 上目录短一点比较省事。编好的包在 `build/app/outputs/flutter-apk/`。

上面的 debug 包拿来自测就行。要做正式包，自己保管好发布密钥，按 [android/key.properties.example](../android/key.properties.example) 在本机配置 `android/key.properties`，再跑 `flutter build apk --release --split-per-abi --no-pub`。别提交密钥或密码。发 APK 时记得给**对应的完整源码**打标签，把构建步骤、许可证和第三方声明一起发，不能只贴一个上游地址。其他包名或签名的 App 也不能用这个包覆盖更新。

只想打源码包的话，先用 `python tool/package_source.py --list` 看清单，再用 `python tool/package_source.py --output ../PiliPlus-LikeMarks-source.zip` 生成一个新文件。这个工具只打包，不上传；新增文件先审核再加清单，别把整个开发目录压进去。

## 重新生成 JNI 绑定

从仓库根目录运行 `dart run tool/jnigen.dart`。
