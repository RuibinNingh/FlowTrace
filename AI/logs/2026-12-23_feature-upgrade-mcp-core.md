# 2026-12-23 功能升级包 2：AI 接入（上）

> **任务**
> - 标识：feature-upgrade-mcp-core
> - 状态：进行中

## 背景

用户原话：“开始做吧，执行整个计划”。本任务是[功能升级计划](../plans/feature-upgrade/plan.md)的包 2，设计见 [AI 接入设计](../plans/feature-upgrade/mcp.md)。基线为 `feature-upgrade` 分支的 `da55e62`。执行环境为 Windows 本机、Python 3.12 和回环地址上的隔离 PostgreSQL，只用合成数据。

## 行为变化

- 普通接口只接受客户端会话。以前只排除后台会话，将来的 AI 密钥会被放行。现有客户端和后台登录不受影响。

## 影响文件

- `server/src/flowtrace_server/auth/` 的 `dependencies.py`、`service.py`、`router.py`：限定普通接口可用的会话类型，“登录设备”只列客户端会话。
- 新增 `server/tests/test_session_isolation.py`：逐个接口检查 AI 会话被拒绝。
- `server/tests/configuration/test_runtime_policy.py`：测试数据的会话类型由不存在的 `native` 改为真实的 `api_native`。
- 同步 `AI/modules/server.md`。

## 已执行验证

- 隔离测试 5 项通过。撤下改动后这些测试全部失败，确认测试有效。
- 服务端完整测试在同一个数据库里连续运行（931 秒）：1575 项通过、5 项跳过、43 项失败、5 项出错。把涉及的 10 个文件各放进一个新数据库重跑，只剩 `test_runtime_policy.py` 4 项失败，原因是上述测试数据使用了正式代码从不签发的会话类型；改正后 9 项通过。其余失败由多个测试文件共用数据库引起，换新库后全部通过。
- 契约测试 21 项通过，ruff 检查与格式通过。

## 未执行验证

- 修正测试数据后没有再整套重跑，只重跑了受影响的文件。
- 没有推送或部署。
