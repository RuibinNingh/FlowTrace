# 2026-12-22 钱迹撤销后重导正式发布

> **任务**
> - 标识：qianji-reimport-production
> - 状态：已交付

## 背景

用户提供第 2 至 122 行均为 `previously_undone` 的钱迹导入诊断，要求「不要再因为这个拒绝」「改完走流程上线」。开工提交为 `05056fe`，工作区已有[本地重导修复](2026-12-20_qianji-reimport-after-undo.md)，已发布三端为 `0.1.4+5`，后端为 `20261220-admin-paper-07f3b1e`，数据库为 `0018_import_file_name`。正式暂存只读核对为版本 2、121 行、0 解析错误，原件可继续使用至 2026-12-28 21:42（北京时间）。

## 行为变化

整批撤销后，同一来源可在新批次入账，保留撤销历史及退款关联。仍在生效批次中的来源继续查重。升级前若预览唯一可见的问题为 `previously_undone`，客户端核对现有分类摘要，沿用分类发起新版本预览。入账和撤销完成时，即使任务结果先于暂存状态被客户端读到，也继续读取并同步。

## 影响文件

- `server/src/flowtrace_server/imports/`、迁移 `0019_import_source_history`、服务端数据工具和 Flutter 数据工具回归。服务端来源 `2119f40`，客户端冻结来源 `502a4e0`。
- 已核对[数据工具](../modules/data-tools.md)、[共享契约](../modules/contracts.md)、[服务端](../modules/server.md)、[暂存契约](../../contracts/import-stages-v1.md)、[钱迹契约](../../contracts/qianji-export-v1.md)与[界面规范](../plans/ux-overhaul/design-spec.md)。复用现有 UI 组件、路由、API 请求结构与原生安装机制。同步客户端、更新、Web、Windows、生产模块、发布手册和两个计划进度。

## 已执行验证

- 隔离 PostgreSQL 运行 `server/tests/data_tools`，345 项通过，4 项依赖独立备份源库和恢复库而跳过。导入事务、来源去重、冲突、退款关联及正式暂存发布回归通过。另运行涉及文件的 Ruff 检查、`tests/contracts`（21 项和 113 个子测试），服务端重新导出的 OpenAPI 与现有文件一致。
- `flutter test --no-pub test/data_tools test/ui` 151 项通过，`flutter analyze --no-pub` 无发现。针对客户端读到旧暂存状态而任务已经结束的回归追加到现有页面测试，该文件 16 项复测通过。发布与 Windows 回退测试 34 项通过。
- 后端新 wheel 与旧线上 wheel 对比，源码内容差异限四个导入文件与新迁移。生产机独立环境按现有锁安装 37 项依赖。首轮服务用户预检发现复制后的缓存依赖不可读，限定修正候选环境权限后导入成功。隔离迁移探针修正账本服务器状态表的单例键名后，验证 `0018` → `0019`、来源主键和实例身份，清理本轮测试库。
- 首轮浏览器运行隔离的 121 行合成账单，入账任务成功，确认页仍显示旧阶段。客户端补齐已完成任务的状态后续读取。旧预览合成夹具第一次使用 ORM 写入时未注册外键关联表，改为在隔离库用 Core 更新阶段状态。冻结 Web 的全部文件与浏览器候选逐字节相符。
- 真实 Chrome、API、worker 与隔离 PostgreSQL 验证 121 条入账并撤销，重开旧拒绝预览后沿用分类、生成下一版本并成功重导。更改第 122 行后仍显示内容冲突并停止轮询。暗色窄屏重开正常，无页面错误，共 4 次预览、2 次入账、1 次撤销。回执在 `outputs/validation/qianji-release-2119f40/verified/receipt.json`，隔离服务和数据库已停止。
- `release.py build --ref` 与 `check --folder` 冻结 `outputs/releases/FlowTrace-0.1.5+6/`。两个较早的候选分别保存为 RC1、RC2，未上线。最终包验签、Windows 文件清单和 Android 包名、构建号、证书及三个 ABI 均通过。Windows 首次启动探针未使用带等号的资料参数，触发已有应用的租约保护并返回 73。改用正确参数在新隔离目录启动成功，SQLite schema 5、`quick_check=ok`、待同步 0。
- 持发布锁完成后端备份 `a11fddf9-b6a1-47eb-b348-7f478f0e372d`、迁移与重启，2026-12-22 23:32:29（北京时间）验证 `0019`、HTTPS、API 与 worker、服务器身份及 121 条既有来源项。保留旧程序发行。
- `release.py publish --folder` 生成已验证备份 `2b48da72-e500-451f-977c-8a0304e788e7`，于 23:33:01 切换 `clients-0.1.5-6-502a4e07-927af94f`。`release.py verify --folder` 从正式 HTTPS 验签并验证 46 项 Web 资源和两个安装包摘要。签名清单摘要 `f45a8919d1b8298cf241fbe24de193f7515b113e7ef770354bac31cc4e4247de`。`node tests/e2e/web/check_published_update.cjs` 在正式站 1280 与 390 像素视口通过，回执在 `outputs/validation/P6/a2b7e867-c8bc-4993-b851-ed9c0ad93b40/`。生产回执在 `outputs/releases/production/20261222-qianji-reimport-2119f40/`，读取历史下载入口通过。

## 未执行验证

使用合成钱迹 Excel 完成账务验收。生产暂存保持在用户确认前的版本 2 和 `parsed`。未在实体 Android 设备或用户日常使用的 Windows 安装中覆盖升级。未推送或发布 GitHub Release。
