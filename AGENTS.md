# 项目工作规则（仅保留当前约定）

## 当前人物渲染

- 用户授权清理被否决的方案与冗余代码，不再追溯30帧历史。无需因旧试验记录反复申请修改许可。
- 使用 Flutter Scene 的 SceneView 和其内置 WebGL2 网页后端；不得另建 HtmlElementView 人物显示层或 CPU 像素复制回退。
- gpu_context.dart 的绘制与呈现流程以 flutter_scene-0.24.3 正式源码为基准；只保留首帧通知、人物自身上下文丢失通知两个应用生命周期接点。不得按 iOS 名称分流，也不以帧数/超时猜测显示失败。背景通道必须用 CustomRenderPass.enabled 禁用，不得在 execute 中直接返回而占用最后输出。
- 官网资料与可复现结果优先。代码分析、浏览器模拟和真实手机验收分别报告；桌面正常不代表手机正常。
- 当前人物修复已在连接的 iPhone Safari 持续验证并发布；状态以 records/development-live/mobile-character-current.json 为准。
- 不保留 R1/R2/R3 等失败方案作为运行时选项；保留一份当前状态即可。

## 数据与操作边界

- 人物与板书使用统一边距，人物在区域内居中，头发不得贴边裁切。

- 唯一项目根目录为 D:/AI语言训练/scene-preview；当前应用源码为 scene-preview。源码、测试、构建和发布只使用本仓库，禁止另建 C 盘维护副本。
- 真实学习进度、线上已发布课程及合格声音/口型时序必须保留。测试使用隔离数据，不清库、不恢复旧数据、不伪造掌握或解锁。
- productionPaused、automationPaused 和两个 STOP 保持，不启动批量制作或自动化；本次渲染工作不调用付费语音服务。
- 人物模型在资源加载页完整加载，保留现有加载顺序和缓存。
- 已验收音频可能共享硬链接，不就地改写；必要的新音频写新文件再更换引用。
- 仅保留当前源码、当前有效资产和简明验证结果，不堆积旧试验分支、发布副本与冗长记录。
- 发布须核验实际构建资产；出现测试失败应明确说明，不能把编译成功当作实际显示成功。
- 三套独立仓库：App 为本目录，接口为 ../server，管理端为 ../admin。App 测试课程样例在 scene-preview/test/fixtures/content；不要导入接口源码。

## 全项目课程规范

以下三份是 Snow Speaks 唯一有效的课程规范。课程设计、制作、验收、课堂引擎和发布均以它们为准，以定版的新三课和新七课为规则基准。旧规范及其副本全部废止，旧试教、旧课表及历史验收记录仅供追溯。

- [课程包制作规范](<D:/CodexData/CodexActive/2026-11-12/snow-speaks-experience/outputs/均衡版排课/课程包制作规范.md>)统一规定设计、语音与对齐、装包、候选、逐课实测及验收。
- [教学引擎规范](<D:/AI语言训练/server/data/teaching-pilot/ENGINE.md>)规定运行、呈现、收音、判题、反馈及学习记录合同。
- [发布流程规范](<D:/CodexData/CodexActive/2026-11-12/snow-speaks-experience/outputs/均衡版排课/发布流程规范.md>)规定线上入口、部署、核对及回滚。

前三课的验收基线、合格资源和线上引擎版本见 records/development-live/guided-classroom-current.json。此记录的 design 字段保留 2026-11-21 当次验收的来源信息。发布前核对 activeEngineRelease 与实际入口。
