# 1.1.0 待发基线 · 归档说明

> 适用 App：Echoes of Time: My Story（`life.lifememory.echosoftime`）
> 归档日期：2026-12-22
> 状态：代码暂保持显示版本 **1.0.2(6)**；本批改动并入 **1.1.0(1)** 待发基线，真机验收后再升版本号、Archive、上传 TestFlight / App Store Connect。
> 编译：仅通过 Debug 模拟器编译预检，**尚未在真机运行**。

## 一、本批已纳入代码的改动

### 1. 繁体中文双地区本地化（zh-TW / zh-HK）
- `AppState.swift`：语言枚举新增 `.zhTW` / `.zhHK`；设备语言识别按地区与文字标记分流——`tw` / `hant` → 台湾，`hk` / `mo` → 港澳，`hans` / `cn` / `sg` → 简体，裸 `zh` 兜底简体（避免大陆设备误判为繁体）。
- `Info.plist`：支持语种清单加入 `zh-TW`、`zh-HK`。
- 新增 `Resources/zh-TW.lproj/Localizable.strings`、`Resources/zh-HK.lproj/Localizable.strings`（各 311 行）。
- 语言显示名：繁體中文（台灣）、繁體中文（港澳）。

### 2. 台 / 港示例档案与本地口音旁白
- `DemoData.swift`：
  - `insertTaiwan`：人物「林玉貞」（1938–2020，臺南菜市場一生）；
  - `insertHK`：人物「陳少芳」（1940–2021，香港唐樓、茶餐廳與製衣廠打工）；
  - 按当前语言分流插入；按人名反查档案所属语言。
- 18 条本地合成旁白（`Resources/DemoVoices/`）：台湾 9 条（系统语音 Grandma，中文台湾）、港澳 9 条（Sinji，粤语），AAC 44.1kHz 单声道；时长清单见 `Scripts/demo_voices_manifest.json`，并在 DemoData 回填真实时长。
- 合成与工程注册脚本：`Scripts/gen_demo_voices.py`（`say` + `afconvert` 本地合成，无外部 API 凭据）、`Scripts/register_demo_voices.py`（向 pbxproj 幂等注册音频）。

### 3. 视图与文案的繁中分支
- `MessageSection.swift`：留言「查看全部 / 收起」、AI 协助提示词的中文判定补繁中。
- `NodeDetailView.swift`：照片「展开全部 / 收起」繁中分支。
- `PersonDetailView.swift`：章节顺序提醒模板、时间线「展开全部」繁中分支。
- `PrivacyPolicyView.swift`：新增繁中整段隐私政策（标题、更新日期、导航标题、联系行、摘要及十节正文）。
- `PDFExporter.swift`：分享网页 HTML `lang` 标记跟随当前界面语言；人生故事标题、目录、画册脚注、结尾页改走本地化 key（`pdf.lifeStory.title` / `pdf.toc.title` / `pdf.album.footnote` / `pdf.closing`）。
- 10 个已有语种 strings 补齐上述 PDF key。

### 4. 工程注册
- `project.pbxproj`：为 18 条旁白音频补全 BuildFile / FileReference / DemoVoices 分组 / Resources 阶段四处注册；接入 zh-TW、zh-HK 本地化目录。

## 二、遗留待办（1.1.0 打包上传前处理或复核）

1. **非中英语种 PDF 文案英文兜底**：`pdf.lifeStory.title` / `pdf.toc.title` / `pdf.album.footnote` / `pdf.closing` 在 es/fr/de/it/ja/ko/nl/pt-BR 暂为英文，需本地化。
2. **港澳用词差异**：zh-HK 与 zh-TW 文案目前一致，港澳本地用词 / 用字尚未做本地化区分（如裝置 / 設備、程式 / 應用等口径待统一）。
3. **桌面显示名**：`InfoPlist.strings` 繁中桌面名尚未补。
4. **系统权限弹窗文案**：麦克风、面容 ID / 触控 ID 的系统权限说明未本地化。
5. **台 / 港示例素材**：照片仍复用简中 `demo_zh_*` 场景图；TTS 为系统合成声，自然度待真机试听确认。
6. **PDF 字体族**：画册导出未切换繁体（TC）字形；AI 协助提示词繁中复用简体模板。
7. **健壮性修复项待真机验收**：照片导入失败提示与计数、档案包导入回滚、网格缩略图下采样、录音权限被拒引导等（已入代码，尚未真机跑通）。
8. **审核备注过期**：App Store Connect 后台「App 审核信息」备注仍是 1.0.1(5) 旧文案（示例角色 Eleanor 等），提交 1.1.0 前需更新。

## 三、版本与发布现状（事实记录）

- 线上当前版本：**1.0.2(6)**，已于 App Store Connect 手动发布，可售范围 **175 个国家或地区**；欧盟 27 国仍受 DSA 交易商核验阻塞限制（待 #141 解除）。
- 本仓库 `main` 与 `origin/main` 同步；本批改动为 1.0.2(6) 发布之后的新增工作区内容。
- 本轮未上传 TestFlight、未提交 App Store Connect；本地未打包 Release。
