# AI 接入

> **速查**
> - 职责：让用户创建权限受限的 AI 密钥，供支持 MCP 的 AI 客户端使用。
> - 入口：`server/src/flowtrace_server/ai_access/`，迁移 `0020_ai_keys`。
> - 不变量：密钥只能做它被允许、且用户当前也能做的事；不能碰登录与设备、密钥本身和后台；明文只出现一次，不入库、不入日志。
> - 必跑测试：`tests/ai_access`、`tests/test_session_isolation.py`（需隔离 PostgreSQL，每个文件用新库）。
> - 相关：[AI 密钥契约](../../contracts/ai-keys-v1.md)、[设计与计划](../plans/feature-upgrade/mcp.md)、[服务端](server.md)、[权限契约](../../contracts/permissions.md)。

## 当前行为

已完成密钥的创建、列出和停用。`/mcp` 入口、工具、操作记录和客户端页面都还没有，因此密钥目前没有可用之处，服务能力列表也不含 `mcp-v1`。

- 每把密钥对应一条 `purpose` 为 `mcp` 的会话，外加 `ai_keys` 里的名称、权限和账本范围。会话的有效期与停用规则直接生效，所以停用用户、后台重置密码、恢复备份都会使密钥失效。
- `authenticate_key` 是密钥变成操作身份的唯一途径，结果带有权限和账本范围，不带后台角色。普通接口用的 `authenticate_access` 会拒绝它。
- 可授予的权限在 `permissions.py` 的 `AVAILABLE_PERMISSIONS`。对应工具和权限矩阵完成后才能加入新项。
- “登录设备”列表不含密钥。后台的用户会话页显示为“AI 连接”，可以停用，看不到权限和账本。

## 待接入时必须处理

`authorize_scope` 还不认识密钥的账本范围。接入 `/mcp` 前要先在这里和[设计](../plans/feature-upgrade/mcp.md#权限落点)列出的几处绕行位置落实限制，再开放任何工具。
