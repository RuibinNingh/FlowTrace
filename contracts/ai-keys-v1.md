# AI 密钥 v1

日期：2026-12-24，Asia/Shanghai。本文件规定 AI 密钥的权限、创建条件和失效方式。请求与响应的字段以 [openapi.json](openapi.json) 为准。产品设计见 [AI 接入设计](../AI/plans/feature-upgrade/mcp.md)。

密钥用于 `/mcp`。服务能力列表含 `mcp-v1` 时，客户端才显示入口。

## 接口

| 接口 | 作用 |
|---|---|
| `GET /api/v1/ai-keys` | 列出自己的密钥，包括已过期和已停用的；`available_permissions` 是当前可以授予的权限 |
| `POST /api/v1/ai-keys` | 创建。明文只在这次响应里出现 |
| `DELETE /api/v1/ai-keys/{key_id}` | 停用，可重复调用。不是自己的密钥返回 404 |
| `GET /api/v1/ai-changes` | 列出全部密钥 90 天内的写入，每条最多带前 5 项 |
| `GET /api/v1/ai-changes/{change_id}` | 一次写入的全部内容 |
| `POST /api/v1/ai-changes/{change_id}/undo` | 撤销 7 天内的一次写入，可重复调用，逐项返回结果 |

这些接口只接受客户端登录，密钥不能管理密钥。

## 权限

`bills.read`、`assets.read`、`bills.write`、`catalog.write`、`delete`、`assets.write`、`books.manage`、`members.manage`、`data.transfer`、`favors.read` 都可以授予。客户端按响应中的 `available_permissions` 显示选项。

- 每把密钥都必须有 `bills.read`。
- `delete` 需要至少一项修改权限；`assets.write` 需要 `assets.read`。
- 密钥保存明确的权限清单，以后新增权限时不会自动获得。
- 要么选择全部账本（包括以后新建的），要么列出 1 到 100 个自己能看到的账本。账本不存在和无权访问返回相同的错误。
- 新建账本需要密钥覆盖全部账本。移动账单只需 `books.manage`，删除空账本不需要 `delete`。
- 全部账本加原九项权限即须验证登录密码，无论是否另加 `favors.read`。旧密钥不自动获得新权限。
- `list_favors` 仅向明确授予 `favors.read` 的密钥开放。人情独立于账本，按密钥所有人筛选，已删除的人情不返回。可传 `after`（上页 `next`）和 `limit`（1–100，默认 50）。返回 `items` 和 `next`，仅含称呼、日期、方向、事项与可选金额。没有合计、账单链接、关联账号、写入、删除和导出工具。

## 写入与撤销

- 写入工具都要 `request_id`。相同标识和参数重发，返回第一次的结果；参数不同返回 `request_id_reused`。
- 修改和删除要带读取时的 `revision`，不一致时返回 `revision_conflict`；提交前发现的冲突会附上当前内容。
- 请求中有一项不正确，全部不写入。通过检查后逐项保存，个别项仍可能因账务规则失败，结果逐项列出。
- 移动账单时，不给出分类和标签就按名称匹配；目标账本没有同名项目时整次拒绝。有图片、退款或报销的账单不能移动。
- 导入一次最多 50 笔，整批保存、整批撤销。`source` 加 `source_id` 相同的账单只导入一次；内容或账本不同返回 `import_source_conflict`。
- 成员变更、邀请和导出会留下记录，`can_undo` 为 false；尝试撤销返回 `undo_not_supported`。邀请码不进入记录，只在第一次响应里出现。
- 操作记录中，私人账户和汇率的 `book_id` 为空。
- 撤销时，之后又被改过的内容跳过并返回 `changed_since`。恢复已删除的内容会得到新编号。密钥停用后，用户仍可撤销。

## 有效期与失效

- 有效期为 30、90 或 365 天，默认 90 天，不能续期。每个用户最多 20 把有效密钥。
- 停用密钥、停用用户、后台重置密码、恢复备份或到期后，下一次使用即被拒绝。
- 密钥以 `ftk_` 开头，服务器只保存摘要和最后四位。上次使用时间最多每分钟记录一次。

## 错误码

| 错误码 | 状态 | 含义 |
|---|---|---|
| `ai_key_books_invalid` | 422 | 没有选账本，或同时选了全部账本和具体账本 |
| `ai_key_permissions_invalid` | 422 | 缺少必须搭配的权限 |
| `scope_forbidden` | 403 | 所选账本不可访问 |
| `reauthentication_failed` | 403 | 完全访问的登录密码缺失或不正确 |
| `ai_key_limit` | 409 | 有效密钥已达上限 |

## 共享账本一期的成员和归属

账本成员管理按当前共享账本写权限与密钥权限的交集执行。AI 可发起邀请或移出申请，申请确认、接手或拒绝代记、退出、账号资料和密码修改由普通应用会话执行。涉及账单金额、备注、删除、移动及撤销时，适用 [账单归属权限](permissions.md#一起记的人一期)。
