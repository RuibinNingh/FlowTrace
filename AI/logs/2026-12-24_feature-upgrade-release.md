# 2026-12-24 功能升级 0.2.0+7 正式发布

> **任务**
> - 标识：feature-upgrade-release
> - 状态：已交付

## 背景

用户要求“做好正式的页面 / 然后发布新版本”，随后要求“快没额度了 / 马上进行更新生产流程,bug可以以后找”。发布前正式版本为 `0.1.5+6`，后端 `20261222-qianji-reimport-2119f40`，数据库 `0019_import_source_history`。

## 行为变化

- 正式入口的 Web、Windows、Android 更新为 `0.2.0+7`：多行备注、`#` 标签、条件搜索、连接 AI、实验室里的液态玻璃（默认关闭）。
- 后端增加 AI 密钥、`/mcp` 与操作记录，数据库升到 `0021_ai_changes`，Nginx 增加 `location = /mcp`。

## 影响文件

- `apps/flowtrace/pubspec.yaml` 版本号；新增 `tests/e2e/feature-upgrade/live_service.py`、`live_check.cjs`。来源提交 `3addd04`。
- 同步生产、客户端更新、客户端、Web、Windows 模块，两份发布手册，`AI/README.md` 与两个计划进度。

## 已执行验证

- `live_service.py` 配合 `live_check.cjs`，在隔离数据库和真实 Chrome 走通：登录同步、两行备注、`#` 建标签、条件与标签搜索、两类风险提示、复制密钥、用密钥查账和记账、操作记录、撤销、停用后返回 401、液态玻璃开关重新载入后保留。无页面错误。
- 目标机 Linux / Python 3.13.5：新环境安装 50 个包且依赖检查通过；隔离库从 `0019` 升到 `0021` 再退回 `0019`；候选后端就绪，无效密钥访问 `/mcp` 返回 401。
- 后端 22:49:31（北京时间）切换为 `20261224-ai-access-3addd04-r2`，切换前备份 `70795c2f-6176-47ed-bac0-56486053a7d3`。同步实体 293 条、导入来源 242 条，迁移前后不变。
- 三端 22:53:21 发布为 `clients-0.2.0-7-3addd040-9fca456c`，切换前备份 `45f61282-7cef-49d4-8fa7-adb071775f28`。`release.py verify` 从正式 HTTPS 核对 47 项 Web 资源、两个安装包和签名清单（`a96e5f5c…`）；`check_published_update.cjs` 在 1280 与 390 像素通过。

## 发布中的两次自动退回

1. 后端第一次切换后，核对发现后台样式摘要不同，脚本退回旧后端和 `0019`。原因是在 Windows 上 `git archive` 把换行转成了 CRLF，代码内容一致。改用 `git -c core.autocrlf=false archive` 打包，发行名加 `-r2`。
2. 三端第一次发布时，服务器端下载复核遇到一次 `SSL: RECORD_LAYER_FAILURE`，脚本退回 `0.1.5+6`。随后同类下载 18 次都完整，重新发布同一份包后通过。传输错误的原因没有查明。

生产机保留了未使用的后端目录 `20261224-ai-access-3addd04`、Web 目录 `clients-0.2.0-7-3addd040-87b19979` 和下载目录 `.failed-clients-0.2.0-7-3addd040-87b19979`（0700）。

## 未执行验证

- 没有在正式环境创建真实密钥，也没有用 AI 客户端连接正式 `/mcp`；带有效密钥的调用只在 Windows 隔离服务上验证过。
- 没有在实体 Android 和日常使用的 Windows 安装上覆盖升级；冻结的 Windows 包没有单独启动。
- 真机和手机浏览器的玻璃帧率、Windows 10、关闭系统透明效果的 Windows、恢复备份后密钥是否失效。
- 没有推送 GitHub。
