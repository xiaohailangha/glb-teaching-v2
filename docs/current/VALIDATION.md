# 本地验证与发布隔离

本轮禁止部署、重启或改线上配置。只以匿名 GET 检查 WWW 正式和试课入口及 scene-release.json，不调用学习写入、ASR/SOE/TTS 生产接口。

## 本地

App 根目录：tools/flutter-scene.ps1 pub get；tools/flutter-scene.ps1 test；node --test tools/*.test.mjs；npm test。

API 根目录：npm test；npm run check。Admin 根目录：npm test；npm run check；npm run build。

媒体：node tools/verify-step-lesson-media.mjs work/v9-20261202/media。正式课媒体源须同时解析完整内容源和 wave-timing-ready-v8 覆盖层；不要只检查 App assets/guided/。

所有账号/学习测试使用临时隔离目录。var/、.secrets/、旧 work/auth-private、work/learning-private、work/admin-private 及其数据库/密钥不能参与清理或测试写入。

## 未来发布

必须以当前发布记录和 fresh 基线为起点，提供明确 build/backend/media/verification/baseline-dir。试课端口仅 5298；正式 5296、管理端 5297 不重启、不改文件。先做 dry-run 与哈希核验，再在另行明确授权下 apply。冻结的旧 work 发布脚本仅为证据，不是当前自动入口。
