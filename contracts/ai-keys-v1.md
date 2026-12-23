# AI 密钥 v1

日期：2026-12-24，Asia/Shanghai。本文件规定 AI 密钥的权限、创建条件和失效方式。请求与响应的字段以 [openapi.json](openapi.json) 为准。产品设计见 [AI 接入设计](../AI/plans/feature-upgrade/mcp.md)。

密钥用于 `/mcp`，现在只有查询工具，写入权限可以授予但还没有对应工具。服务能力列表在写入工具完成后才加入 `mcp-v1`，此前客户端不显示入口。

## 接口

| 接口 | 作用 |
|---|---|
| `GET /api/v1/ai-keys` | 列出自己的密钥，包括已过期和已停用的；`available_permissions` 是当前可以授予的权限 |
| `POST /api/v1/ai-keys` | 创建。明文只在这次响应里出现 |
| `DELETE /api/v1/ai-keys/{key_id}` | 停用，可重复调用。不是自己的密钥返回 404 |

这些接口只接受客户端登录，密钥不能管理密钥。

## 权限

`bills.read`、`assets.read`、`bills.write`、`catalog.write`、`delete` 现在可以授予。`assets.write`、`books.manage`、`members.manage`、`data.transfer` 已定义，对应工具完成前返回 `ai_key_permission_unavailable`。

- 每把密钥都必须有 `bills.read`。
- `delete` 需要至少一项修改权限；`assets.write` 需要 `assets.read`。
- 密钥保存明确的权限清单，以后新增权限时不会自动获得。
- 要么选择全部账本（包括以后新建的），要么列出 1 到 100 个自己能看到的账本。账本不存在和无权访问返回相同的错误。
- 全部权限加全部账本是完全访问，创建时服务端校验登录密码。

## 有效期与失效

- 有效期为 30、90 或 365 天，默认 90 天，不能续期。每个用户最多 20 把有效密钥。
- 停用密钥、停用用户、后台重置密码、恢复备份或到期后，下一次使用即被拒绝。
- 密钥以 `ftk_` 开头，服务器只保存摘要和最后四位。上次使用时间最多每分钟记录一次。

## 错误码

| 错误码 | 状态 | 含义 |
|---|---|---|
| `ai_key_books_invalid` | 422 | 没有选账本，或同时选了全部账本和具体账本 |
| `ai_key_permissions_invalid` | 422 | 缺少必须搭配的权限 |
| `ai_key_permission_unavailable` | 422 | 这项权限还没有开放 |
| `scope_forbidden` | 403 | 所选账本不可访问 |
| `reauthentication_failed` | 403 | 完全访问的登录密码缺失或不正确 |
| `ai_key_limit` | 409 | 有效密钥已达上限 |
