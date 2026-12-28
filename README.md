# ChaDao 查到 

> **Main development repository / 开发主仓（2026-12-27 迁移定版）** — formerly `cha-dao-oss`, now `JoshLabs-App/cha-dao`. The private archive is `cha-dao-old` (frozen backup, full history + content data). This repo is code + empty structure only: B-class content (lesson/scripture text, BGM/music tracks, art packs) is never committed here — the Gate workflow (gitleaks + content check) enforces it.
>
> 本仓为开发主仓（原 `cha-dao-oss`）；私有仓 `cha-dao-old` 为冻结备份。本仓只含代码与空结构，B 类内容（讲义/经文/BGM/美术）绝不入仓，Gate 门禁自动拦截。


A small-group Bible study tool: a web kernel, native iOS/Android shells, a lesson schema and templates, and build scripts.

小组查经工具：Web 内核、iOS/Android 原生壳、讲义 Schema 与模板、构建脚本。

> This repository is a open-source main repository: **code and empty content
> structure only**, with no commit history. Content data, internal documents
> and credentials are excluded.
>
> 本仓为干净开源快照：**只含代码与空内容结构**，无提交历史；内容数据、内部文档与凭证均已排除。

## Run / 运行

Web kernel: `cd kernel && npm install && npm run dev`. Worker: `cd worker && npm install` then configure your own `wrangler.toml`. iOS: open `ios/` (XcodeGen `project.yml`); Android: open `android/` in Android Studio. Content packs (Bible text, lessons) are loaded at runtime and are not in this repo — see `data/README.md`.

Web 内核：`cd kernel && npm install && npm run dev`。Worker：`cd worker && npm install` 后自行配置 `wrangler.toml`。iOS：打开 `ios/`（XcodeGen `project.yml`）；Android：用 Android Studio 打开 `android/`。内容包（经文、讲义）运行时加载，不在本仓——见 `data/README.md`。

## Content & copyright / 内容与版权

**No Bible text and no lesson content is included.** The Chinese Union Version (和合本) text and all study-lesson content are copyrighted works of their respective rights holders; they are deliberately excluded. `data/` and `series/` contain only empty structure and a placeholder example. To run the app with real content you must obtain your own licence/permission from the rights holders and supply the data files yourself at runtime.

**本仓不含任何经文与讲义内容。**和合本经文与全部查经讲义的版权归各自权利人所有，已刻意排除；`data/`、`series/` 只留空结构与占位示例。如需带真实内容运行，须自行向权利人取得授权，并在运行时自行提供数据文件。

## License / 许可证

Code is licensed under **AGPL-3.0** — see [LICENSE](LICENSE).
代码以 **AGPL-3.0** 许可证发布，见 [LICENSE](LICENSE)。

## Trademark / 商标

The project name, logos and brand artwork are trademarks of JoshLabs and are
**not** licensed under AGPL-3.0. Forks must use a different name and branding.
项目名称、标志与品牌美术为 JoshLabs 商标，**不在** AGPL-3.0 授权范围内；派生项目须改用其他名称与品牌。

## Contributing / Security

See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).

---

**AskBible 官网 / Official site: [https://askbible.me](https://askbible.me)** · Built by [JoshLabs](https://joshlabs.app)
