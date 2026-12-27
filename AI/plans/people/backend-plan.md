# 后端计划：平等账本、付款人、人物和账号资料

> 规则见[讨论记录](decisions.md)，目标和总体架构见[总计划](plan.md)。路径默认在 `server/src/flowtrace_server/` 下。
> 状态：B0–B11 已在 `people-upgrade` 实现。2026-12-27 从 `f0be066` 继续后端验收。当前实现、测试边界与发布前条件见[后端进度](backend-progress.md)。下文保留各切片设计和验收目标。

## 0. 每一项都要守的规则

1. **契约先行。** 先改 `contracts/*.md` 和共享样本，再改代码，最后导出 `contracts/openapi.json`。
2. **不改账单正文。** 付款人、记录人、改动人放在 `sync_entities` 的列里，不写进 `payload`。撤销导入会比对 `digest(entity.payload)` 和修订号，所以迁移也不得增加 `revision`。
3. **归属只随修订号变。** 迁移补完以后，这几列只在账单产生新修订时改变。客户端才能放心缓存旧账的归属。
4. **不改历史。** `sync_changes`、已生成的拉取页和快照页保持原字节。
5. **旧客户端照常用。** 不新增同步类型；新字段放账单投影外层，没有值就不输出；旧客户端没提交的新字段要保留。
6. **锁的顺序不变。** 先 user 和 session，再按编号顺序锁 scope。拿到 scope 锁之后不得再锁 user。
7. **两层判断都要过。** 能不能进账本只看 `book_memberships`；能不能改某一笔看第 6 节。人物不给任何权限。
8. **要本人点的事，AI 密钥做不了**：点头、同意代记、改资料和密码、退出、注销。
9. 写操作记正式审计。审计和诊断里不写昵称、人物名字、人情内容和邀请码。
10. 测试连隔离 PostgreSQL，每个测试文件用一个新库。

## 1. 切片总览

| 编号 | 能力声明 | 内容 | 依赖 |
|---|---|---|---|
| **一期** | | | |
| B0 | — | 契约、权限矩阵、共享样本 | — |
| B1 | — | 迁移 `0022_people`、模型、旧账补付款人和记录人 | B0 |
| B2 | `profiles-v1` | 昵称、头像、本人改密码 | B1 |
| B3 | `book-equal-v1` | 平等权限、点头、邀请、退出、移出 | B1 |
| B4 | `people-v1` | 人物；一次取回所有人员信息；通知 | B2、B3 |
| B5 | `bill-attribution-v1` | 付款人、记录人、谁能改、代记同意 | B4 |
| B6 | `book-leave-v1` | 退出：账回个人账本、账本留快照、一笔勾销 | B5 |
| B7 | — | AI 接入、跨账本移动、导入 | B5 |
| **二期** | | | |
| B8 | `favors-v1`、`favors.read` | 人情、用链接对上人物、授权 AI 只读 | B4 |
| B9 | `account-close-v1`、`account-close-grace-v1` | 30 天内可撤销的账号注销 | B6 |
| **三期** | | | |
| B10 | `book-activity-v1` | 最近变动 | B5 |
| B11 | 同上 | 恢复误删 | B10 |

能力在对应切片全部通过后才加进 `main.py` 的 `capabilities`。B2 和 B3 可以并行。选多个账本看不需要后端。

一期的 B1–B7 作为一个版本一起上线。只上一半会出现“人能退出、账却没人能改”这类中间状态。

## 2. 数据模型（B1）

### 2.1 迁移 `0022_people`

**`users` 加列**

| 列 | 类型 | 说明 |
|---|---|---|
| `display_name` | varchar(40) 可空 | 空时用登录名 |
| `avatar_version` | varchar(16) 可空 | 头像内容摘要的前 16 位；空表示没有头像 |
| `profile_version` | bigint 默认 1 | 昵称或头像每变一次加 1 |

**`user_avatars`**：`user_id` 主键、`content` bytea、`sha256`、`size_bytes`（检查 ≤ 65536）、`updated_at`。

头像放数据库，不放附件目录。附件按账本授权并绑定账单，头像两样都不是；处理后只有十几 KB，随数据库备份和恢复，不会有孤儿文件。

**`books` 加列**：`people_version` bigint 默认 1。成员、开关、同意、申请或用到的人物名字变化时加 1。

**`book_memberships` 加列**

| 列 | 说明 |
|---|---|
| `joined_at`、`left_at` | 加入和离开时间，旧行可空 |
| `left_name` | varchar(40)，离开时写入当时的昵称，之后不再变 |
| `open_edits` | bool 默认 false，“大家都能改归我管的账” |
| `proxy_consent` | `none`、`on`、`off`，默认 `none`，能不能记成我付的 |
| `proxy_until` | timestamptz 可空，收回同意的时间；只在 `off` 时有意义 |

**`book_invites` 加列**：`created_at`（旧行为空）、`approved_by`、`approved_at`。

**`book_requests`**：等人点头的事。

| 列 | 说明 |
|---|---|
| `id`、`book_id`、`kind` | `kind` 为 `invite` 或 `remove` |
| `invite_id`、`subject_user_id` | 对应哪张邀请，或要移出谁；二选一，检查约束保证 |
| `created_by`、`created_at`、`expires_at` | 7 天过期；邀请类不晚于邀请本身 |
| `state` | `open`、`approved`、`declined`、`cancelled` |
| `decided_by`、`decided_at` | |

部分唯一索引：同一本账里，同一个人最多一条 `open` 的移出申请；同一张邀请最多一条 `open`。

**`persons`**：每个用户自己的人物。

| 列 | 说明 |
|---|---|
| `id`、`user_id` | `user_id` 是建的人 |
| `name` | varchar(40) |
| `linked_user_id` | 可空，“这是阿宁”；只返回给建的人 |
| `archived_at`、`created_at`、`revision` | |

`person_state(user_id, revision)` 和 `person_receipts` 照 `assets/models.py` 的 `AssetConfigState`、`AssetConfigReceipt`。

**`sync_entities` 加列**，只有账单使用

| 列 | 说明 |
|---|---|
| `payer_kind` | `member`、`person`、`unknown`，空表示没写过 |
| `payer_user_id`、`payer_person_id` | 按 `payer_kind` 有且只有对应的一个，检查约束保证 |
| `payer_confirmed` | bool 默认 false，付款人是否已接手 |
| `payer_set_at` | 付款人最近一次被写入的时间 |
| `recorded_by_user_id` | 谁记的。时间用现有的 `created_at` |
| `edited_by_user_id`、`edited_at` | 最后是谁改的 |
| `money_edited_at` | 金额那一列最近一次被改的时间 |

`payer_person_id` 加部分索引 `(scope_id, payer_person_id) WHERE payer_person_id IS NOT NULL`，供取人物名字用。被退款等关联带动的 `_touch` 不算改动，不更新 `edited_*`。

**`book_departures`、`departed_bills`**：谁退出过，以及留下的快照，见 7.3。

### 2.2 迁移时补数据

顺序固定，每步只填还空着的行：

1. **记录人**：推送产生的账单，修订号为 1 的已成功回执就是创建者。
2. **记录人**：导入产生的账单，取 `import_items.user_id`。
3. **付款人**：支出、收入、退款、报销，用了私人账户的，写成账户主人，`payer_confirmed = true`。
4. **付款人**：上述类型里还空着的，如果账本从没有第二个人，或账单创建早于第一次有人加入，写成记录人；记录人也不知道时写成 `books.owner_user_id`。同样 `payer_confirmed = true`。
5. **改动人**：同一账单修订号最大且大于 1 的已成功回执。
6. `books.shared` 按在籍人数重算；`joined_at` 从审计补，补不出留空。

```sql
-- 1
UPDATE sync_entities e SET recorded_by_user_id = r.user_id
FROM (
  SELECT DISTINCT ON (entity_id) entity_id, user_id FROM (
    SELECT (result->>'entity_id')::uuid AS entity_id, user_id, created_at
    FROM sync_receipts
    WHERE status = 'applied' AND result->>'revision' = '1'
  ) c ORDER BY entity_id, created_at
) r
WHERE r.entity_id = e.id AND e.entity_type = 'bill';
-- 第 4 步用到的“第一次有人加入”
SELECT target_id AS book_id, min(created_at) FROM admin_audit
WHERE action = 'book.join' GROUP BY target_id;
```

- 有第二个人、却查不到加入审计的账本，第 4 步跳过，付款人留空，不猜。
- 多人账本里、加入之后、没用私人账户的旧账，付款人留空，显示“没写谁付的”。
- 迁移输出每一步补上和留空的笔数，只写数量。
- `downgrade` 删除新表和新列。账单正文没动过，降级只丢掉新功能写入的内容。

### 2.3 验收

- 样本库包含推送、导入、撤销后重导、跨账本移动、已移出成员、先独用后共享的账本，逐类核对付款人和记录人。
- 升级前后，每行 `payload`、`revision`、`balance_minor` 的摘要完全相同。
- 升级前的导入批次，升级后仍能预览撤销并撤销。
- 升级、降级、再升级通过；`/health/ready` 只认新版本号。
- 在生产备份的隔离副本上记下耗时、每步笔数、多人账本数量、已离开的成员数和账本共用账户数。

## 3. 昵称、头像、密码（B2）

新模块 `profiles/`（`router.py`、`service.py`、`schemas.py`、`avatar.py`、`naming.py`）。

| 接口 | 作用 |
|---|---|
| `GET /api/v1/users/me` | 增加 `display_name`、`avatar_version` |
| `PATCH /api/v1/users/me` | `{display_name}`，null 表示改回登录名 |
| `PUT /api/v1/users/me/avatar` | 请求体为图片原字节 |
| `DELETE /api/v1/users/me/avatar` | 去掉头像 |
| `GET /api/v1/users/{user_id}/avatar` | 返回 WebP；本人，或与对方现在同在一本未删除的账里 |
| `POST /api/v1/users/me/password` | `{current_password, new_password, stop_ai_keys}` |

**名字规则**（昵称和人物共用 `naming.py`）：NFC 规范化，去掉首尾空白，1–20 个可见字符且不超过 40 个 UTF-16 码元，拒绝控制字符、换行和双向文字控制符。昵称可以重名，界面用登录名区分。

**头像**

- 上传上限 1 MiB，沿用现有中间件的正文上限。客户端先裁剪缩小。
- 复用 `attachments/images.py` 的解码检查和两个解码名额：JPEG、PNG、WebP，不接受动图，最多 4000 万像素。把“清理后输出”抽成共用函数，输出 256×256 居中裁剪的 WebP；超过 64 KiB 就降低质量，仍超过则拒绝。
- 不保留原图、EXIF 和位置。
- 所有响应现在都带 `no-store`，不改；客户端按 `avatar_version` 自己缓存。
- 没有共同账本时返回 404，不区分“没有这个人”和“没有头像”。

**改密码**

- 校验旧密码；新密码 12–256 位，不能与旧的相同。
- 成功后撤销除当前会话外的全部会话，包括后台会话。
- AI 密钥也是会话，默认保留，响应里给出还有几把可用；`stop_ai_keys=true` 时一并撤销。
- 按用户限流：15 分钟内错 5 次就暂停，沿用 AI 入口的进程内写法。

**加锁**：只锁 user 和 session，不碰 scope，`profile_version` 加 1。改昵称不会和记账互相等待。

**验收**：伪造格式、超大、动图、带位置信息的照片；同账本、退出后、陌生人、只能看的成员、AI 密钥各读一次头像；改密码后旧会话失效、当前会话可用；并发改昵称不丢版本号；备份恢复后头像仍在。

## 4. 平等账本和进出（B3）

业务从 `books/router.py` 移到新的 `books/membership.py`，AI 接入继续调用同一组函数。

### 4.1 身份判断

加一个函数，替换所有只认 `owner` 的地方：

```python
def can_manage(grant: ScopeGrant) -> bool:
    """共用账本里能记账的人权限相同；owner 只是旧客户端认识的写法。"""
    return grant.role != "viewer"
```

| 位置 | 改成 |
|---|---|
| `books/router.py` 的 `create_invite`、`update_membership` | `can_manage`，再按 4.2 走点头 |
| `sync/commands.py` 改、删账本 | 改：`can_manage`；删：在籍只剩自己，再查 `book_not_empty` |
| `sync/reader.py` 的 `read_entity`、`ai_access/writing.py` 改账本 | `can_manage` |
| `sync/writer.py` 删账本时跳过其他成员的 scope | 删掉这个例外，因为删的时候已没有其他人 |
| `books/router.py` 的 `book_already_owned`、`book_owner_protected` | 不再使用 |

数据库里的 `owner`、`editor` 不动，`GET /sync/scopes` 照旧返回，旧客户端不受影响。`books.owner_user_id` 只表示谁创建的，不参与授权。

`settle_membership(session, book_id)` 在每次加入、离开后、账本锁内调用：

- `shared` 改为“在籍不少于 2 人”。生成邀请不再改它，顺带修掉现在“发了邀请码就显示和别人一起记”的问题。
- 在籍的人里没有 `owner` 时，把最早加入的人补成 `owner`；优先选 `editor`，只剩 `viewer` 时也补，否则账本没人能改。
- 只剩一个人时取消所有 `open` 的申请。离开的人提出的和针对其本人的申请一并取消。
- `people_version` 加 1。

### 4.2 要另一位点头

- **拉新人**：在籍不止一人时，生成邀请的同时建一条 `open` 的申请。邀请码照样立刻返回给提出的人，但没点头前不能用。
- **以加入那一刻为准**：加入时，如果在籍不少于 2 人而 `approved_by` 为空，返回 `book_invite_waiting`，并补建申请。一个人时发出的两张邀请，第一个人进来以后，第二张也要点头。
- **移出**：只能通过申请。点头后在同一事务里执行移出。
- **谁能点头**：在籍成员，不能是提出的人，也不能是被移的人；只能看的成员也可以。一位同意就生效，一位拒绝就结束，可以重新提。
- 两个人的账本里没有第三个人能点头，直接返回 `book_removal_impossible`，不建申请。

### 4.3 接口

| 接口 | 说明 |
|---|---|
| `POST /books/{id}/invites` | 响应增加 `waiting`。身份只接受 `editor`，`viewer` 返回 `role_not_offered` |
| `GET /books/{id}/invites` | 还能用的邀请：编号、谁发的、创建和到期时间、是否在等点头。**不返回邀请码** |
| `DELETE /books/{id}/invites/{iid}` | 能记账的成员都可以撤回；重复撤回也返回成功 |
| `POST /books/{id}/requests` | `{user_id}`，提出移出 |
| `POST /books/{id}/requests/{rid}/answer` | `{approve}` |
| `DELETE /books/{id}/requests/{rid}` | 提出的人收回 |
| `POST /books/invites/preview` | `{token}`，需登录。返回账本名、邀请人名字和头像（内嵌）、到期时间、是否在等点头、是否已在账本里；不写任何数据 |
| `POST /books/join` | 请求不变 |
| `POST /books/{id}/leave` | 任何成员，账怎么处理见第 7 节；只剩自己时返回 `book_last_member`，请改用删除 |
| `PATCH /books/{id}/members/{uid}` | 只允许把 `viewer` 改成 `editor`，不用点头 |
| `DELETE /books/{id}/members/{uid}` | 旧客户端用的直接移出，返回 `book_approval_required` |

- 预览对无效、过期、撤回和用过的邀请返回同一个 `book_invite_invalid`。
- 每本账最多 10 张没用的邀请。
- 邀请码放在链接的 `#` 后面：`/#/join/<邀请码>`。生产 Nginx 对未知路径返回 404，根路径可用；`#` 后的内容不进服务器日志。
- 归离开的人的账按第 7 节搬走，账本里留快照。`left_name`、`left_at` 和收回成员资格在同一事务里写。
- 再次加入用回原来的成员行；`open_edits`、`proxy_consent` 恢复默认。

### 4.4 验收

- 一人、两人、三人、三人含一位只能看的账本，逐个接口核对。
- 点头与撤回、点头与对方自己退出、两个人同时加入，都得到确定结果。
- 创建的人退出后，剩下的人能改设置、拉人；只剩一人、清空后能删账本。
- 离开后同步、附件、报表、头像和快照都读不到。
- 用 `0.4.0+10` 的真实请求：邀请、加入、移出、改身份，返回的错误旧客户端都能显示。

## 5. 人物和人员信息（B4）

新模块 `people/`（`models.py`、`router.py`、`service.py`、`schemas.py`）。

### 5.1 我的人物

| 接口 | 说明 |
|---|---|
| `GET /persons` | `{revision, persons}` |
| `POST /persons` | 编号由客户端给 |
| `PATCH /persons/{id}` | 改名、收起、恢复、标上或去掉“这是谁” |
| `DELETE /persons/{id}` | 没被账单引用才真删，否则 `person_in_use`，改用收起 |

- 写入照 `assets/configuration.py` 的 `mutate_configuration`：只锁自己的 user scope，按 `operation_id` 幂等。把其中的信封和回执处理抽成共用函数，不复制一份。
- 每人最多 500 个人物；没收起的不能重名（忽略大小写）。
- `linked_user_id` 只能是现在同在一本账里的人；这条关系不出现在任何别人能读到的响应里，也不通知对方。
- 改名时，用到这个人物的多人账本 `people_version` 加 1。锁的顺序是自己的 scope 和这些账本的 scope，按编号排。

### 5.2 一次取回所有人员信息

`GET /api/v1/people?after=<version>`，在一个一致快照里读完当前能看到的所有账本。

```json
{
  "version": "<64 位十六进制>",
  "changed": true,
  "persons_revision": "12",
  "books": [{
    "book_id": "…",
    "members": [{
      "user_id": "…", "name": "阿宁", "username": "aning", "avatar_version": "9f2c…",
      "state": "in", "can_edit": true, "open_edits": false,
      "proxy_consent": "on", "proxy_until": null
    }],
    "persons": [{"id": "…", "name": "妈妈", "of_user_id": "…"}],
    "requests": [{"id": "…", "kind": "remove", "subject_user_id": "…", "created_by": "…", "expires_at": "…"}],
    "departures": [{"id": "…", "user_id": "…", "state": "done", "bill_count": 23, "finished_at": "…"}]
  }]
}
```

- `state`：`in`、`left`、`closed`。`left` 的名字用 `left_name`，不带 `username` 和头像；`closed` 不带名字。
- `persons` 只列出这本账的账单真正用到的，别的人物不透露。
- `after` 与当前版本相同时只返回 `{"version", "changed": false}`。
- **版本**：对每本可见的账取 `(book_id, permission_version, people_version, 在籍成员 profile_version 之和)`，加上自己的 `person_state.revision`，排序后做 SHA-256。

**唤醒**：`sync/notify.py` 的 `_batch` 把同一组值算进令牌。`people_version` 随现有查询多取一列，`profile_version` 之和用一条按账本分组的查询取，不按用户逐个查。旧客户端只会多同步一次。`contracts/sync-v1.md` 里令牌包含什么的说明一起改。

**验收**：在籍、已离开、陌生人、只能看的成员逐个核对；没用到的人物和 `linked_user_id` 不出现在别人的响应里；200 个挂起的通知请求下，连接数和内存与改动前相当。

## 6. 付款人、记录人、谁能改（B5）

### 6.1 提交格式

`BillPayload` 增加可选字段：

```python
payer: PayerInput | None = Field(default=None, exclude_if=lambda v: v is None)
# {"kind": "member", "user_id": …} | {"kind": "person", "person_id": …} | {"kind": "unknown"}
```

- `exclude_if` 不能省。导入去重用 `command.payload.model_dump()` 算来源哈希（`imports/service.py` 的 `_source_hash`），多出一个 `null` 会让以前导入过的文件不再被认出是重复的。分类字标 `glyph` 已用过同样写法。
- `bill_storage_payload` 排除这个字段，由 `_bill_command` 写进列。
- “没写谁付的”必须明说 `unknown`；没提交就是没提交，不存在“提交 null”。
- `recorded_by` 等由服务器写的字段，提交里出现就按未知字段拒绝。

### 6.2 写入付款人

M 是提交的人，A 是提交后账单所用私人账户的主人，没有则为空。从上往下，第一条符合的生效。

| 情形 | 结果 |
|---|---|
| 类型不是支出、收入、退款、报销，却提交了付款人 | 拒绝 `payer.not_allowed` |
| 改成上述以外的类型 | 清空 |
| 提交了付款人，A 不为空，且付款人不是 A | 拒绝 `payer.account_mismatch` |
| A 不为空 | 付款人写成 A，已接手 |
| 提交了成员 X，X 从没在这本账里 | 拒绝 `payer.invalid` |
| 提交了成员 X | 写成 X；X 就是 M 时已接手，否则未接手 |
| 提交了人物，不是 M 自己的，也不是原来那个 | 拒绝 `payer.invalid` |
| 提交了人物，或 `unknown` | 照写 |
| 没提交，新建，账本只有 M 一个人 | 写成 M，已接手 |
| 没提交，新建，多人账本 | 留空 |
| 没提交，原来有私人账户、现在没有 | 付款人保留原账户主人 |
| 没提交，其他情形 | 不变 |

补充：

- 付款人真的变了才更新 `payer_set_at`，并重新判断是否已接手。
- 付款人 M 改了自己名下还没接手的账，就算已接手。内容一字不改地再提交一次，等于点“没错”；把付款人改成 `unknown`，等于点“不是我付的”。两个按钮因此不需要新接口，断网也能点。
- 已离开的成员、已收起的人物仍可以当付款人。这是对过去的记录，旧设备离线时选了也不该被拒绝；界面不列出来就行。
- 付款人不改变分录和余额。

### 6.3 谁能改

在 `_bill_command` 里、写入之前，按**改动前**的状态判断。新的纯函数放 `domain/attribution.py`：

```python
def allowed(bill, members) -> tuple[set[UUID] | Everyone, set[UUID] | Everyone]:
    """返回（能改金额那一列的人，能改备注那一列的人）。"""
    if bill.private_account_owner:                    # 用了私人账户
        money, notes = {owner}, {owner, bill.recorded_by}
    elif bill.payer is member and bill.payer_confirmed:
        money, notes = {payer}, {payer, bill.recorded_by}
    elif bill.payer is member:                        # 还没接手
        money = notes = {payer, bill.recorded_by}
    else:                                             # 人物、没写
        money = notes = {bill.recorded_by}
    # 去掉不在账本里的人；去完是空的，大家都能改
    # money 里任何一位在籍的人开了 open_edits，大家都能改
```

- 只有一个人的账本不用算，都能改。
- **备注那一列**：`note`、`category_id`、`tag_ids`、`attachment_ids`。其余字段一律算金额那一列，以后新加的字段也默认归这边。
- 比较新旧正文，动了哪一列就查哪一列；不允许时返回 `bill_not_yours`，整笔不改。
- 私人账户那条现有限制排在最前面，`open_edits` 和“大家都能改”都不能绕过它。主人退出时这些账会搬走，不会留在账本里没人能改。
- 把退款或报销挂到一笔支出上，会改变那笔的实际花费，所以要有**那笔支出**的金额权限。
- `_preserve_hidden` 的路径照旧，之后再过这一关。
- `read_entity` 的 `editable_payload` 按同一函数给，旧客户端处理冲突时会显示为只读。
- 新建不受限制，能记账的人都可以。

### 6.4 代记同意

- `PATCH /books/{id}/me`：`{open_edits?, proxy?}`，只改自己在这本账里的两个设置。
- `proxy: true` 写成 `on`；`false` 写成 `off`，原来是 `on` 时同时写 `proxy_until = now()`，从没同意过时 `proxy_until` 为空。
- 一笔记成 P 付的账，算不算到 P 名下：

```
已接手
或 P 的 proxy_consent 为 on
或 为 off 且 payer_set_at 不晚于 proxy_until
```

同意和收回都只改一行，不改账单，所以几千笔也立刻生效，修订号不动。服务端不存“算不算”的结果，客户端和 AI 接入按共享样本各自判断。

### 6.5 同步投影

`BillPublic` 外层增加一个可选对象，写法照 `source_summary`：没有值就不输出，旧页面缺失也合法，明确的 null 不合法。

```json
"attribution": {
  "payer": {"kind": "member", "user_id": "…"},
  "payer_confirmed": false, "payer_set_at": "…",
  "recorded_by": "…", "recorded_at": "…",
  "edited_by": "…", "edited_at": "…", "money_edited_at": "…"
}
```

- 不放进 `payload` 和 `editable_payload`：旧客户端批量修改会照抄整个 `payload`，遇到不认识的字段会报错。
- 投影不查人名，也不写“谁能改”。这两样会随人员变化，而投影只随修订号变。

### 6.6 旧账的归属

`GET /books/{id}/attributions?after=<bill_id>&limit=1000`，在籍成员可读，返回 `{items: [{bill_id, revision, attribution}], next}`。

迁移补的列没有增加修订号，已同步的客户端收不到，所以多人账本要按页取一次。第 0 节第 3 条保证取到的不会过期；客户端见到投影里带 `attribution` 就以投影为准。

### 6.7 验收

- 6.2 的表逐行有测试，6.3 覆盖四行权限 × 两列 × 开关 × 离开，都跑共享样本。
- **旧客户端**：用 `0.4.0+10` 真实请求正文作样本，改备注、改金额、换账户、批量修改后，付款人符合 6.2；改别人的账返回 `bill_not_yours`，放弃后同步继续。
- 同意、收回、再同意前后，按 6.4 核对每一笔；账单修订号不变。
- 两个人同时改同一笔、一人改金额同时付款人点“没错”，都得到确定结果。
- 旧的拉取页、快照页、分组页哈希不变；同一请求重放返回同一回执。
- 以前导入过的文件再次预览仍判为重复；升级前的批次仍能撤销；付款人接手过的批次，按“被改过”提示。
- 私人账户的编号、名称和余额不出现在新字段里。
- 1 万笔账单的快照耗时，比改动前增加不超过 10%。

## 7. 退出：账回个人账本，账本留快照（B6）

用户原话：“有人退出后账本只留一个快照吧，不具有实际意义，然后区别正常的账单。退出后这个账回归个人账本，也可以选择一笔勾销，但是需要验证密码，共享只有最后快照。”

`POST /books/{id}/leave`，二选一：

```json
{"then": "return", "target": {"book_id": "…"}}
{"then": "return", "target": {"new_book_id": "…", "name": "装修"}}
{"then": "wipe", "password": "…"}
```

`target` 必须是只有自己一个人、币种相同的账本，否则返回 `leave_target_invalid`。

### 7.1 哪些账跟着走

| 账 | 去向 |
|---|---|
| 用了其私人账户的，含转账、还款、借贷、调整余额 | 跟着走 |
| 算到其名下的（6.4 的判断） | 跟着走 |
| 其记的，付款人是人物、没写，或这类账没有付款人 | 跟着走 |
| 其记的，付款人是别的成员 | 留下，照常算，归付款人 |
| 别人记成其付的，还没同意 | 留下，照常算进总数，付款人显示“阿宁（已退出）” |
| 用了账本共用账户的 | 留下。现在的客户端建不出这种账户，迁移前数一遍，有的话先问用户 |

跟着走的，在账本里都换成快照。

### 7.2 回到个人账本

沿用 `sync/book_move.py` 的做法：还是同一笔账，编号不变，只换账本。账户、分录、余额、日期、备注、付款人和记录人都不动，来源账本发删除标记。不是复制，所以不会重复入账。

把现有函数里“换账本”的部分抽出来，补上三样它现在不支持的：

1. **退款和报销**。支出和冲减它的退款、报销一起走。两边不是同一个人的，断开关联：那笔退款或报销变成收款人的一笔收入，支出恢复原价。钱确实是对方收到的，两边的数都符合事实。
2. **分类和标签**。按类型、名字和上级名字在目标账本里找，没有就建。
3. **图片**。由服务端复制成目标账本的新附件，校验哈希后再绑定；原来的由现有清理任务回收。

普通的“移到别的账本”行为和契约不变。

**花销也要不变**。目标账本只有本人一个人，那里的算法和多人账本不一样，照搬会让“我花了”变多或变少（做示例时算出来的），所以搬的同一事务里：

- 原来算到本人名下的，写成 `payer_confirmed = true`。别人替本人记的账靠的是代记同意，第 7.5 节一开始就把同意收回了，不写就会漏掉。
- 原来不算到本人名下的（人物付的、没写谁付的），打开“不计入收支”和“不计入预算”。一个人的账本会把这两类算成本人花的。本人以后可以自己关掉。

### 7.3 快照

迁移 `0022_people` 里的两张表：

| 表 | 列 |
|---|---|
| `book_departures` | `id`、`book_id`、`user_id`、`reason`（`left`、`removed`、`closed`）、`then`（`return`、`wipe`）、`target_book_id`、`state`（`running`、`done`）、`bill_count`、`started_at`、`finished_at` |
| `departed_bills` | `id`、`departure_id`、`book_id`、`bill_id`、`business_date`、`data` JSONB（不超过 8 KB）、`person_name`；`(book_id, bill_id)` 唯一 |

- `data` 取自搬走那一刻的公开投影：类型、金额、日期、备注、分类和标签的名字、付款人和记录人的编号、已退款多少、有几张图片。没有账户，也不带图片本身。
- **没有实际意义**：它不是账单，不在 `sync_entities` 里，所以报表、预算、合计、搜索合计、导出和 `book_not_empty` 都自然不算它，不用逐处排除。
- 没有修改接口，也不能单独删；删账本时一起删。之后对方在个人账本里怎么改，这里都不变。
- 同一笔账以后被移回这本账时，删掉它的快照，免得同时出现两笔。
- `GET /books/{id}/departures/{did}/bills?after=<id>&limit=1000`，在籍成员可读。内容不会变，客户端取一次就能一直留着。退出的人读不到。
- 旧客户端只看到这些账消失，合计与新客户端一致。

### 7.4 一笔勾销

- 先验证密码，与改密码共用限流。AI 密钥不能做。
- 账不回个人账本，直接删除；账本里照样留快照。
- **账户余额不变**。钱已经花出去了，删账不该让余额变多。每个用到的私人账户，在自己上次记账的个人账本里补一笔“调整余额”，备注写“退出「装修」时勾销”，默认不计入收支。
- 补的这笔和删除在同一事务里，每一步余额都对得上；净额为零就不补。资产走势里过去的日子会跟着变，今天的余额不变。
- 不能撤销，执行前把笔数和金额写清楚。

### 7.5 执行

由后台作业 `book_leave` 分批做，`ck_job_kind` 加一种，沿用 `jobs/` 的租约和重试。

1. 开始时写 `running`，把代记同意收回。此后退出的人不能再往这本账写，返回 `book_leaving`。
2. 每批最多 40 组，且事件不超过 180 个（一次提交上限 200）。每批在同一事务里锁来源账本、目标账本和涉及的个人域，搬走或删除，同时写快照。断了接着做，做过的已不在来源账本里，不会重复。
3. 直到再也找不到该跟着走的账，在同一事务里收回成员资格、写 `done`，走 4.1 的收尾。

- 任何时刻，一笔账在共用账本里要么是正常的账，要么是快照。选回到个人账本的，搬的过程中总花销始终不变。
- 没有账要搬时当场完成。
- 开始以后不能反悔；失败自动重试，持续失败在后台作业页能看到。

**被移出的人**：点头后立刻收回成员资格，账回到自动新建的同名个人账本，本人以后想删自己删。

**升级前就已离开的人**：迁移不自动处理。上线前数一遍，有的话问过用户，再用同一个作业补做。

### 7.6 验收

- 退出前后，本人的“我花了”和每个账户余额一分不差；有退款断开的几笔除外，差额等于对方收到的数。样本要有：别人替本人记且同意过的、人物付的、没写谁付的，各自搬进新建的和已有的个人账本。
- 留下的人：合计减少的数等于快照的总额；快照改不了、不进预算和统计；本人在个人账本里改了、删了，快照不变。
- 留下的人能改剩下的每一笔；只剩一人时能清空并删掉账本。
- 勾销：密码错、连续错、AI 密钥都不执行；执行后余额不变，快照还在。
- 中途杀掉作业再续、同时有人改账和删账、超过 1000 笔、含 200 张图片、两个人同时退出。
- 移回一笔后快照消失；再次加入时旧快照仍在，权限按新成员算。

## 8. 周边（B7）、测试、上线

### 8.1 AI 接入（先更新 `ai-keys-v1.md` 的权限矩阵）

- 读账单带 `paid_by`、`recorded_by` 的名字和 `can_change`；`list_members` 增加昵称。
- 记账和改账增加可选 `paid_by`。多人账本里没给付款人也没给账户时，写成密钥的主人，并在结果里写明。
- 汇总增加“只算我付的”。
- 邀请和移出走同样的申请，点头只能由人来。
- 撤销记录的 `before` 增加付款人，否则撤销 AI 的修改会丢掉它；`after_hash` 只比正文，另加付款人比对。

### 8.2 跨账本移动（`sync/book_move.py`）

- 只有能改金额的人可以移。
- 付款人是成员：在目标账本里就保留，不在就变成没写。付款人是人物：移动的人自己的就保留，否则变成没写。
- 记录人不在目标账本里时，写成移动的人，不把陌生账号带过去。

### 8.3 导入导出

- 导入到多人账本时，确认请求可带 `paid_by_me`，由服务内部传给写入，不进正文和哈希。不带就留空。
- 导出文件暂不带付款人和记录人；导入格式是闭合的，加字段要单独定版本。写进模块文档的已知限制。

### 8.4 上线与回退

1. 在生产备份的隔离副本上演练迁移，记下耗时、每步笔数和多人账本数量。
2. 按 [Linux 手册](../../../deployment/linux/README.md)持发布锁，先备份，再停 API 和 worker，迁移，启动，查就绪。
3. 先用现行 `0.4.0+10` 三端验证，再发新客户端，当天发完。
4. 应用启动检查要求数据库版本完全一致，旧后端不能直接接新库。回退要先降级迁移再切回旧版本，会丢掉昵称、头像、人物、付款人和申请；账单和余额不受影响。
5. 降级会丢掉快照。搬回个人账本的账是正常账单，不受影响。

生产迁移和部署需要用户到时单独同意。

### 8.5 测试与文档

新增测试：`tests/people/`（资料、平等权限、点头、进出、人物、通知）、`tests/sync/test_payer.py`、`test_bill_rights.py`、`test_attribution.py`、`tests/jobs/test_book_leave.py`、`tests/test_people_migration.py`、`tests/ai_access/test_mcp_payer.py`。

每个切片跑相关目录；B5 完成后跑 `sync`、`data_tools`、`ai_access`、`admin` 和 `test_reports.py`；一期结束跑一次全量。

同步更新：

- 契约：`permissions.md`（含 `fixtures/ledger/permissions.json`）、`sync-v1.md`、`api.md`、`book-move-v1.md`、`ai-keys-v1.md`、`jobs.md`、`fixtures/ledger/attribution-cases.json`、`openapi.json`。
- 模块文档：新建 `AI/modules/people.md`，把 `members.md` 并入；更新 `server.md`、`sync.md`、`jobs.md`、`mcp.md`、`transactions.md`、`data-tools.md`、`contracts.md`，并在 `AGENTS.md` 映射表登记新路径。

## 9. 人情和链接对上人物（B8，二期）

迁移 `0023_favors`：

| 列 | 说明 |
|---|---|
| `id`、`user_id`、`person_id` | 只属于建的人 |
| `direction` | `they_helped`、`i_helped` |
| `what` | 1–200 字 |
| `day` | 业务日期 |
| `amount_minor`、`currency`、`currency_scale` | 可空，三个同时有或同时没有 |
| `bill_id` | 可空，手动挂上的红包、随礼；账单看不到了就只留文字 |
| `revision`、`deleted` | |

- 接口 `GET/POST/PATCH/DELETE /favors`，写入与人物共用信封、回执和 `person_state.revision`。每人最多 5000 条。
- 代付的账自动出现在时间线上，由客户端从本机账单拼，不存第二份。
- 任何响应都不给合计。人情不进报表、预算和导出。2026-12-27 用户同意 AI 读取人情。新增独立权限 `favors.read`，MCP 的 `list_favors` 只读本人未删除的人情，旧密钥不自动升级。只给出人物称呼、方向、日期、事项和可选金额，不返回账号关联或账单链接。验证权限矩阵、分页、撤权和跨用户隔离。

**用链接对上人物**：`person_links(id, person_id, token_hash, created_at, expires_at, used_by, revoked_at)`。对方登录后打开 `/#/know/<码>`，看到“小满想在自己的人物里标上你”，同意后写 `linked_user_id`。码只能用一次，7 天过期，对方可以随时解除。同在一本账里的人不需要这一步。

## 10. 注销账号（B9，二期）

`POST /users/me/close`，`{password, confirm_username}`。先返回会发生什么的清单，再执行。

**顺序**：申请时撤销所有会话和 AI 密钥，保留数据、成员关系及管理身份。等待 30 天，期间凭正确的登录名和密码可明确撤销，正常登录不会自动撤销。到期后由后台作业退出所有多人账本（按第 7 节一笔勾销，无需补调整余额）→ 删私有账本 → 清个人数据 → 账号变成空壳。撤销不复活原会话或密钥。

`users` 有 30 多处外键指着，所以留一行空壳，不真删：

| 数据 | 处理 |
|---|---|
| `users` 这一行 | 登录名换成 `closed-<编号>`，昵称、密码、头像清掉，写 `closed_at`。原登录名可以再给别人用 |
| 会话、刷新令牌、AI 密钥、同步设备、回执、拉取页、同步用的快照（不是退出时留下的那种） | 删 |
| 私有账本的账单、分类、预算、分录、变更历史、图片文件 | 删 |
| 多人账本里归自己的账 | 删，只留快照，显示“已注销的人”；快照里自己人物的名字清掉 |
| 自己记的、别的成员付的账 | 留，记录人显示“已注销的人” |
| 私人账户 | 删。多人账本里已没有账引用它 |
| 资产分组、汇率、币种设置、人情、导入批次 | 删 |
| 人物 | 多人账本用到的留一行、名字清掉；其余删 |
| 审计、备份记录、配置历史 | 留，指向空壳 |

- 验证密码与改密码共用限流。最后一个后台管理员不能注销。
- **旧备份里还有这个人**。备份按现有保留天数过期；恢复旧备份后要重新执行一遍注销，所以在数据库外留一份只有编号的注销清单，恢复手册加上这一步。
- 2026-12-27 用户确定等待期为 30 天，注销后不清本机账。执行前提示先导出。验收必须覆盖到期前后、错密码、撤销后再申请、恢复旧备份不复活已撤销的申请，以及最后一位管理员保护。

**验收**：清除注销者的昵称、原登录名、私人账户名和私有账单备注。用户于 2026-12-27 明确选择“沿用现有实现，保留共享快照备注”。共用账本的只读快照保留原备注，注销者的人物名清空。核对其他成员的账、图片和余额，核对并发改账及恢复旧备份后的注销清单重放。操作步骤见[恢复手册](../../../deployment/linux/README.md#备份与隔离恢复)。

## 11. 最近变动和恢复误删（B10、B11，三期）

**最近变动**：`book_activities`，`book_id` 和 `seq` 联合主键，`seq` 在账本锁内取。

- 记账单新增、修改、删除、恢复，导入和撤销，加入、退出、移出、点头，账本设置、分类和预算的修改。
- 和业务同一事务写入；重放不重复写；导入一批只写一条。只在多人账本里写。
- 内容只取公开投影里的字段，不超过 4 KB；账户只写“改了账户”。人物名字按读取时能看到的给。
- `GET /books/{id}/activities?before=<seq>&limit=50`，在籍成员可看。从上线那天开始记，先不清理，一个月后看大小再定。

**恢复误删**：`POST /books/{id}/deleted-bills/{bill_id}/restore`。

- 按同步契约，删除的账单不复活，用新编号另建一笔，走 `apply_command`。
- 付款人和记录人保留原来的。原账户是操作者自己的或账本共用的就带回，是别人的就不带。
- 只有原来能删这笔的人能恢复。同一笔只能恢复一次。
- 已删的分类和标签去掉；退款和报销先不支持，返回 `restore_not_supported`。

## 12. 错误码

| 代码 | 状态 | 含义 |
|---|---|---|
| `bill_not_yours` | 403 | 这笔不归你改；带 `part`：`money` 或 `notes` |
| `payer.not_allowed`、`payer.invalid`、`payer.account_mismatch` | 422 | 见 6.2 |
| `book_approval_required` | 409 | 要另一位成员点头 |
| `book_invite_waiting` | 409 | 邀请还在等点头 |
| `book_removal_impossible` | 409 | 只有两个人，移不走对方 |
| `book_last_member` | 409 | 只剩自己，请改用删除 |
| `book_has_members` | 409 | 还有别人在，不能删 |
| `book_leaving` | 409 | 正在退出，不能再往这本账写 |
| `leave_target_invalid` | 422 | 目标账本不是自己一个人的，或币种不同 |
| `role_not_offered` | 409 | 不再提供“只能看” |
| `request_closed` | 409 | 申请已经处理过 |
| `invite_limit`、`person_limit` | 409 | 到上限 |
| `name_invalid` | 422 | 昵称或名字不符合规则 |
| `person_name_in_use`、`person_in_use` | 409 | 重名；有账引用，只能收起 |
| `person_link_invalid` | 422 | 现在不同在一本账里 |
| `password_incorrect` | 403 | 密码不对。不用 401，免得客户端误以为要重新登录 |
| `password_unchanged` | 422 | 新旧密码相同 |
| `avatar_too_large` | 413 | 处理后仍太大 |

## 13. 风险

| 风险 | 处理 |
|---|---|
| 旧客户端改别人的账被拒绝，那本账的统计要等放弃这次修改才恢复 | 前后端同一天发；验收里走一遍放弃的流程 |
| 旧客户端覆盖付款人 | 没提交就不变；用真实旧请求做样本 |
| 迁移让已有导入不能撤销 | 不动 `payload` 和 `revision`，迁移前后比对摘要 |
| 导入去重失效 | `exclude_if` 加专门测试 |
| 两端对“谁能改”判断不同 | 一份共享样本，服务端为准 |
| 退出搬账时重复、漏账或余额变了 | 同一笔账换账本，不复制；每批与快照同事务；搬完才收回成员资格；逐账户核对余额 |
| 有人退出后，留下的人发现账本总数变少 | 界面写明快照有多少、不算在内 |
| 误点一笔勾销 | 要密码，写清笔数和金额；默认选项是回到个人账本 |
| 通知查询变慢 | 一列加一条分组查询，200 个连接压测 |
| 人物名字被不相干的人看到 | 只返回账单真正用到的；专门测没用到的不出现 |

读代码时另外看到：服务端代码和仓库内的 Nginx 配置里，都没有找到对登录密码的失败次数限制。不在本计划内，建议单独处理。
