# Snow Speaks App 开发入口

Flutter 工程在 scene-preview/。API ../server，管理端 ../admin；不导入其他仓库实现代码。

本地检查：tools/flutter-scene.ps1 pub get；tools/flutter-scene.ps1 test；node --test tools/*.test.mjs；npm test；node tools/verify-local-baselines.mjs。Playwright 为本仓固定版本开发依赖，浏览器缓存位于 work/playwright-browsers-v3。构建输出 work/build-output，通过 tools/build-web.ps1 自动装配独立媒体库；发布仍需独立授权。

## 项目唯一事实与边界（2026-12-02）

- 唯一项目根目录：D:/AI语言训练/。App、server、admin 是三个独立 Git 仓库，均仅保留 main；静态课程资产库 media/ 与三仓平级，不进 Git。课程、规范、测试数据和项目依赖包不得引用 C 盘历史工程或外部聊天工作目录。操作系统、Node/Flutter/FFmpeg 等工具链通过 PATH/环境变量或 D:/sdk/snow-speaks 提供，不属于课程源资产。
- 唯一课程体系：server/data/guided/published-courses.json，723 课、12 分类、78 单元，57 已发布、666 待制作；设计源在 server/data/guided/design-source.json。555、505/B101、96、48、旧水果体系及其生产工具、旧课堂表面和大音频夹具已退役，不再兜底。
- 正式入口 https://www.pillrill.com/scene/ ，发布记录 App records/development-live/formal-library-current.json；试课 https://www.pillrill.com/scene/step-trial/ ，记录 step-trial-current.json。仅用 WWW；本地整理不等于重新发布。
- Step Engine V11 已获用户 2026-12-02 iPhone 真机验收。main 包含正式目录和 V11 定型源码；源稿 snow-speaks.lesson-script/1，编译包 snow-speaks.step-lesson/1。ASR 16k_en_large + 腾讯 SOE + 混元语义；121 个发布 MP3、154 个对齐片段。
- 严格半双工：Leo 播音时不打开作答窗口、不起音、不上传 PCM、不保留播音期 pre-roll，播放结束按采样边界清历史并收音；硬件和 WS 预热保活，不恢复抢答，不靠 300–500ms 延迟赌回声。保留 V10 高分词弱辅音、supportedPartial 和精确红词规则。
- media/formal-57/content 与 overlays/wave-timing-v8 组成正式57课完整源包，覆盖层优先；media/step-v11 是样板课媒体与源 PCM/SOE/切片证明的唯一源；额外载体句原录音为必要证明。media/lessons 供未来666课使用，当前保持空目录。冻结源禁止就地改写，合格音频不全局加速、拉伸或换录。
- App work/ 只保留当前冻结网页壳、必要回归/工具缓存和临时构建。冻结网页壳已去掉课程媒体副本；浏览器夹具从 media/ 读取，正式构建由 tools/stage-formal-media.mjs 装配到新候选。不得再从历史 work 目录找素材。
- 正式5296、管理5297、试课5298隔离。真实库 var/、旧 work/*-private、凭据 .secrets 保留，不清理、不覆盖；测试使用独立临时库。已退役 isolated-* 仅清除了指定历史测试库，不代表获准清理真实数据。
- 保持 STOP、productionPaused、automationPaused；没有新授权不批量制作、不调用付费 TTS、不启动自动化。此次不部署、不重启、不覆盖线上；远端删除必须先提交精确清单并取得用户确认。
- 人物 Flutter Scene SceneView/WebGL2、网格、贴图、Morph Target、材质、口型、画质和帧率不降级；不增加 HtmlElementView/CPU 拷贝回退，不按 iOS 名称分流，不以超时/帧数猜测渲染失败。gpu_context.dart 以 flutter_scene-0.24.3 为准，背景通道通过 CustomRenderPass.enabled 禁用。
- 字幕单行不越界；左人物右极简灰板书、右上课程/设置，保留箭头/波浪线/烟花/绿色范答，不加教学图片。

## 归档与权威顺序

archive/pre-20261202-main 为 App/Server 原 main 的不可移动归档标签；App 另有 archive/pre-20261202-feat-flutter-scene。原历史已合入 main 的祖先，严禁移动或删除归档标签，不为旧代码恢复生产分支。

先读 App docs/current/PROJECT_STATE.md、ASSET_ALLOWLIST.json、课程包制作规范.md、发布流程规范.md 和 server/data/teaching-pilot/ENGINE.md。用户最新要求与当前发布/资产哈希优先；V11 引擎合同优先于规范中历史连续轨道条款。旧报告仅为追溯证据。

清理必须先核对 main 的代码、打包工具、当前状态和链接，再验证源资产哈希。不能递归跟随 Junction/符号链接，不因目录名为 work 就判为垃圾。
