# FlowTrace 文档入口

先读根目录 [AGENTS.md](../AGENTS.md)，再按当前任务选择材料。

> **正式生产发布入口**：`https://home.ruibin-ningh.top:18473/` 随正式交付更新。三端、配套后端和发布验证见 [Linux 手册](../deployment/linux/README.md#正式版本发布)、[生产模块](modules/production-deployment.md)及[当前进度](plans/flowtrace/progress.md)。

> **GitHub 发布入口（2026-10-25）**：公开源码见[RuibinNingh/FlowTrace](https://github.com/RuibinNingh/FlowTrace)，已验构建见[首个 Alpha Release](https://github.com/RuibinNingh/FlowTrace/releases/tag/v0.1.1-alpha.2)。用户本次授权覆盖旧包“不推送”；来源、摘要、图标版本差异及远端回执见[发布记录](logs/2026-10-25_github-publication.md)。

> **当前恢复入口（2026-10-24）**：Web已部署为`0.1.1+2`，Windows/APK同版本已提供生产HTTPS下载，三端内置正式地址。先读[当前进度](plans/flowtrace/progress.md)、[本次部署记录](logs/2026-10-24_client-production-deployment.md)、[生产模块](modules/production-deployment.md)和[Linux手册](../deployment/linux/README.md)。后端1447709/数据库不改，安卓设备测试仍取消；旧“仅本地交付”是前包快照。

| 当前任务 | 阅读入口 |
|---|---|
| 一起记的人、人物和人情、昵称头像、注销与动态（2026-12-27 随 0.5.0+11 上线） | [进度](plans/people/progress.md)、[总计划](plans/people/plan.md)、[讨论记录](plans/people/decisions.md)、[后端计划](plans/people/backend-plan.md)、[前端计划](plans/people/frontend-plan.md)、[后端进度](plans/people/backend-progress.md)、[后端模块](modules/people.md)、[后端验收](logs/2026-12-27_people-backend-acceptance.md)、[可点击示例](plans/people/prototype/index.html) |
| 功能升级：备注标签搜索、AI 接入、液态玻璃（计划已写，实施中） | [进度](plans/feature-upgrade/progress.md)、[计划](plans/feature-upgrade/plan.md)、[AI 接入设计](plans/feature-upgrade/mcp.md) |
| 问题报告（原“运行日志与错误复盘”），2027-01-01 随 0.6.0+13 上线 | [计划](plans/runtime-logging-replay/plan.md)、[进度](plans/runtime-logging-replay/progress.md)、[实现与发布](logs/2027-01-01_problem-report-release.md)、[复核记录](logs/2027-01-01_problem-report-replan.md) |
| 统计换新画法、玻璃“按钮不变形”，2026-12-27 随 0.5.0+11 上线 | [落地记录](logs/2026-12-26_ui-v4-client.md)、[示例 v4](plans/ux-overhaul/prototype-v4/index.html)、[记录](logs/2026-12-26_ui-prototype-v4.md)、[进度](plans/ux-overhaul/progress.md) |
| 其余页面重新设计，已落到 Flutter | [落地记录](logs/2026-12-26_ui-v3-client.md)、[示例 v3](plans/ux-overhaul/prototype-v3/index.html)、[记录](logs/2026-12-26_ui-prototype-v3.md)、[进度](plans/ux-overhaul/progress.md) |
| 界面第二版，三端 0.3.0+9 已上线 | [落地与发布记录](logs/2026-12-26_ui-v2-client.md)、[设计规范](plans/ux-overhaul/design-spec.md)、[示例 v2](plans/ux-overhaul/prototype-v2/index.html)、[进度](plans/ux-overhaul/progress.md) |
| 三端 0.2.1+8 已上线，含 Windows 安装程序 | [本次上线记录](logs/2026-12-25_update-check-after-sync.md)、[安装和发布手册](../deployment/updates/README.md) |
| 功能升级，三端 0.2.0+7 已上线 | [本次上线记录](logs/2026-12-24_feature-upgrade-release.md)、[升级进度](plans/feature-upgrade/progress.md)、[安装和发布手册](../deployment/updates/README.md) |
| 钱迹撤销后重导（0.1.5+6） | [本次上线记录](logs/2026-12-22_qianji-reimport-production.md)、[数据工具](modules/data-tools.md)、[安装和发布手册](../deployment/updates/README.md) |
| 客户端签名更新首版 0.1.4+5 | [更新模块](modules/client-updates.md)、[首版生产回执](logs/2026-12-20_client-updates.md) |
| 流迹管理后台，纸面账页已上线 | [后台模块](modules/admin.md)、[界面示例](plans/admin-ui-overhaul/prototype/index.html)、[计划](plans/admin-ui-overhaul/plan.md)、[进度](plans/admin-ui-overhaul/progress.md)、[发布回执](logs/2026-12-20_admin-ui-overhaul.md) |
| UI 重构、自动同步与钱迹导入，0.1.3+4 | [生产记录](logs/2026-12-20_production-release-sync.md)、[本地交付记录](logs/2026-12-20_ux-delivery.md)、[进度](plans/ux-overhaul/progress.md)、[组件库](modules/ui-kit.md)、[组件使用手册](../apps/flowtrace/lib/ui/README.md)、[后端计划](plans/ux-overhaul/backend-plan.md)、[设计规范](plans/ux-overhaul/design-spec.md)、[需求记录](plans/ux-overhaul/requirements.md) |
| 钱迹单入口引导、分类错误原因与本地易用性修复 | [本包记录](logs/2026-11-15_qianji-guided-import.md)、[数据工具](modules/data-tools.md)；仅本地，生产未更新 |
| 0.1.2+3三端生产、钱迹自动完整导入及新版UI | [本包记录](logs/2026-10-27_qianji-auto-import-production.md)、[数据工具](modules/data-tools.md)、[生产模块](modules/production-deployment.md) |
| GitHub 公开源码、Alpha 构建与校验清单 | [发布记录](logs/2026-10-25_github-publication.md)、[工作区说明](modules/workspace.md) |
| 0.1.1+2生产Web、Windows/APK下载与回退 | [部署记录](logs/2026-10-24_client-production-deployment.md)、[生产模块](modules/production-deployment.md)、[Linux手册](../deployment/linux/README.md) |
| 内置生产地址、Windows/APK 0.1.1+2与升级边界 | [原生重建记录](logs/2026-10-24_native-client-rebuild.md)、[客户端](modules/client.md)、[Windows](modules/windows.md) |
| 钱迹原始导出、105条完整导入、退款与错误定位 | [导出兼容契约](../contracts/qianji-export-v1.md)、[数据工具](modules/data-tools.md)、[本包记录](logs/2026-10-24_qianji-export-import-fix.md) |
| 当前 Linux 生产部署、验证与 Alpha 收尾 | [当前进度](plans/flowtrace/progress.md)、[生产部署模块](modules/production-deployment.md)、[Linux 运行手册](../deployment/linux/README.md) |
| 了解流迹目标、后台面板与完整实施顺序 | [完整开发计划](plans/flowtrace/plan.md) |
| 接续流迹开发计划 | 先读 [当前进度](plans/flowtrace/progress.md)，再按任务进入计划分册 |
| 当前Alpha范围、额度控制与逐包交付 | [Alpha里程碑](plans/flowtrace/alpha-milestones.md)；生产Alpha已部署交付，未验项保留，下一包由用户决定 |
| 已冻结的Windows/Web/APK及配套后端 | [M1候选清单](plans/flowtrace/alpha-candidates.md)，包含实际产物、hash与验证边界 |
| 最终Windows/Web/APK交付与当前生产部署条件 | [最终交付分册](plans/flowtrace/delivery-local-test.md)，文件名保留原本机测试任务来源 |
| 旧 Windows 本机测试方案的准备、启停、私有配置与精确静态入口 | [本机部署模块](modules/local-test-deployment.md)、[部署工具](../deployment/local-test/windows/README.md)；不是当前生产恢复入口 |
| 了解工作区、现有材料与运行能力 | [工作区说明](modules/workspace.md) |
| 账务/权限/API 契约与固定样本 | [共享契约](modules/contracts.md)、[证据矩阵](plans/flowtrace/evidence-matrix.md) |
| 平台工具链与页面映射 | [平台验证](plans/flowtrace/platform-validation.md) |
| Python 服务端的安装、接口、迁移与验证 | [服务端模块](modules/server.md) |
| AI 密钥、权限与 MCP 接入 | [AI 接入模块](modules/mcp.md) |
| 管理员登录、邀请、用户与会话管理 | [后台模块](modules/admin.md)、[浏览器验收](../tests/e2e/admin/README.md) |
| Flutter 工程、本地库、草稿与平台适配 | [客户端模块](modules/client.md) |
| 流线 F 图标原图、平台资源与确定性导出 | [图标说明](../apps/flowtrace/assets/branding/README.md)、[本包记录](logs/2026-10-25_app-icon-integration.md) |
| 数据迁移、授权导出、备份与隔离恢复 | [数据工具](modules/data-tools.md) |
| 大文件迁移暂存、worker与跨页原子发布 | [大批迁移分册](plans/flowtrace/large-import-implementation.md) |
| 固定pull跨页组、客户端原子安装与旧协议兼容 | [跨页同步分册](plans/flowtrace/group-sync-implementation.md) |
| 备份保护、保留候选与受控隔离清理 | [保留清理分册](plans/flowtrace/backup-retention-controlled-cleanup.md) |
| 持久任务、租约与独立worker | [作业模块](modules/jobs.md) |
| 配置版本、运行策略、私有密钥与固定连接检查 | [配置模块](modules/configuration.md) |
| Web离线资源壳与多标签更新保护 | [Web模块](modules/web.md) |
| Windows原生目录、单实例、打包与升级 | [Windows模块](modules/windows.md) |
| 本机外观/功能偏好与Web、Windows应用保护 | [偏好与保护](modules/preferences.md) |
| 界面令牌、组件库、主题与样式守门 | [组件库模块](modules/ui-kit.md)、[使用手册](../apps/flowtrace/lib/ui/README.md) |
| 首页、基础账户、精确计算器与记账编辑器 | [记账界面](modules/entry.md) |
| 个人资产、净资产估值与账户扩展 | [资产模块](modules/assets.md) |
| 退款报销追踪、来源授权/因果读取、预览与单笔确认 | [退款报销模块](modules/reimbursements.md) |
| 币种目录、偏好与日期化手工估值 | [币种模块](modules/currencies.md) |
| 本地账本读写、余额投影与完整记账草稿 | [本地账务](modules/ledger-data.md) |
| 账本模板、分类层级、标签分组与排序 | [配置管理](modules/management.md) |
| 共享账本的成员、邀请和加入 | [一起记的人：客户端](modules/members.md)、[前端完成记录](logs/2026-12-27_people-client.md) |
| 账单搜索、实时详情与批量维护 | [流水维护](modules/transactions.md) |
| 客户端离线队列、冲突和快照恢复 | [客户端同步模块](modules/client-sync.md) |
| 服务端同步、权限投影、回执和分页 | [同步模块](modules/sync.md)、[真实HTTP联测](../tests/e2e/sync/README.md) |
| 附件上传、授权下载与回收 | [附件模块](modules/attachments.md) |
| 有界诊断记录与脱敏导出 | [诊断模块](modules/diagnostics.md) |
| 两端精确金额与账务参考计算 | [领域模块](modules/ledger.md) |
| 统计、日历、预算界面与精确投影及报表接口 | [报表模块](modules/reporting.md) |
| 新建、续写或核验维护任务记录 | [任务日志约定](logs/README.md) |
| 制定跨轮计划或中断后恢复 | [计划约定](plans/README.md)，然后读对应主题的进度文件 |
| 调整协作与日志方法、取用模板 | [repo-collaboration-logging skill](../.agents/skills/repo-collaboration-logging/SKILL.md) |

文档职责由根目录协作规则定义，改动到文档映射只在 `AGENTS.md` 维护。本目录不复制另一份映射或已知缺口清单。

目前任务记录较少，直接按日期和主题定位 `AI/logs/` 中的文件；尚未引入派生任务索引或索引生成器。
