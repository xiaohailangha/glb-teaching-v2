# Step Trial V7 本地与隔离验收

2026-12-01。依据同目录 `PLAN.md`，继续使用两个仓库的 `stage2/step-classroom-20261201` 分支。

当前状态：代码改造、自动回归和本地隔离验证通过，候选未发布。用户本轮无法提供 iPhone，已明确先完成本地与隔离验收。线上测试入口继续运行 V6。

## 改动与验证

| 批次 | 已完成 | 验证范围 |
| --- | --- | --- |
| A | 抢答按结算时状态处理失败，课程/步骤/attempt 去重，示范到待答同步提交；按真实片段及子阶段暂停恢复；播放启动/时钟/完成/中断有期限；采集初始化异常释放；VAD 清零、边界去重、短候选撤销 | 状态机回归；真实浏览器 AudioContext/AudioWorklet/Silero 故障注入 |
| B | 不可变收据；固定题只传一次 PCM；账号、会话、版本及轮次绑定；旧固定题哈希兼容；开放题仅判服务端最终 ASR；短词声学救回需可信配置与强证据；复盘使用服务端已确认事实 | 实际 Node 子进程、HTTP 与 WS；模型仅在供应商边界使用显式夹具 |
| C | 连接与活跃轮分开限流；租约替换、随机退避、过期回收；PCM/标准 WAV/发送拷贝预算；接纳前预留资源，不缓存或消耗容量不足的收据；各判题及复盘分槽；昵称异步文件访问、归属及磁盘配额；独立试课进程 | 300 条驻留 WS、32 个同时开启/推流轮次；24 个开放题 HTTP 任务；慢上传、取消、背压和资源回收 |
| D | 明确完整示范及课包版本校验；每帧时间轴游标；两路解码；切课释放专属缓存，固定反馈/IPA 使用 12 MiB 有界共享池；昵称、鼓励及角色反应在实际开播后提交 | 三份发布课包、154 个教学/回放片段及反馈校验；状态与缓存回归；离线增益对照 |

最终结果：Flutter **369 通过、1 项既有条件跳过、0 失败**；Node **150/150**；服务端 **95 个模块**语法检查；课稿/课包/VAD 工具 **22/22**；离线增益实验 **3/3**。

最终构建三组浏览器测试全部通过，主脚本均为 `ebeca2b0bc1be8f28fe3cc5a381744125baf86d81b3328b5f876773f3d93850b`：

- 单次 PCM、完整纠错、时间偏移 15 分钟、反馈期间断线、设置暂停：3 次收据判题，0 次二次音频上传，恢复期间保持同一麦克风。
- 真正取得 MediaStream 后注入 Worklet 初始化失败：轨道停止、采集 context 关闭，下一次采集恢复。
- TCP 打开但不给课堂应用握手：发送 PCM 为 0，三次有限尝试后 13.681 秒内显示原有可重试提示，原箭头能恢复。
- 真正暂停播放 context 并阻止其恢复：3.395 秒内进入原错误区，原箭头恢复成功。
- 三组均无课中音频请求、无课中新增解码、无页面/控制台/HTTP 错误。

这些浏览器结果来自 Chrome、模拟手机视口及合成麦克风。ASR/判题是显式夹具，未声称实际 Safari、真人准确率或云端课堂时延。

## 正式隔离

只读校验正式入口 **2057 个文件、1,510,941,250 字节**，整树摘要仍为 `2239c5fa9093431963621a260b7524daa3887992ed3168a93cde9998074e60b1`。已安装后端及 Nginx 的 **62 个文件**未变，3D 模型资源合同未变。模型、贴图、网格、材质、口型资产、当前渲染设置及极简 UI 均未进行质量降级。

实际原 `server.mjs` 子进程使用临时账号库、学习库和缓存，验证正式注册/登录/退出、723 课目录、正式学习写入去重/续学/待复习归属、原 SOE/HTTP ASR 调用链与静态 Range。云端传输为显式离线夹具。试课无法向正式学习记录写入伪造事件。

付费云调用、真实学习记录写入和本轮新语音制作均为 **0**。批量课程制作继续暂停。

## 参数与尚未满足的发布门槛

隔离压测目标通过；默认仍采用 50 个连接、8 个活跃收音轮、6 个 SOE、4 个跟读复核、6 个开放题和 2 个复盘槽。300/32 与开放题 24 的目标只在隔离压测中启用，未实装为生产容量。

离线增益对照包含 10 份已固定哈希的素材和 4 组合成情境。max4 候选降低了底噪放大，但同时压低轻声 pen/thank 约 9.5–9.8 dB、极轻素材约 18 dB，因此没有采用。保留现有 max8 增益与原采样率，未切换 24 kHz。

发布前仍需：

1. 最老支持档和主流 iPhone 的 Safari 真机验收，包含扬声器/耳机/蓝牙、系统音频中断、锁屏/前后台、弱网、多标签、连续切课及至少 30 分钟热态测试。
2. 同一批真人语音对照 V6 的短词、错词/漏词、混语、轻声/擦音、噪声/教师回声、自然停顿及开放题；记录话尾到反馈的真实 p95。
3. 小规模真实腾讯/TokenHub 供应商验证，再决定上线容量。
4. 隔离验证合并后的试课专属代理配置；实际发布时备份、`nginx -t`、核对路由与回滚。代理模板尚未应用到线上。

## 候选、回滚与复核入口

完整工件清单：`work/step-remediation-20261201/candidate-manifest.json`，包含前端、后端和 V6 回滚包的哈希，课包版本、VAD key、规则版本、源码提交及真实验证范围。

后端候选是独立的 `step-trial-server.mjs`，仅监听回环地址；不提供正式登录、正式学习写入或 `/scene/` 静态页面。打包后的 37 个文件已逐一校验并实际启动验证，未携带密钥或原始录音。

回滚工件包含原 V6 前端，以及 `server/ops/step-trial/rollback-closed.locations.conf`。旧后端若仍有证据缺口，回滚时暂停试课接口；不重新开放旧的文本直判。正式路由继续使用原后端。

源码提交：App A `37a1129`、B `571b1de`、D `db04bd7`；接口 B `7e5f75a`、C `4fa7184`。A 提交包含此前已发布 V6 的未提交试课基础代码，使检查点可构建。原有部署脚本的未提交改动保留，未重置或混入本轮发布。

主要证据：

- App `work/step-remediation-20261201/final-flutter-tests.log`
- App `work/step-remediation-20261201/browser-final-summary.json`
- App `work/step-remediation-20261201/formal-protection.json`
- App `work/step-remediation-20261201/gain-comparison.json`
- server `work/step-remediation-20261201/final-node-tests.log`
- server `work/step-remediation-20261201/capacity-300-32.json`
- server `work/step-open-capacity-http.json`
- server `work/formal-api-process-regression.json`
- server `work/step-remediation-20261201/packaged-backend-smoke.json`

复现：App 使用 `tools/flutter-scene.ps1 test --no-pub`；接口使用 `npm test` 和 `npm run check`。浏览器脚本为 `tools/test-step-trial-remediation.cjs`，使用本地候选 `--local --strict-tls --build work/step-remediation-20261201/candidate-web`；故障参数为 `--capture-init-fault --handshake-fault` 或 `--playback-stall`。
