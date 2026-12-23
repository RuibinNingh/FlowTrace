# 2026-12-24 功能升级包 3：AI 接入（下）

> **任务**
> - 标识：feature-upgrade-mcp-full
> - 状态：进行中

## 背景

用户原话：“开始做吧，执行整个计划”。本任务是[功能升级计划](../plans/feature-upgrade/plan.md)的包 3，设计见 [AI 接入设计](../plans/feature-upgrade/mcp.md)，接续[包 2 记录](2026-12-23_feature-upgrade-mcp-core.md)。基线为 `feature-upgrade` 分支的 `103bcee`。执行环境为 Windows 本机、Python 3.12 和回环地址上的隔离 PostgreSQL，只用合成数据。

## 行为变化

- 新增 8 个工具：汇率列表、保存账户、调整余额、保存汇率、新建账本、修改账本、删除空账本、移动账单。删除工具也能删除账户。
- “管理资产”和“管理账本”两项权限可以授予。
- 以上写入都进入操作记录，可以撤销。

## 影响文件

- `server/src/flowtrace_server/ai_access/` 的工具、写入、查询、权限、说明和模型。
- `auth/dependencies.py`、`sync/writer.py`：写入前按动作判断所需权限。
- `assets/configuration.py`、`assets/schemas.py`：替换和撤销某天的汇率。
- 新增测试 `tests/ai_access/test_mcp_assets_books.py`、`test_permission_matrix.py`，后者取代写入测试里的旧矩阵。
- 重新导出 `contracts/openapi.json`，同步相关契约、模块文档和计划。

## 已执行验证

- 资产与账本工具测试 7 项、权限矩阵 12 项通过。矩阵对每个工具用“刚好够”“全部”和“缺任一项”的权限，在所有者、编辑者、只读成员、已退出成员、范围外密钥五种身份下各试一次，拒绝时核对数据没有变化。
- 临时去掉检查确认矩阵有效：放宽权限组合判断后 5 项失败，去掉账本范围后 1 项失败。去掉写入层的“删除”检查时矩阵没有报错，因为工具入口先拒绝了；已为第二层单独补测试。三处改动都已还原。
- 受影响的已有测试：写入 22、查询 25、密钥 22、资产 36、同步 183、隔离 5 项通过；契约 21 项通过；ruff 检查与格式通过。
- OpenAPI 只有操作记录的类型和 `book_id` 两处变化。

## 未执行验证

- 包 2 记录中的未执行项仍然有效。
- 没有推送或部署。
