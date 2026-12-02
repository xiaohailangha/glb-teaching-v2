# 本地验证与发布隔离

本轮禁止部署、重启或改线上配置。只以匿名 GET 检查 WWW 正式和试课入口及 scene-release.json，不调用学习写入、ASR/SOE/TTS 生产接口。

## 本地

App 根目录：tools/flutter-scene.ps1 pub get；tools/flutter-scene.ps1 test；node --test tools/*.test.mjs；npm test。

API 根目录：npm test；npm run check。Admin 根目录：npm test；npm run check；npm run build。

媒体：node tools/verify-step-lesson-media.mjs work/v9-20261202/media。正式课媒体源须同时解析完整内容源和 wave-timing-ready-v8 覆盖层；不要只检查 App assets/guided/。

只读基线检查：node tools/verify-local-baselines.mjs，核对 6,535 个受保护文件、正式课 220 个引用文件、目录数量及 NTFS 链接。verify-step-lesson-media 会更新 verification-report.json；对冻结基线做验收时先复制到隔离临时目录，再校验副本，避免改写证据。临时副本不属于新素材。

浏览器回归工具默认使用 work/v11-20261202/web 和 work/v9-20261202/media；ASR/判题为显式夹具，不代表新的真机验收。package-step-trial.mjs 必须显式传 revision、全新可写 build、已验证 media，禁止在冻结发布目录内原地打包。

所有账号/学习测试使用临时隔离目录。var/、.secrets/、旧 work/auth-private、work/learning-private、work/admin-private 及其数据库/密钥不能参与清理或测试写入。

## 未来发布

必须以当前发布记录和 fresh 基线为起点，提供明确 build/backend/media/verification/baseline-dir。试课端口仅 5298；正式 5296、管理端 5297 不重启、不改文件。先做 dry-run 与哈希核验，再在另行明确授权下 apply。冻结的旧 work 发布脚本仅为证据，不是当前自动入口。
