# Snow Speaks App 开发入口

Flutter 工程在 `scene-preview/`。API 和管理端位于同根的 `server/`、`admin/`。本地验证使用 Flutter 测试、`node --test tools/*.test.mjs`、`npm test` 和 `node tools/verify-local-baselines.mjs`。试课运行与正式接入分别按当前验证说明核对。

## V11 单一主线与当前阶段

- 项目根为 `D:/AI语言训练/`。App、Server、Admin 是三个独立 Git 仓库，各自只保留 `main`，静态媒体库 `media/` 与三仓平级且不进 Git。项目资料使用同一根目录，SDK 由各工具链单独配置。
- 三份规范已按 **Step Engine V11 单一主线正式定版**。设计源为 `server/data/guided/design-source.json`，正式目录为 `server/data/guided/published-courses.json`，共 723 课、12 分类、78 单元。57 节已发布旧课全部重做，其余 666 节按同一 V11 规范制作。
- 下一步在规范审定并获得明确授权后，先打样重做 `U01-01 / U02-01 / U02-02`。前三课通过后重做其余 54 课。57 课与正式账号、回滚合同验收通过后，统一切换主站并按发布规范退役原引擎和临时试课。
- 唯一正式入口为 `https://www.pillrill.com/scene/`，正式 API 5296，管理端 5297。当前线上 57 课尚未切换。过渡入口 `https://www.pillrill.com/scene/step-trial/` 与独立 5298 承载已通过用户 iPhone 验收的 V11 样板，只读登录库。历史发布记录保留实测版本与证据。
- 统一课稿 `snow-speaks.lesson-script/1`，运行包 `snow-speaks.step-lesson/1`。重做课和新课入库到 `media/lessons/<courseId>/`。保全 `media/step-v11/` 的样板和源证明、`media/formal-57/` 的现行及回滚资产。合格素材按哈希冻结，不在原目录改写。
- V11 使用严格半双工、单播放 AudioContext、本课提前解码、Silero VAD 和 Protocol v2。固定跟读走 `16k_en_large` 与腾讯 SOE，开放题走 `hy4-flash`。按引擎规范保留精确词位纠错和四次有效失败后的待复习。正式入库合同须独立验收。
- 保持 `STOP`、`productionPaused` 和 `automationPaused`。付费 TTS、产课、自动化、部署和重启须按用户授权的具体范围执行。真实账号、学习记录、私有库和凭据受保护，测试用隔离库。
- Flutter Scene `SceneView` / WebGL2 保持现有网格、纹理、Morph Target、材质、口型、画质及帧率。背景通道用 `CustomRenderPass.enabled` 控制，`gpu_context.dart` 沿用 flutter_scene-0.24.3 基线。禁用 HtmlElementView 和 CPU 拷贝回退，也禁止按 iOS 名称分流或按固定超时、帧数猜测渲染失败。左人物右灰底板书，单行字幕不越界，右上只有课程与设置。保留箭头、波浪线、烟花及绿色范答，课堂不放教学图片。

## 代码仓与课程内容彻底解耦

- `D:/AI语言训练/scene-preview` 是前端引擎与工具代码仓，只存引擎源码、构建与校验工具及顶层规范。严禁放入正式 723 课的具体 JSON 课稿、审稿 Markdown、lint 报告、MP3、编译课包、对齐证明或批量产课产物。这条规则也适用于仓内忽略目录。
- 正式内容统一进独立资产库 `D:/AI语言训练/media/lessons/<courseId>/`。每课的 `source/` 管理源课稿、审稿稿和 lint 报告，编译课包、媒体、口型和验收证据归档在同一课号下。构建、预检和媒体校验默认按课号读取这个目录，装包后仍归档于该课号目录。
- 隔离试课、正式发布的装配产物和包含实际课包的中间文件放在独立资产库。Git 留存维护这些合同和项目全局规范所需的代码与说明。

## 工作入口与保护

从 `scene-preview/docs/current/PROJECT_STATE.md` 进入三份规范、白名单与验证说明。线上版本以对应发布记录为准，历史发布记录只作兼容和回滚证据。试课打包与现行主站装配仍对应过渡版本，V11 正式发布工具须按发布规范适配和演练。

App 和 Server 的 `archive/pre-20261202-main`，以及 App 的 `archive/pre-20261202-feat-flutter-scene` 是不可移动的归档。清理前核对当前代码、打包及发布引用、链接和资产哈希。远端删除须另行确认精确清单，递归操作不得跟随链接。
