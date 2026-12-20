# 2026-12-20 流迹管理后台重构与生产替换

> **任务**
> - 标识：admin-ui-overhaul
> - 状态：已交付，正式后台上线，本地恢复提交，未推送 Git

## 背景

用户要求“后台的UI很糟糕,你计划重做”“风格和流迹前端一样”，看过示例后确认“确认了,这个就可以”“这一轮最终结果是替换生产的版本”。[计划](../plans/admin-ui-overhaul/plan.md)和[进度](../plans/admin-ui-overhaul/progress.md)记录本轮边界。

初始本地基线为 `ec02d67`。在 Windows 上制作离线原型、改 Jinja 页面，用隔离 PostgreSQL 和 Chrome 验证。等待[主版本](2026-12-20_production-release-sync.md)上线，确认生产后端为 `20261220-0.1.3-4-ec02d67`、数据库为 `0018_import_file_name` 后进行后台替换。并行客户端与钱迹开发留在各自工作包。

## 行为变化

- 桌面概况双栏，手机优先显示汇总和异常。服务管理者可以直接查找账号、打开设备与角色详情、生成邀请。仅有恢复角色时不显示账号和邀请明细。
- 邀请支持设置有效天数、复制、离开后清除明文、状态筛选与撤销。任务、备份、审计先展示摘要，展开后核对编号与可用操作。设置表单分组，保留版本预览和回滚。
- 浅深色、键盘焦点、减少动效、无脚本表单、固定目标和权限保护沿用同一套组件。高风险操作继续要求现有确认及重认证。未修改账务、同步模型、业务 API 或迁移。

## 影响文件

- 本地提交 `07f3b1e` 包含 `server/src/flowtrace_server/admin/` 下路由、查询、模板、静态资源和界面约定，`server/tests/admin/test_paper_admin.py`，`tests/e2e/admin/paper_*.cjs` 及[离线示例](../plans/admin-ui-overhaul/prototype/index.html)与[视觉说明](../plans/admin-ui-overhaul/brand-spec.md)。后续校正既有浏览器脚本和说明。
- 更新[后台模块](../modules/admin.md)、[生产模块](../modules/production-deployment.md)、[Linux 手册](../../deployment/linux/README.md#管理后台单独更新)、[文档索引](../README.md)、[计划索引](../plans/README.md)、[项目进度](../plans/flowtrace/progress.md)。复核服务端、配置、作业、共享契约模块，后台路由仍为 `include_in_schema=False`，未改变配置字段、权限契约或任务语义，无须为本包修改 OpenAPI 或这些模块。
- 生产项目目录 `/root/workspace/apps/flowtrace/` 下存放本轮独立发行文件、交付清单和运维入口。保留旧后端、Web、下载、系统配置及反向代理。

## 已执行验证

### 隔离验证

- 通过 `python -m pytest -q` 分组运行后台、身份和渲染 50 项，配置 122 项，备份管理与演练 HTTP 31 项，保留与隔离页面 57 项，任务 68 项。图片 worker 1 项首次因未配置专库跳过，另设独立库后单项通过。演练权限与边界 11 项通过，合计 340 个不同用例。FastAPI TestClient 的依赖弃用提示保留。最终冻结源再跑 `tests/admin tests/test_admin_rendering.py tests/test_identity.py tests/configuration/test_http.py`，56 项通过，不重复累加。运行 Ruff、JS 语法及差异检查。OFL 原文一处尾随空格已清理。
- `node tests/e2e/admin/paper_acceptance.cjs <fixture.json>` 在 320、390、880 和 1280 宽度检查 14 个页面，覆盖创建、复制或选中、撤销邀请，搜索、设备退出、主题持久化、任务、备份、设置预览、审计筛选、权限和无脚本流程。首轮 9 项通过，最终 8 项通过，已退出的合成设备未重复撤销。未出站，无脚本错误。回执位于 `outputs/validation/P5/admin/fb7cf461-b015-4d89-8cd2-63aa71d96198/` 的 `paper-87d6441b-4327-4b27-b08d-6fa50c6a98bb` 与 `paper-ad367b5f-2af3-466f-843e-f5fef6ba1123`。
- 单独在冻结版本创建合成账号与备份，运行 `management_acceptance.cjs --fixture`，6 项通过，含旧会话失效、角色保护与审计导出。运行 `operations_acceptance.cjs --fixture`，初次分页测试的正则读入了 job 前缀末尾字符，改为先核对格式、再剥离前缀，重跑 5 项通过，含真实 worker 校验、损坏重试、取消、分页和心跳。回执位于 `outputs/validation/P5/admin/a68b8455-8878-4b51-82ec-93f176de779b/` 下 `browser-a700c7b3-4afe-4192-a0e4-db030747b86d` 与 `operations-browser-18615d3d-c195-4df6-a562-c5142134347c`。已关闭本轮临时 HTTP 与 PostgreSQL，移除合成账号凭据文件。
- 离线原型使用虚构数据。单文件副本 `outputs/validation/admin-ui-overhaul/FlowTrace-Admin.html` 内联图标、Manrope、OFL、脚本与样式，Chrome 从本地文件打开后能模拟邀请和搜索，无网络请求。

### 生产替换

1. `git archive ec02d67 server` 导出隔离源，叠加 `07f3b1e` 的后台后运行 `python -m build --wheel --no-isolation`。对比实际在用 wheel，发现 10 份非后台文件只有行尾差异。合包脚本初次复用 ZipInfo 导致读取偏移错误，改为复制元数据并重新核验。最终 50 份后台文件来自本轮提交，185 个非后台文件逐字节保留线上原件，未包含 0019。正式 wheel SHA256 为 `2101b95d86517869aae7928e9b7d85112569b05f7b688c4c4212d2ec5ec35428`，本地副本在 `outputs/releases/production/20261220-admin-paper-07f3b1e/`。
2. 在独立发行目录通过 uv 离线安装原锁定依赖与新 wheel，`uv pip check` 核验 37 个包。使用 `/run/lock/flowtrace-release.lock` 串行发布，`flowtrace-backup.service` 生成已验证备份 `92907cdb-17cb-46d0-b755-a012874cff36`。回退快照在生产 `/root/workspace/backups/flowtrace-admin-paper-20261220T095911Z/`。原子切换 `/opt/flowtrace/current` 至 `/opt/flowtrace/releases/20261220-admin-paper-07f3b1e`，仅重启 API 与 worker。2026-12-20 17:59:38（北京时间）就绪与登录页均返回 200。
3. 首次 psql 检查未正确解析应用连接格式，返回默认角色不存在。通过应用的 SQLAlchemy 连接做只读查询，实测迁移为 `0018_import_file_name`。首次写全局清单的脚本有换行转义错误，服务已上线，重新持锁核实指针和回执后原子更新清单，恢复 root 持有的发行目录和 0600 依赖锁权限。检查旧配置字节、实例标识、同步世代、依赖和非后台业务文件均相同。6 份静态文件通过正式 HTTPS 实取哈希比对。通知客户端协作者保留后端字段并使用同一发布锁。
4. 生产 Chrome 只读检查 `/admin/login`，1280 浅色、390 和 320 深色，表单可见，主题重载保留，字体、图标、样式和脚本加载成功。回执见 `outputs/validation/admin-ui-overhaul/production/chrome-receipt.json` 和正式项目目录 `updates/20261220-admin-paper-07f3b1e/` 内的 `overlay.json`、`production-receipt.json`、`chrome-receipt.json`。

## 未执行验证

- 未以真实管理身份执行生产写操作，未读取用户账单，未更改实有账号、邀请码或服务设置。未演练生产恢复、回退或整机重启。
- 使用桌面 Chrome 调整视口，未做移动真机或跨浏览器实测。配置、保留、隔离、原始备份下载及恢复等旧脚本已按新入口适配并检查语法，未重跑它们的整套历史浏览器流程。未运行全仓回归或客户端构建，本包范围仅后台。
- 未推送或创建 GitHub Release。客户端更新和其他迁移另行交付。
