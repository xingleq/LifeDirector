<p align="center">
  <img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="84" alt="Life Director 图标">
</p>

<h1 align="center">Life Director 手记</h1>

<p align="center"><strong>用一条手记，收好那天的照片、文字、视频和声音。</strong></p>

<p align="center">
  <a href="https://github.com/xingleq/LifeDirector/releases/download/v1.0.0/LifeDirector-1.0.0-8.apk"><strong>下载 Android 版 1.0.0</strong></a>
  · <a href="https://github.com/xingleq/LifeDirector/releases/tag/v1.0.0">发布说明</a>
  · <a href="docs/guide.md">使用手册</a>
</p>

<p align="center">Android 7.0 及以上　·　无需账号　·　离线可用</p>

主分支已包含 [1.1 拾光的功能与升级说明](docs/v1.1-preview.md)。目前公开下载的版本仍为 1.0.0。

## 给一张照片，留一段声音

早上七点，在海边拍下日出。再打开这条手记，点「追加素材」，录下 18 秒海浪声。晚上补一句「日出只看了几分钟，鞋子里的沙子倒了一路。」三次打开，时间线上还是早上七点的那一条。

| 生活时间线 | 同一条手记里的照片 | 回听追加的录音 |
| :---: | :---: | :---: |
| [![生活时间线](docs/screenshots/timeline.png)](docs/screenshots/timeline.png) | [![同一条手记里的照片](docs/screenshots/detail.png)](docs/screenshots/detail.png) | [![回听追加的录音](docs/screenshots/playing.png)](docs/screenshots/playing.png) |

点首页下方的「记录」就能[直接拍照、录像、录音、导入或写字](docs/screenshots/record.png)。可以先保存素材，以后再补标题和正文。文字编辑支持草稿，附件可排序、移除和恢复。

## 按日子找，或随手翻翻

- **月历与照片墙**　展开月历，用当天的封面找记录。点「照片墙」看整月照片，点开可放大、左右翻页。
- **回忆放映厅**　点底部「回忆」，滑动浏览或点「随机回忆」。从放映厅可以回到原手记继续补充。
- **搜索与整理**　输入标题、正文、分类或标签中的关键词，也能组合多个标签筛选。

| 在月历上找一天 | 一整月的照片墙 | 星夜紫 · 回忆放映厅 |
| :---: | :---: | :---: |
| [![在月历上找一天](docs/screenshots/calendar.png)](docs/screenshots/calendar.png) | [![一整月的照片墙](docs/screenshots/photos.png)](docs/screenshots/photos.png) | [![星夜紫 · 回忆放映厅](docs/screenshots/dusk.png)](docs/screenshots/dusk.png) |

## 看看去年今天，也看看这一年

**那年今日**把往年同一天的手记放在一起。想看看哪段时间最常记录，可以从年度统计点进某个月，再点有记录的日子，回到那天的手记。统计还包括记录天数、最长连续天数、分类标签和素材时长。

| 那年今日 | 年度统计 | 月度统计 |
| :---: | :---: | :---: |
| [![那年今日](docs/screenshots/today.png)](docs/screenshots/today.png) | [![年度统计](docs/screenshots/annual.png)](docs/screenshots/annual.png) | [![月度统计](docs/screenshots/month-night.png)](docs/screenshots/month-night.png) |

## 把手记留在自己手里

在「更多 → 偏好与隐私」里，可以让杏子橙和星夜紫在早晚 7 点自动切换，也可以固定一种配色。[今日灵感](docs/screenshots/prompts.png)偶尔会邀请你拍一张、录段视频，或说声谢谢。可以换一句、当天收起，或长期关闭。

| 偏好与隐私 | 加密备份与恢复 | 存储空间 |
| :---: | :---: | :---: |
| [![偏好与隐私](docs/screenshots/privacy.png)](docs/screenshots/privacy.png) | [![加密备份与恢复](docs/screenshots/backup.png)](docs/screenshots/backup.png) | [![存储空间](docs/screenshots/storage.png)](docs/screenshots/storage.png) |

- **本机隐私**　正式版未申请互联网权限。可开启应用锁，用系统锁屏凭据或受支持的生物识别解锁。屏幕保护限制截屏、录屏和最近任务预览。应用锁保护查看入口，本机资料库没有额外加密。
- **备份与换机**　在「更多 → 数据与备份」导出完整加密包，回读通过后手动复制到电脑。换机时选取备份并输入原密码。可按 7、14 或 30 天提醒，也可以关闭提醒。
- **空间与完整性**　按大小和类型查看附件，分别管理已移除的素材和回收站。可主动检查数据库、原件大小和内容摘要，清理前先核对备份。

> **卸载应用或清除数据会删除手机里的手记。** 请在手机之外保留经验证的加密备份，密码单独保管。遗失备份密码后无法找回。详见[整库备份与换机](docs/guide.md#整库备份与换机)。

## 项目资料

[开发与构建](docs/development.md) · [数据库结构](docs/schema-v1.sql) · [设计方案](docs/implementation-plan.md) · [签名备份](docs/release-signing.md) · [验收结果](docs/v1-readiness.md) · [更多原始截图](docs/screenshots)

截图来自 Android 15 模拟器运行的 V1.0.0 正式版。手记、标签及统计数据为演示内容，环境声为合成样本。[示例照片来源](docs/screenshots/README.md)。
