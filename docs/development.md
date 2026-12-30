# Life Director 1.2 开发指南

## 本地开发

使用 Flutter 3.44.6、Dart 3.12.2、JDK 17 和 Android SDK 36。Gradle 9.1.0 由工程的 Wrapper 管理。已安装 Platform Tools、Android 36、Build Tools 36.0.0、NDK 28.2.13676358 和 CMake 3.22.1。最低支持 Android API 24，目标为 API 36。

加密组件使用 Go 1.27.4，工具版本锁定在 [go.mod](../native/vault/go.mod)。在 PowerShell 设置本次会话的 `JAVA_HOME`、`ANDROID_HOME` 和 `ANDROID_NDK_HOME` 指向 JDK 17、Android SDK 和 NDK 根目录。在工程根目录运行以下命令。首次构建或修改 Go 代码后需要运行 `native/build.ps1`，生成的 AAR 不入库。

```powershell
flutter doctor -v
flutter pub get
.\native\build.ps1
Push-Location native/vault
go test ./...
go test -c -o ../../build/vault-test.exe
Pop-Location
$env:LD_TEST_VAULT = "$PWD\build\vault-test.exe"
flutter analyze
flutter test
python docs/check_schema.py -v
flutter build apk --debug
.\tool\release.ps1 -Action Build -Jdk $env:JAVA_HOME
```

调试安装包位于 `build/app/outputs/flutter-apk/app-debug.apk`。真机开启 USB 调试并授权电脑后，用 `flutter devices` 查看设备，再执行 `flutter run -d <设备ID>`。首次构建需要下载工具和依赖。

## Windows 开发机

Flutter 可以单独指定 JDK，无需改动其他 Java 项目的默认环境。将下方占位符替换为本机安装目录。

```powershell
flutter config --android-sdk "<Android SDK 目录>" --jdk-dir "<JDK 17 目录>"
```

若直接运行 `android\gradlew.bat`，请先在当前 PowerShell 会话设置 `$env:JAVA_HOME` 指向 JDK 17。通过 Flutter 构建时会自动使用上述 JDK。

Android 命令行工具 24.0 的 `sdkmanager --licenses` 提示该参数已停用，Flutter 3.44.6 的 `flutter doctor` 因此可能显示 `Android license status unknown`。此次安装的构建组件使用 `android-sdk-license`，已在 SDK 目录核对。不要仅为消除提示而接受其他可选组件的协议。

调试和性能分析构建为 Flutter 开发工具保留网络权限。主清单禁用 Android 自动备份。正式版请求麦克风权限，Media3 声明网络状态读取权限，不含 `INTERNET` 或广泛读取相册的权限。系统相机和相册选择器由 Android 提供。调试版有独立的 `.debug` 后缀。正式构建需要原签名密钥，详见[签名备份与恢复](release-signing.md)。

为避免 Windows 上插件缓存与工程跨盘时的路径错误，项目在 `android/gradle.properties` 关闭了 Kotlin 增量编译。

## 文件与数据库

初始数据库保存在 Android 的 `noBackupFilesDir/libraries/main/life.db`。恢复后由 `noBackupFilesDir/active` 记录当前和上一个目录名。Drift 在后台隔离区执行 SQLite 查询。新建库先执行 [schema-v1.sql](schema-v1.sql)，再依次应用 [V2](../lib/data/schema_v2.dart) 和 [V3](../lib/data/schema_v3.dart) 迁移。数据库版本为 3，备份容器格式仍为 1。恢复时先按原始版本核验快照，再迁移确认过的副本。

原件副本在同级 `media/`，采用 UUID 文件名。采集前在 `pending/capture/` 保存目标记录和操作类型，选定素材后记录固定附件 ID。按流复制、检查大小、计算 SHA-256、验证媒体后再整批提交。重启时尝试恢复选择结果并识别已提交批次。失败可重试或放弃。Android 若未返回选择结果、临时源文件已失效或录音尚未完成封装，可能需要重新采集。
