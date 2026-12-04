# Snow Speaks 当前事实源

更新日期为 2026-12-04。三仓均使用 `main`，项目根为 `D:/AI语言训练/`，静态媒体在独立的 `media/`。

三份核心规范已按 **Step Engine V11 单一主线正式定版**。全部 723 课统一采用 V11。已发布的 57 课全部重做，待制作的 666 课直接使用同一规范。正式接入、旧引擎退出和试课退役按 [发布流程规范](发布流程规范.md) 验收。

## 当前线上与目标

| 范围 | 事实依据 | 状态 |
| --- | --- | --- |
| 正式目录与设计源 | `server/data/guided/published-courses.json`、`server/data/guided/design-source.json` | 723 课、12 分类、78 单元，57 课当前已发布，666 课待制作。 |
| 正式入口 | [正式发布记录](../../records/development-live/formal-library-current.json) | `/scene/` 现运行 `formal-library-20261125-v9`，57 课尚未切换。正式 API 5296，管理端 5297。 |
| 过渡试课 | [试课发布记录](../../records/development-live/step-trial-current.json) | `/scene/step-trial/`、独立 5298。V25 开放轻快版 `U01-01 / U02-01 / U02-02`。结算首页由 `deepseek/deepseek-flash` 生成严格单段的 SSE 点评，逐项覆盖待练内容。422 条公共音频使用 App 级洗牌袋和有界解码缓存，私有昵称在开场、夸奖、下课时与公共录音按 80ms 气口合成单次 WebAudio 播放。结课先释放收音再切换媒体外放，词表点读沿用该模式。五种录音室 MP3 音效随公共清单后台预解码，收音提示和震动结束、输出缓冲排空后才开启回答窗口。反馈音效和震动开关分别持久化。词表每页最多 6 词，开放题四行等距并显示柔和呼吸答案。实时判题继续使用 `hy4-flash`。 |
| 人物 | [人物发布记录](../../records/development-live/mobile-character-current.json) | Flutter Scene / WebGL2，沿用已验证的渲染质量及 89 分片模型。 |

## 执行顺序

1. V16 三课均采用纯净人声，每课 29 步、四个核心新词和两轮直接开口对话。审稿材料在各课资产归档的 `source/`。继续保持 `STOP`、`productionPaused`（试课记录字段为 `bulkProductionPaused`）和 `automationPaused`。
2. 用户确认 V20 的手机体验流畅。V25 已在独立入口部署录音室音效，保留 V24 的结课外放切换、V23 的昵称片段拼接和 V22 的紧凑单段点评。待 iPhone Safari 真机复听课堂音效与结课、词表音量，正式综合接入及账号落库另行验收。其余课程重做保持暂停。
3. 前三课通过后，按同一规范重做其余 54 课。全部 57 课与正式运行合同验收通过后，按授权切换唯一正式入口 `https://www.pillrill.com/scene/`。切换探针、真机与回滚窗口均通过后退役原引擎与临时试课。后续 666 课沿相同主线生产。

## 资产与文档

- `media/lessons/<courseId>/` 是 57 节重做课与 666 节新课的统一正式资产目录。前三课完整归档在各自课号目录，其余课程保持生产暂停。正式课程内容与发布暂存产物均在独立资产库管理。
- `media/step-v11/` 冻结三节试课的 121 个发布 MP3、154 个对齐片段与源证据，供 V11 回归验收。源稿在 App `docs/stage1-20261201/`。
- `media/formal-57/` 保护当前线上所需的素材和切换回滚材料。保留到达成发布规范的退役条件并取得处置授权。
- 工作入口为 [课程包制作规范](课程包制作规范.md)、[教学引擎规范](../../../server/data/teaching-pilot/ENGINE.md)、[发布流程规范](发布流程规范.md)。资产保护详见 [白名单](ASSET_ALLOWLIST.json)，本地检查详见 [验证方法](VALIDATION.md)。历史证据由发布记录和 Git 归档提供。
