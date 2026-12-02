# Snow Speaks 当前事实源

更新：2026-12-02。唯一项目根 D:/AI语言训练/；scene-preview、server、admin 三仓仅保留 main。原 main 已留 archive/pre-20261202-main 归档，旧历史可追溯，旧分支已删除。当前 main 同时具备723课正式目录与 V11 定型源码。

| 范围 | 权威依据 | 状态 |
| --- | --- | --- |
| 正式目录 | server/data/guided/published-courses.json | 723课、12分类、78单元；57已发布、666待制作 |
| 设计源 | server/data/guided/design-source.json | 原723课语音修订源，复制后逐字节核验 |
| 正式入口 | App records/development-live/formal-library-current.json | /scene/，formal-library-20261125-v9 |
| 试课入口 | App records/development-live/step-trial-current.json | /scene/step-trial/，V11，用户确认 iPhone 真机验收 |
| 人物 | mobile-character-current.json | 沿用已验证 Flutter Scene/WebGL2 质量 |

## 唯一资产库

- media/formal-57/content：正式57课完整源包；overlays/wave-timing-v8：最终时序覆盖层，读取时优先。220个课件/点读/主音频引用均已核验。
- media/step-v11：三样板课121个发布MP3/154个片段，连同源PCM、载体句原录音、腾讯评测和切片证明。不得把证明源录音误当重复发布音频删除。
- media/lessons：未来666课，当前保持空目录；STOP和生产暂停不因本地收口解除。

三节源稿仍在 App docs/stage1-20261201/*.json，schema snow-speaks.lesson-script/1；已编译包 snow-speaks.step-lesson/1。规范和依赖均已归入项目根，不再依赖历史聊天目录。操作系统及SDK工具链单独配置。旧外部源文件没有被删除，核验与迁移记录由本轮审计保存。

## 当前引擎与界面

V11使用16k_en_large、腾讯SOE、混元语义；自然载体句与静音谷/过零点提取；严格半双工预热收放音互斥；单AudioContext、本课全量缓存解码。保留V10高分弱辅音判题、精确红词、supportedPartial，以及中英板书和紧凑总结滚动。详见 server/data/teaching-pilot/ENGINE.md。

正式与试课保持独立发布；本次无部署/重启。人物渲染、真实库安全、UI红线见三仓AGENTS。555、505/B101、96、48、旧水果体系、旧TeachingTrial入口与大音频夹具已退役，compatibilityExceptions已清空。当前用不到的旧来源只能从归档历史追溯，不可兜底。

## 检查与操作

[资产白名单](ASSET_ALLOWLIST.json)、[验证方法](VALIDATION.md)、[课程包制作规范](课程包制作规范.md)、[发布流程规范](发布流程规范.md)。V11合同优先于通用文档中的历史连续轨道例子。素材只在全新候选目录装配，不能原地打包冻结资产。远端清理只读审计后必须经用户确认清单。
