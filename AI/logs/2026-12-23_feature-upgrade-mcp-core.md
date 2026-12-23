# 2026-12-23 功能升级包 2：AI 接入（上）

> **任务**
> - 标识：feature-upgrade-mcp-core
> - 状态：进行中

## 背景

用户原话：“开始做吧，执行整个计划”。本任务是[功能升级计划](../plans/feature-upgrade/plan.md)的包 2，设计见 [AI 接入设计](../plans/feature-upgrade/mcp.md)。基线为 `feature-upgrade` 分支的 `da55e62`。执行环境为 Windows 本机、Python 3.12 和回环地址上的隔离 PostgreSQL，只用合成数据。

## 行为变化

- 普通接口只接受客户端会话。以前只排除后台会话，将来的 AI 密钥会被放行。现有客户端和后台登录不受影响。
- 新增 `/api/v1/ai-keys`：创建、列出、停用 AI 密钥。服务能力列表不变。
- 新增 `/mcp` 和 9 个查询工具：账本、分类标签、搜索、账单详情、统计、预算、账户、资产总览和资产变化。密钥只看得到选定的账本；没有“查看资产”时看不到也搜不到账户名。
- 新增 8 个工具：记账、修改账单、保存分类、标签和预算、删除、操作记录、撤销。用户可通过 `/api/v1/ai-changes` 查看并撤销 AI 的操作。服务能力列表加入 `mcp-v1`。
- 账单多时，新增和修改账单明显变快，应用同步也受益。
- 后台的用户会话页把密钥显示为“AI 连接”。

## 影响文件

- `server/src/flowtrace_server/auth/` 的 `dependencies.py`、`service.py`、`router.py`：限定普通接口可用的会话类型，“登录设备”只列客户端会话。
- 新增 `server/tests/test_session_isolation.py`：逐个接口检查 AI 会话被拒绝。
- `server/tests/configuration/test_runtime_policy.py`：测试数据的会话类型由不存在的 `native` 改为真实的 `api_native`。
- 新增 `server/src/flowtrace_server/ai_access/`、迁移 `0020_ai_keys.py`、`server/tests/ai_access/`；`main.py`、`persistence/registry.py` 和后台会话模板接入。
- 新增 `ai_access/` 的 `endpoint.py`、`tools.py`、`reading.py` 和 `tests/ai_access/test_mcp_read.py`；`books/permissions.py`、`sync/common.py` 按密钥范围过滤；报表和资产服务接受密钥；诊断增加 `mcp_tool` 事件。
- 新增 `ai_access/` 的 `drafting.py`、`writing.py`、`messages.py`，迁移 `0021_ai_changes.py`，测试 `test_mcp_write.py`；`sync/writer.py`、`sync/common.py`、`sync/projections.py`、`worker/runtime.py`、`domain/timezone_rules.py` 配合修改；Nginx 配置增加 `/mcp`。
- `pyproject.toml` 增加 `mcp`，两份依赖锁只新增条目，原有版本未变。
- 新增 `contracts/ai-keys-v1.md`、`AI/modules/mcp.md`，重新导出 `contracts/openapi.json`；`AGENTS.md` 映射表加一行。
- 同步 `AI/README.md`、`AI/modules/` 的 `server.md`、`contracts.md`、`admin.md` 和 `contracts/permissions.md`。

## 已执行验证

- 隔离测试 5 项通过。撤下改动后这些测试全部失败，确认测试有效。
- 服务端完整测试在同一个数据库里连续运行（931 秒）：1575 项通过、5 项跳过、43 项失败、5 项出错。把涉及的 10 个文件各放进一个新数据库重跑，只剩 `test_runtime_policy.py` 4 项失败，原因是上述测试数据使用了正式代码从不签发的会话类型；改正后 9 项通过。其余失败由多个测试文件共用数据库引起，换新库后全部通过。
- 密钥测试 22 项通过，覆盖权限组合、他人账本与密钥、停用、到期、停用用户、重置密码和数量上限。首跑有 2 项失败：测试写错了后台停用地址；创建与列出返回的时区写法不同，已统一为 UTC。
- 迁移：在新库里从 `0019`（已有用户和登录）升到 `0020`，用户、登录和服务身份保持，模型与数据库无差异；降级再升级通过。
- 相关文件各用新库重跑：基础、PostgreSQL、后台渲染、导入诊断、维护共 32 项通过，备份恢复测试按默认跳过。
- OpenAPI 只新增 2 个路径和 4 个模型。契约测试 21 项通过，ruff 检查与格式通过。
- `/mcp` 测试 24 项通过，其中 2 项用官方客户端连接真实端口。覆盖权限、账本范围、猜编号、退出账本、搜索共享样本、限速、失效密钥和日志泄露。首跑 1 项失败：请求日志把 `/mcp` 记成 `unmatched`，已修正。
- 范围限制改动后重跑：密钥 22、隔离 5、报表 15、资产 36、基础 17、导入诊断 4、诊断 7、身份 19、同步 183、后台 26、PostgreSQL 3 项通过，契约 21 项通过，OpenAPI 与导出结果一致。
- 写入测试 27 项通过。权限矩阵为 13 种权限组合 × 5 种身份 × 7 种操作，拒绝时账本内容不变。其余覆盖重发、冲突、撤销后余额一致、退款与转账、共享账户、过期清理和 90 天后写入。
- 写入测试查出并修正：同时删除原账单和它的退款时，原账单因修订变化而失败；撤销时先恢复了下级再恢复上级；空字符被报成服务失败，容易引起反复重试。
- 官方客户端经真实端口完成“查询 → 记一笔 → 修改 → 删除”，再由应用接口撤销，余额正确。
- 服务端 141 个测试文件各用一个新数据库全部运行，没有失败；4 个文件共 5 项按默认跳过。之后只改了 AI 工具的错误说明和空字符检查，重跑了 AI 相关测试。
- 迁移 `0019` → `0021` 保留用户、登录和服务身份，与模型无差异，降级再升级通过。OpenAPI 只新增 3 个路径和 7 个模型。
- 1 万笔合成账单：新增一笔 0.40 → 0.03 秒，新增 10 笔 3.66 → 0.19 秒，修改 10 笔 7.11 → 0.24 秒。

## 未执行验证

- 没有用 Claude Code 等成品 AI 客户端连接，只用了官方 SDK 的客户端。
- Nginx 配置没有在服务器上检查；Linux 与 Python 3.13 上还没有运行。
- 旧版客户端 `0.1.5+6` 连接新后端尚未实测。
- 恢复备份后密钥失效依据现有代码（恢复时停用全部会话），没有实际做一次恢复。
- 后台会话页只检查了返回内容，没有在浏览器里看。
- 没有推送或部署。
