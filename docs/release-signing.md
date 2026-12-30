# Life Director 正式签名与换机

V0.5.1 起，正式应用 ID 为 `app.lifedirector.journal`，名称为「Life Director 手记」。调试版为 `app.lifedirector.journal.debug`。试用版 `app.lifedirector.mobile` 通过完整加密备份迁移数据，步骤见 [README](../README.md)。

正式签名证书的 SHA-256 指纹为

```text
A1C59187476FF4BE4E0341C8B739CCDAF725452F6D0877B3B448E8D83579869B
```

这是公开的证书指纹。每个 APK 的文件校验值会随构建变化。[Android 的签名规则](https://developer.android.com/studio/publish/app-signing#considerations)要求持续保管原签名密钥。签名仅用于发布更新。手记的加密备份文件、密码和签名密钥各自独立。

## 现在先做一次离线备份

正式密钥已生成，**不要再次初始化**。当前 Windows 用户目录的 `.lifedirector\signing` 下有 `release.p12` 和 `password.dpapi`。随机密码由 [Windows DPAPI](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.security/convertfrom-securestring) 保护。直接拷贝这两个文件到新电脑可能无法解锁。不要把它们放入 Git、聊天或 Release。

1. 接入可离线保存的存储设备。下面以 E 盘为例，改成实际盘符和一个尚不存在的文件名。
2. 在项目根目录以日常使用的 Windows 账户打开 PowerShell 7.2 以上版本。运行下面的命令，只在本机输入两遍新密码。建议用密码管理器随机生成至少 20 位英文、数字和符号的组合。工具要求至少 16 位可打印 ASCII 字符，不含空格。
3. 看到 `Portable signing key verified.` 后确认文件位于离线设备，将密码单独保管。建议再保留一份独立副本。重装系统前务必完成这一步。

```powershell
$jdk = 'D:\softs\java\jdk-17'
.\tool\release.ps1 -Action Backup -Archive 'E:\LifeDirector-signing.p12' -Jdk $jdk
```

## 在另一台电脑恢复

先准备好同一项目、PowerShell 7 和 JDK 17。在新电脑上执行以下命令，按提示输入便携备份密码。脚本会核对证书，然后用新 Windows 账户保护重新生成的本机密码。遇到已有签名目录会停止，不会覆盖。请核对输出指纹与本页一致。

```powershell
$jdk = 'D:\softs\java\jdk-17'
.\tool\release.ps1 -Action Restore -Archive 'E:\LifeDirector-signing.p12' -Jdk $jdk
.\tool\release.ps1 -Action Check -Jdk $jdk
```

## 构建更新

在可信的本地工程中按 [开发环境说明](../README.md#本地开发) 准备依赖和归档组件。升级 `pubspec.yaml` 中的版本和构建号，保持应用 ID 和签名一致。

```powershell
$jdk = 'D:\softs\java\jdk-17'
.\tool\release.ps1 -Action Build -Jdk $jdk
$env:JAVA_HOME = $jdk
& 'D:\softs\Android\Sdk\build-tools\36.0.0\apksigner.bat' verify --print-certs .\build\app\outputs\flutter-apk\app-release.apk
```

检查签名指纹后再安装。若遇到冲突，保留原应用，核对包名、签名和构建号。不要通过卸载或清除数据解决签名冲突。

独立分支的开发者可以直接构建调试版。如需建立独立发行版本，请使用自己的应用 ID，在独立账户上运行一次 `-Action Initialize`，并把脚本中的公开指纹改为自己的证书指纹。正式项目只能使用原密钥。
