# Google Play 商店信息清单（英文 en-US，首发）

> 来源：AppStore元数据.md（美区英文首发口径）。Play 后台默认语言为 zh-CN，需新增英文（en-US）语言后填写；以下字段均为英文。

## 基本信息

| Play 字段 | 填写内容 |
| --- | --- |
| App 名称（Name，≤30） | Echoes of Time |
| 简短说明（Short description，≤80） | Private family memory book — gather photos, stories and voice recordings for the ones you love, kept only on your device. |
| 主分类（Category） | Lifestyle |
| 隐私政策网址（Privacy policy URL） | https://csmyhapy.github.io/echoes-of-time/privacy.html |
| 支持网址（Support URL） | https://csmyhapy.github.io/echoes-of-time/support.html |
| 营销网址 | 留空（无官网） |
| 内容分级 | Everyone（对应 iOS 4+，问卷全部 None/不收集） |
| 数据安全（Data safety） | 不收集任何数据（Data not collected）：无账号、无服务器、无分析、无广告、无崩溃上报；照片/录音/文字/留言仅存本机；不获取位置、联系人、设备标识；支付由 Google 处理，App 不接触卡号。 |

## 完整说明（Full description，整段粘贴）

```
Echoes of Time turns your phone into a private family memory book — a place to gather a loved one's photos, stories, and voice recordings, and preserve them for your children and grandchildren. Everything stays on your device: no account, no server, no cloud upload, no tracking.

BUILD A LIFE STORY, CHAPTER BY CHAPTER
• Create a person's archive and arrange chapters by era — childhood, youth, career, family, later years.
• Add photos to each chapter and write the story behind them in your own words.
• Record voice narration for the person, a chapter, or a single photo, and listen back anytime.
• Leave family messages next to a chapter or photo so relatives can contribute their own memories.

TWO MODES FOR TWO ROLES
• Editor mode: you (the child or family member) build and edit the archive with normal-size text.
• Reader mode: switch to a large-text, large-button read-only view so older relatives can browse and listen on their own.

KEEP IT PRIVATE
• All photos, audio, and text are stored only on this device. Nothing is uploaded, collected, or analysed.
• Lock the app with device biometrics so only you can open it.
• Export a beautifully formatted PDF memory book or a backup archive file, and move or restore it yourself.

MADE FOR FAMILIES
• Works offline, anywhere — no internet needed to record or read.
• Available in English, Chinese, Spanish, French, German, Italian, Dutch, Portuguese (Brazil), Japanese, and Korean.
• Free to explore with a built-in demo; unlock unlimited chapters, photos, voice notes, messages, PDF export, and sharing with the lifetime Full Version.

Echoes of Time is for anyone who wants to save a parent's or grandparent's story before it is lost — quietly, privately, and on your own phone.
```

## 素材对应

| Play 素材 | 文件 | 规格 |
| --- | --- | --- |
| 应用图标 App icon | `icon-512.png` | 512×512 PNG（由 iOS AppIcon-1024 缩放） |
| 手机截图（5 张） | `screenshots/01_home.png` … `05_reader.png` | 1290×2796 PNG 竖屏 |
| 特色图 Feature graphic 1024×500 | **缺失，需生成** | 1024×500 PNG，棕褐暖色调 |

## 待办（商店信息之外）

- Play 内购商品需在后台另行创建：`life.lifememory.echosoftime.basic` / `.upgrade_full` / `.full`（非消耗型，价格口径见 AppStoreConnect配置清单.md，Play 侧按 Google 定价档映射）。
- 调试符号 zip 未上传（非阻断警告）。
- 内部测试人员邮箱尚未添加。
