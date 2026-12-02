# 本地验证与隔离

App：tools/flutter-scene.ps1 pub get；tools/flutter-scene.ps1 test；node --test tools/*.test.mjs；npm test。Server：node --test --test-concurrency=1 test/*.test.mjs；npm run check。Admin：npm test；npm run check；npm run build。

node tools/verify-local-baselines.mjs 只读检查受保护媒体/人物、723目录、220正式引用和归档标签。node tools/verify-step-lesson-media.mjs ../media/step-v11 默认只读核查121音频/154片段及源证明；仅对可写候选用 --write-report。node tools/stage-formal-media.mjs --verify-only 校验当前线上 57 课使用的受保护媒体。现有正式构建仍装配这套素材。V11 正式装包接口和联合切换验收以[发布流程规范](发布流程规范.md)为准。

浏览器工具通过本仓 playwright 固定依赖、work/playwright-browsers-v3 和系统浏览器工具链运行；可用 SNOW_CHROME_EXECUTABLE 指定浏览器。模拟ASR/评分不等于真机验收。当前V11冻结壳不含课程媒体副本，夹具从 ../media/step-v11 提供媒体。

真实var、凭据及work/*-private不参与测试写入。批量产课暂停，本次不发布/重启。独立试课工具只用于现有过渡环境。正式 V11 的生产、装包、验收及切换均按三份定版规范执行。
