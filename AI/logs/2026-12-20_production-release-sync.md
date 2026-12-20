# 2026-12-20 正式入口同步发布 0.1.3+4

> **任务**
> - 标识：production-release-sync
> - 状态：已交付（生产）

## 背景

用户发现 `https://home.ruibin-ningh.top:18473` 没有随版本更新，要求“你做好一下,以后这个都要更新”，并提醒其他 Agent 正在同仓库工作。正式 HTTPS 返回 Web 0.1.2+3，本机冻结产物为 [0.1.3+4](2026-12-20_ux-delivery.md)。以 `main` 的 `ec02d67` 和已验产物为发布基线。工作区同时有钱迹预览、后台 UI、客户端更新等在途改动，继续由对应 Agent 持有。

## 行为变化

- 2026-12-20 17:39:04（Asia/Shanghai），18473 切至 0.1.3+4 Web、同版 [Windows x64 ZIP](https://home.ruibin-ningh.top:18473/downloads/0.1.3-4/FlowTrace-0.1.3-4-windows-x64.zip) 和 [Android APK](https://home.ruibin-ningh.top:18473/downloads/0.1.3-4/FlowTrace-0.1.3-4-android-debug.apk)。完整清单在同版本的 `SHA256SUMS.txt`，历史版本仍保留。Windows 未签名，Android 沿用 Alpha `.dev` 包名和证书。新 Web 已封装的 release ID 为 `fdb565082b3f5f0d771ab9196d128f2f93a3ee2269ec4f5624f83fade15ecb06`。
- Linux 配套后端通过 `ec02d67` 冻结 wheel 上线，数据库升到 `0018_import_file_name`，原实例 ID、同步 epoch 和最低协议保持。Web 和后端各使用其发行根目录下的 `20261220-0.1.3-4-ec02d67`。API 和 worker 由原 systemd 单元启动。
- 正式客户端交付包含 18473 Web、同版两端下载和所需的兼容后端。发布者在生产机持同一个 `/run/lock/flowtrace-release.lock` 核对并切换实际版本。通过 Paseo 约定后台更新接续本包，0.1.4+5 客户端发布再接续后台，由各自 Agent 负责。

## 影响文件

- `AGENTS.md`、`AI/README.md`、FlowTrace 进度与 Linux 运行手册记录正式发布路径、串行切换规则及回退边界。更新生产、Web、客户端、Windows 及工作区模块的发布事实。UX 进度由续修工作维护，保留本次开工时已有编辑。
- `deployment/linux/verify_client_release.py` 从冻结包核对真实 HTTPS 的版本、Web 资源和原生下载，以及服务就绪与所需能力。生产项目 `/root/workspace/apps/flowtrace/` 的入口与交付清单已更新，原清单和入口已存入控制备份。各版本回执保存在 `updates/20261220-0.1.3-4-ec02d67/`。

## 已执行验证

1. 用 `git status --short --branch` 和 `git log` 确认基线及并行改动。用本机 `Get-FileHash` 和服务器 `sha256sum --strict -c` 核对冻结包、wheel、依赖锁和 OpenAPI。Web 解包逐项校验 45 个资源，且以 Nginx 用户 `www` 预读成功。
2. 新服务端目录以 `uv pip install --require-hashes` 安装 36 项依赖，再装配套 wheel，`uv pip check` 通过。首次以服务用户导入遇到缓存链接权限错误。使用独立副本重装后，第二次预检暴露当前目录为 root 私有路径。改在实际程序目录以 `flowtrace` 运行，可导入。独立 PostgreSQL 测试库使用旧 wheel 迁移到 0016，再用新 wheel 执行 `python -m flowtrace_server.tools.migrate upgrade` 与 `check`，结果为 0018，随后清理本轮测试库。
3. `systemctl start flowtrace-backup.service` 生成已校验一致备份 `5c41d6c8-b491-42fa-8f76-24f897bd8f0e`，共 5 个文件。切换前指针、环境、入口配置和旧交付清单保存在 `/root/workspace/backups/flowtrace-20261220-0.1.3-4-ec02d67/`。17:38:56 开始生产切换。API、worker 停止后以服务身份执行 `migrate upgrade` 和 `check`，两项均通过。就绪探针在服务启动时收到 3 次 502 后转 200；两项服务 active，实例、同步 epoch 与最低协议前后一致。
4. `verify_client_release.py` 对旧站实测拒绝候选不匹配。切换后从 Windows 对真实 HTTPS 重新运行，45 项资源、根页面、manifest、worker 及两个原生下载完整摘要一致，服务端声明 7 项所需能力。Chrome 独立配置实际打开新 Web 首页和后台登录页，无页面异常。首轮 Chrome 对 Flutter 无障碍入口的鼠标点击因元素脱离失败，按仓库现有 Playwright 旅程的方式启用语义，复测通过。回执和 Web 截图位于 `outputs/validation/production/20261220-0.1.3-4-ec02d67/`。

## 未执行验证

本轮验收覆盖正式入口与匿名浏览器路径。生产真实账本导入、真实账号登录、Windows 原地升级、Android 真机安装、独立外网访问及生产备份恢复均未执行。隔离迁移使用独立测试库。发布后按协作要求单独保存发布工具和文档的本地恢复提交。未推送、创建 GitHub Release 或更新 worker 轮询配置。
