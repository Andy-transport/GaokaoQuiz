# 高考刷题 GaokaoQuiz

原生 SwiftUI iOS App（iOS 16+，iPhone + iPad）：语文、数学、英语、物理、化学、地理六科刷题，
按知识点 / 年份 / 试卷筛选，整卷作答，自己组卷，试题打印与转 PDF，
公式原生排版（TeX 子集）+ PencilKit 手写草稿板 + 公式与基础练习 + 知识点讲解 +
英语3500词（翻卡背词、系统发音、复习队列、单词小测、每日计划）。
人工智能功能（讲解 / 批改 / 手写识别批改 / 按知识点出题 / 整卷报告）支持八家服务商
（Gemini、DeepSeek、Kimi、豆包、元宝、千问、ChatGPT、Claude），
Key 由用户在 App 内自填并存入 Keychain，不进代码与仓库；无 Key 时离线刷题照常。

## 开源范围

本仓库只公开**代码**：`app/` Swift 源码、`build.sh` 构建脚本、`icon/` 图标、
`data/SCHEMA.md` 题库数据格式说明、`data/questions.example.json` 空示例题库。

**不公开**（已写入 `.gitignore`，请勿提交）：

- 题库数据本体（`data/questions.json` 及其压缩/分科文件、审计原始数据）
- 原卷图片（`data/figures/`）
- 知识点详情数据文件（`data/knowledge-detail.json`）
- 英语3500词词表数据（`data/words3500.json` 及其压缩文件；词表据开源词典 ECDICT（MIT）整理，完整词表不在本仓库分发）
- 任何 API Key / 密钥（Key 只存在用户设备 Keychain）

完整版 App 使用的题库与原卷图不在本仓库分发。

## 自备数据

按 `data/SCHEMA.md` 的格式准备自己的题库，放到 `data/questions.json`
（结构：`{"questions": [...], "knowledge": [...], "papers": [...]}`），
带图题把图片放 `data/figures/` 并在题目 `figure` 字段填文件名。
英语3500词词表自备：按 `data/words3500.example.json` 格式准备 `data/words3500.json`
（结构：`{"source": "来源说明", "words": [{"word": "abandon", "phonetic": "əˈbændən", "pos": "v.", "meaning": "抛弃；放弃", "letter": "A", "unit": 1}]}`，
字母序、每 50 词一个 unit）；无词表时构建写入空词表并在 App 内明示，不冒充完整。
只想验证代码能编译，可直接用空示例：

```bash
cp data/questions.example.json data/questions.json
bash build.sh   # 需要 macOS + Xcode，产物 artifacts/GaokaoQuiz-<版本>-unsigned.ipa（未签名）
```

无题库时 `build.sh` 会报错退出，不会生成空包冒充完整版；
CI（`.circleci/config.yml`）用空示例题库只做代码编译检查，产物不含真实题库。

## 结构

- `app/` — SwiftUI 源码（裸 swiftc 构建，无 Xcode 工程）
- `build.sh` — 编译 + 打包未签名 IPA，含包内自检（题数 / 图数 / 图标 / 版本）
- `icon/` — App 图标源图与生成脚本 `make_icon.py`
- `data/SCHEMA.md` — 题库 JSON 格式说明
