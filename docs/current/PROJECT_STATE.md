# Snow Speaks 当前事实源

更新：2026-12-02。本轮仅本地规整，不部署、不重启。

## 当前发布与目录

| 范围 | 权威依据 | 状态 |
| --- | --- | --- |
| 正式目录 | server/data/guided/published-courses.json | 723 课、12 分类、78 单元；57 已发布、666 待制作 |
| 正式网页 | records/development-live/formal-library-current.json | formal-library-20261125-v9；https://www.pillrill.com/scene/ |
| 试课 | records/development-live/step-trial-current.json | Step Engine V11；https://www.pillrill.com/scene/step-trial/；用户已确认 iPhone 真机验收 |
| 人物渲染 | mobile-character-current.json | 沿用已验证 Flutter Scene/WebGL2 渲染及质量红线 |
| 正式前三课历史定版 | guided-classroom-current.json | 正式 57 课中的前三课，不是另一套目录 |

三节样板：sample-borrow-a-pen、sample-order-water、sample-ask-repeat。源稿在 docs/stage1-20261201/*.json（snow-speaks.lesson-script/1）；已发布编译包为 snow-speaks.step-lesson/1。121 个外置 MP3、154 个对齐片段；V9→V11 未换录音，V10 固定英文 ASR，V11 增加严格半双工。后续并入正式版和产课仍需另行授权，STOP 不因验收自动解除。

## 分支实际状态

正式分支的预期职责是 main，新引擎职责是 stage2/step-classroom-20261201。但清理前本地 App main=7e37719、Server main=60b0337，均是旧快照；App main 没有当前 scene-preview/ 子工程和 formal-library-current.json。当前 stage2 树包含正式目录接入和 V11。不能将分支名称当成已发布证明，也不能在清理时强行覆盖 main。原分支提交保留；后续专门做正式源码归并。本轮向两个分支同步当前说明，不改旧 main 运行实现。

## 权威顺序

1. 用户最新明确约定和已报告的真机结果。
2. 当前发布记录、723 课目录与冻结资产 SHA-256。
3. server/data/teaching-pilot/ENGINE.md、docs/current/ASSET_ALLOWLIST.json 及本地资产校验工具。
4. 外部通用课程制作/发布规范，仅在不与 V11 切片合同冲突时适用。

555、505/B1.01、96、48 和水果试教体系均已废止。保留的历史素材只因旧分支兼容或隔离回归需要，不得作为生产教材、功能方案或验收基线。旧过程文档由 Git 历史追溯。

## 现行资料与本地检查

- 三仓 AGENTS.md：各端职责、数据/发布/渲染红线。
- [资产白名单](ASSET_ALLOWLIST.json)：实际保留路径、用途、链接及例外。
- [验收与本地命令](VALIDATION.md)：可重复校验，不自动发布。
- 教学引擎：D:/AI语言训练/server/data/teaching-pilot/ENGINE.md。
- 外部通用规范：D:/CodexData/CodexActive/2026-11-12/snow-speaks-experience/outputs/均衡版排课/课程包制作规范.md；同目录 发布流程规范.md。路径已核实，旧 C:/Users/... 路径失效时不得凭空声称文件存在。

正式完整课件目前分布于仓库外 formal-library-20261125-v4-content 与本仓 wave-timing-ready-v8 覆盖层；后者不可当临时输出删除。V11 媒体沿用 work/v9-20261202/media（目录名表示来源代际，不代表运行引擎仍为 V9）。唯一引擎版本始终以 step-trial-current.json 为准。
