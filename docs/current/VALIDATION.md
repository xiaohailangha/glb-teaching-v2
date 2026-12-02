# 本地验证与隔离

App：tools/flutter-scene.ps1 pub get；tools/flutter-scene.ps1 test；node --test tools/*.test.mjs；npm test。Server：node --test --test-concurrency=1 test/*.test.mjs；npm run check。Admin：npm test；npm run check；npm run build。

node tools/verify-local-baselines.mjs 只读检查受保护媒体/人物、723目录、220正式引用和归档标签。node tools/verify-step-lesson-media.mjs ../media/step-v11 默认只读核查121音频/154片段及源证明；仅对可写候选用 --write-report。node tools/stage-formal-media.mjs --verify-only 校验当前线上 57 课使用的受保护媒体。现有正式构建仍装配这套素材。正式发布与联合切换验收以[发布流程规范](发布流程规范.md)为准。

浏览器工具通过本仓 playwright 固定依赖、work/playwright-browsers-v3 和系统浏览器工具链运行；可用 SNOW_CHROME_EXECUTABLE 指定浏览器。模拟ASR/评分不等于真机验收。当前V11冻结壳不含课程媒体副本，夹具从 ../media/step-v11 提供媒体。

真实var、凭据及work/*-private不参与测试写入。批量产课暂停，本次不发布/重启。独立试课工具只用于现有过渡环境。正式 V11 的生产、装包、验收及切换均按三份定版规范执行。

## V11 正式课工具

- 在 App 仓库用 `node tools/build-step-lesson-media.mjs --course-id U01-01 --check` 做离线课稿预检。默认读取独立资产库的 `media/lessons/<courseId>/source/lesson-script.json`。也可明确列出多份资产库课稿作批量预检。工具核对课程 ID、标题、交际目标及播放与作答合同。该命令只读。
- 获得单课语音合成与装包授权后，生产使用匹配课稿的 `--course-id` 及显式 `--produce`。两者限制付费生产每次处理一课。候选完成校验后移入 `media/lessons/<courseId>/`，已封存目录拒绝覆盖。
- 用 `node tools/verify-step-lesson-media.mjs --course-id U01-01` 只读核验已归档课包。逐文件核对 `archive-manifest.json`；`asset-manifest.json` 仅登记运行索引、编译课包及被引用的发布媒体。原始课稿、PCM/SOE/切片证据和报告留在归档。
- 冻结 V11 样板继续通过路径 `../media/step-v11` 单独校验。前三课的课稿、审稿稿和 lint 位于各自独立归档的 `source/`。其余课程保持生产暂停。
