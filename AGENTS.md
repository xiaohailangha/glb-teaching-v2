# Snow Speaks App 开发入口

当前唯一 App 仓库为 D:/AI语言训练/scene-preview，Flutter 工程在 scene-preview/。API 在 ../server，管理端在 ../admin，不导入其他仓库实现代码。

本地检查：tools/flutter-scene.ps1 pub get；tools/flutter-scene.ps1 test；node --test tools/*.test.mjs；npm test。Flutter SDK/缓存在 D:/sdk/snow-speaks。运行测试不代表 iPhone 真机验收；当前 V11 的真机验收来自用户报告。

已验收音频可能共享硬链接，不能就地改写；新录音写新文件。正式 57 课源资产和 wave-timing-ready-v8 覆盖层、V11 媒体证明必须保留。构建缓存可重建，源资产不属于缓存。

## 共同事实与边界（2026-12-02）

- 唯一现行课程体系：723 课正式目录，12 分类、78 单元；57 节已发布、666 节待制作。目录以 D:/AI语言训练/server/data/guided/published-courses.json 为准。555、505（B1.01）、96、48、旧水果课程均已退役，不得用于新开发、选课或生产。少量历史夹具和旧 main 兼容资产的保留理由见资产白名单，它们不构成另一套现行课程。
- 正式入口：https://www.pillrill.com/scene/ ，发布记录 D:/AI语言训练/scene-preview/records/development-live/formal-library-current.json。试课入口：https://www.pillrill.com/scene/step-trial/ ，记录 step-trial-current.json。只使用 WWW，不把旧 IP 当作入口。
- Step Engine V11 位于 stage2/step-classroom-20261201；用户于 2026-12-02 明确确认 iPhone 真机验收，作为后续并入正式版、制作剩余 666 课的定型基线。源稿 schema 为 snow-speaks.lesson-script/1，编译媒体包为 snow-speaks.step-lesson/1；不要混淆。
- V11 使用 16k_en_large 英文实时 ASR、腾讯 SOE 发音评测与混元开放语义判断。通过载体句自然合成、真实静音谷/过零点提取独立词，保留已验收声音字节、口型和对齐。当前三样板课为借笔、要水、请重说，121 个音频文件、154 个对齐片段。
- V11 严格半双工：Leo 播音期间不打开答题窗口、不起音、不上传 PCM、不保留播音期 pre-roll；结束时按采样边界清历史，排除迟到帧。麦克风硬件与 WebSocket 预热保活。不得重新引入抢答收音或用 300–500ms 延迟猜测回声结束。
- 正式服务 5296、管理端 5297、独立试课 5298。三仓独立；试课与正式路由、发布及数据写入隔离。真实账号、学习记录、.secrets 和密钥不清理、不覆盖。测试使用隔离临时库；不得伪造学习进度或验收结果。
- 保持 productionPaused、automationPaused 及 STOP。没有新的明确授权不启动批量产课、付费 TTS 或自动化。清理任务不部署、不重启任何线上服务。
- 人物使用 Flutter Scene SceneView/WebGL2。保持网格、贴图、Morph Target、材质、口型、画质和帧率；不增设 HtmlElementView/CPU 拷贝回退，不按 iOS 名称分流，不以超时或帧数猜测渲染失败。gpu_context.dart 以 flutter_scene-0.24.3 为基准；背景通道通过 CustomRenderPass.enabled 禁用，不以 execute 提前返回替代。
- 字幕单行且不越界；左人物、右极简灰底板书；右上仅课程/设置，保留箭头、波浪线、烟花和绿色参考表达，不加教学图片。

## 单一事实源与分支警示

先读 D:/AI语言训练/scene-preview/docs/current/PROJECT_STATE.md、ASSET_ALLOWLIST.json 和 D:/AI语言训练/server/data/teaching-pilot/ENGINE.md，再读当前发布记录。源代码/测试合同与用户最新明确要求优先于历史报告。

分支意图为 main 承载正式版、stage2 承载新引擎；但本地 main 的实际旧指针尚未完成正式基线归并。清理前 App main=7e37719、Server main=60b0337，仍含旧工程/555 路由，不能误写成当前已发布 57 课的源码基线，更不能拿旧 main 直接发布。有效正式目录和发布记录已在当前 stage2 源树，正式资产还包含白名单中的外部源目录。保留两个分支及原提交；将正式基线整理进 main 是后续单独的合并工作，本轮不重指、不覆盖运行源码。

任何清理前必须同时检查 main 和 stage2 的源码、打包工具、当前记录、NTFS 硬链接及 Junction。严禁 work/* 等盲删。按 ASSET_ALLOWLIST.json 保护仍需的输入；先验证 SHA-256，再删除明确无引用的生成垃圾。不得跟随链接递归删除。

外部通用参考已核实为 D:/CodexData/CodexActive/2026-11-12/snow-speaks-experience/outputs/均衡版排课/课程包制作规范.md 和同目录 发布流程规范.md；不再使用 C:/Users/dyw/Documents/... 的旧路径。与 V11 切片/半双工冲突的历史连续轨道条款不能覆盖当前引擎合同。
