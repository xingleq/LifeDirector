# Life Director

Life Director 是一款用 Flutter 开发的 Android 个人生活时间线。用照片、录音和文字记录当下，随时回到过去的某一天补充内容。记录保存在手机上，无需账号或服务器。

当前源码版本为 `0.2.0+3`，应用 ID 为 `app.lifedirector.mobile`。升级已有安装时需使用同一签名覆盖安装，避免卸载造成数据丢失。

## V0.2 使用方法

- 点「＋ 记录」选择拍照、相册、录音或文字。拍摄确认、相册选完或结束录音后直接保存，不要求先写文字。
- 相册多选会合成一条记录。新建时优先按首张照片的 EXIF 拍摄时间排序，缺失时采用本次操作时间。点卡片再点照片可放大和左右翻页。
- 录音使用 AAC 单声道 M4A。首次使用需允许麦克风，可暂停、继续、取消或结束并保存。进入后台会尝试暂停录音。点卡片后可以播放、暂停和拖动进度。
- 给已有记录添加内容时，点卡片 →「追加素材」→ 拍照、相册或录音。每次追加保留原记录的发生时间、文字和草稿，素材依次排到末尾。点「编辑」补写文字或更改时间。
- 文字记录填写标题或正文后点「完成」。返回或切到后台会尝试保存草稿。新建草稿有一个位置，已有记录各自保留一份编辑草稿。
- 时间线按发生时间倒序排列，保留记录当时的日期和时区偏移。每次加载 40 条，点「更早的记录」继续。右上角可搜索标题和正文。
- 点卡片查看全文、编辑或移入回收站。编辑时只改文字不会改变时间线顺序。回收站可恢复或确认永久删除。

**当前只保存在本机，尚无备份导出或云同步。** 卸载应用、清除应用数据或丢失手机都会导致记录无法找回，请先用测试内容试用。相册导入会额外占用本机空间。回收站保留素材，永久删除会清除应用内副本，原相册文件不受影响。

数据库通过 Android 的 `noBackupFilesDir` 保存到 `libraries/main/life.db`。Drift 在后台隔离区执行 SQLite 查询。建库时直接执行 [schema-v1.sql](docs/schema-v1.sql)，保留外键、视图和变更触发器。后续结构调整需提升版本并添加迁移，禁止清库升级。

原件副本在同级 `media/`，采用 UUID 文件名。采集前在 `pending/capture/` 保存目标记录和操作类型，选定素材后记录固定附件 ID。按流复制、检查大小、计算 SHA-256、验证媒体后再整批提交。重启时尝试恢复选择结果并识别已提交批次。失败可重试或放弃。Android 若未返回选择结果、临时源文件已失效或录音尚未完成封装，可能需要重新采集。

## 真机验收

1. 在 V0.1 留一条文字记录和草稿，直接安装 V0.2，在飞行模式确认二者仍可读取。
2. 取消拍照、取消选择、拒绝麦克风权限和取消录音，确认不生成空卡片。授权麦克风后录制、暂停、继续并保存，确认时长和声音。
3. 向旧记录追加两张照片和一段录音，确认只有原卡片、排序不变。移除系统相册中的测试副本，重启应用后回看大图和播放录音。
4. 在相机前台时模拟应用进程回收，检查恢复后没有重复或错挂。将记录移入回收站再恢复，核对原件仍可用。

## 本地开发

使用 Flutter 3.44.6、Dart 3.12.2、JDK 17 和 Android SDK 36。Gradle 9.1.0 由工程的 Wrapper 管理。已安装 Platform Tools、Android 36、Build Tools 36.0.0、NDK 28.2.13676358 和 CMake 3.22.1。最低支持 Android API 24，目标为 API 36。

在工程根目录运行以下命令。

```powershell
flutter doctor -v
flutter pub get
flutter analyze
flutter test
python docs/check_schema.py -v
flutter build apk --debug
flutter build apk --release
```

调试安装包位于 `build/app/outputs/flutter-apk/app-debug.apk`。真机开启 USB 调试并授权电脑后，用 `flutter devices` 查看设备，再执行 `flutter run -d <设备ID>`。首次构建需要下载工具和依赖。

## Windows 开发机

Flutter 可以单独指定 JDK，无需改动其他 Java 项目的默认环境。将下方占位符替换为本机安装目录。

```powershell
flutter config --android-sdk "<Android SDK 目录>" --jdk-dir "<JDK 17 目录>"
```

若直接运行 `android\gradlew.bat`，请先在当前 PowerShell 会话设置 `$env:JAVA_HOME` 指向 JDK 17。通过 Flutter 构建时会自动使用上述 JDK。

Android 命令行工具 24.0 的 `sdkmanager --licenses` 提示该参数已停用，Flutter 3.44.6 的 `flutter doctor` 因此可能显示 `Android license status unknown`。此次安装的构建组件使用 `android-sdk-license`，已在 SDK 目录核对。不要仅为消除提示而接受其他可选组件的协议。

调试和性能分析构建为 Flutter 开发工具保留网络权限。主清单禁用 Android 自动备份。试用版请求麦克风权限，Media3 声明网络状态读取权限，不含 `INTERNET` 或广泛读取相册的权限。系统相机和相册选择器由 Android 提供。release 构建仍使用调试签名，正式分发前需要配置独立签名。

为避免 Windows 上插件缓存与工程跨盘时的路径错误，项目在 `android/gradle.properties` 关闭了 Kotlin 增量编译。

## 项目资料

- [首版功能、备份和私有云规划](docs/implementation-plan.md)
- [SQLite 建库脚本](docs/schema-v1.sql) 与 [数据库验证脚本](docs/check_schema.py)
- [加密格式可行性测试](docs/backup-check/archive_test.go)
