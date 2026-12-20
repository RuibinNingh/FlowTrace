# 自动同步、钱迹导入与分类的后端计划及实施结果

> 相关：[优化计划](plan.md) · [UI 设计规范](design-spec.md) · [需求记录](requirements.md) · [进度](progress.md)

## 0. 共同规则（每一项都适用）

1. **契约先行**：先改 `contracts/*.md`，再改代码；服务端改完运行导出，更新 `contracts/openapi.json`，并同步 `AI/modules/server.md`、相关模块文档（`AGENTS.md` 改动映射表）。
2. **能力协商**：每个新能力在 `GET /api/v1/server-info` 的能力列表里声明一个新名字（下文给出）。客户端只在看到该名字时使用新接口；旧服务器保持原行为。所有新增字段都是**可选**的，旧客户端忽略即可。
3. **不变量不动**：权限、epoch、预览哈希、原子发布、来源去重、撤销规则、金额整数精度、旧 50 行公共导入、旧同步 commit 上限，全部保持。任何项若需要改变这些，停止并回报用户。
4. **验证**：在隔离 PostgreSQL 新库跑 `server/tests/` 中对应目录的全部目标（数据工具见 `AI/modules/data-tools.md` 必跑测试；同步见 `AI/modules/sync.md`）；新增端点要有权限（他人/旧 epoch/旧会话）、分页上限、空数据、错误码测试。
5. **部署**：本计划不包含生产部署授权。生产配置（如 I5）、迁移上线、推送都需要用户单独确认。
6. **记录**：每完成一项，在 `AI/logs/` 写任务记录，并把本文件对应条目的“状态”改为实际结果（含提交号和测试数）。

## 1. 优先级总览

| 编号 | 能力名 | 内容 | 前端收益 | 优先级 | 状态 |
|---|---|---|---|---|---|
| S1 | `sync-notify-v1` | 同步变更通知（长轮询） | 多设备“自动同步”通过变更通知触发即时拉取，账单显示仍取决于同步耗时 | P0 | 已实现，见[验证](../../logs/2026-12-20_ux-delivery.md) |
| I1 | `import-stage-summary-v1` | 预览整批汇总 | 预览页顶部合计、筛选计数一次拿到，不用翻完所有分页 | P0 | 已实现，37 项定向验证 |
| I2 | `import-requirement-stats-v1` | 分类对应项附带笔数和金额 | 对应页显示“38 笔 · 1,568.10”，按影响排序 | P1 | 已实现，含兼容验证 |
| I3 | `import-create-categories-v1` | 发布事务内创建缺失分类 | 去掉“先在本机建分类、等同步确认”这一步，更快也更稳 | P1 | 已实现，同事务验证通过 |
| C1 | `category-glyph-v1` | 分类可选“字标”字段 | 用户可把“工资”显示为“薪” | P2 | 已实现，兼容旧请求及显式清空 |
| I4 | `qianji-category-path-v1` | 钱迹映射键保留一级/二级 | 可自动建父子分类 | P2 | 已实现，保留旧键 |
| I5 | — | 生产 `worker_poll_seconds` 调到 0.5 | 导入每一步少等约 0.5 秒 | P2（生产配置，需授权） | 隔离环境已验，线上未变更 |
| I6 | `import-history-v1` | 统一导入记录查询 | 换设备后也能看到之前的导入记录 | P3 | 已实现，跨设备只读 |

## 2. S1 同步变更通知 `sync-notify-v1`（P0）

**为什么**：用户唯一的硬性要求是“自动同步”。前端已实现：本机有改动 1.5 秒内自动推送；登录、联网、回到前台立即同步；联网期间每 60 秒拉一次（`lib/app/auto_sync.dart`）。现有服务通过权限范围内的修订变化通知其他设备。

**接口**：`GET /api/v1/sync/notify?after=<opaque_token>&timeout=25`

- 认证、CSRF、会话、epoch 校验同现有同步端点；只看调用者当前**有读权限**的 scope。
- 立即返回 `{ "changed": true, "token": "<new>" }`：自 `after` 以来有调用者可见的新 commit（含他人在共享账本的写入、导入发布、撤销）。
- 否则最多挂起 `timeout` 秒（上限 30，服务端可更小），超时返回 `{ "changed": false, "token": "<same or new>" }`。
- `after` 缺省：返回当前 token，`changed: false`，不挂起。token 不透露 commit 内容或数量，只用于比较。
- epoch 变化、会话失效：返回与现有同步一致的错误码（客户端已处理）。
- 实现建议：PostgreSQL `LISTEN/NOTIFY` 或按用户可见 scope 的最大 commit 序号轮询（≤1 秒）；每个会话同时最多 1 个挂起请求，多余的立即返回 `changed:false`；不得占用写事务。

**前端如何用**：`AutoSyncController` 在联网时维持一个长轮询循环，`changed:true` 时立即调用现有 `synchronize`；服务器未声明能力时保持 60 秒拉取。

**验收**：两个会话 A/B；A 写一笔后 B 的挂起请求在 2 秒内返回 `changed:true`；无权限 scope 的写入不唤醒；超时正确；并发第二个挂起请求立即返回；旧 epoch 拒绝；压测 200 个挂起连接内存稳定。

## 3. I1 预览整批汇总 `import-stage-summary-v1`（P0）

**为什么**：预览页（设计规范 §5.8 第③步）顶部要显示“将导入 105 笔 · 支出 · 收入 · 3 笔退款已关联 · 日期范围 · 重复将跳过 N 笔”。现在客户端只能逐页读 `rows` 自己累加，行数 >2000 时只能显示笔数。

**接口**：`GET /api/v1/data-tools/import-stages/{stage_id}/summary?stage_version=N`

- 只在 `ready`（预览完成）及之后可读；权限、origin、epoch、version 规则同现有 `rows`。
- 响应（全部是预览结果的确定性汇总，与 `preview_hash` 同一版本）：

```json
{
  "stage_version": 3,
  "preview_hash": "…",
  "row_count": 105,
  "by_status": {"new": 102, "duplicate": 3, "invalid": 0},
  "by_bill_type": {"expense": 97, "income": 5, "refund": 3, "reimbursement": 0, "transfer": 0},
  "totals": [{"currency": "CNY", "currency_scale": 2, "expense_minor": "1634340", "income_minor": "5100000", "refund_minor": "71980"}],
  "date_range": {"first": "2026-08-01", "last": "2026-11-29"},
  "linked_refunds": 3,
  "categories_to_create": ["支出 · 宵夜", "支出 · 水果"]
}
```

- 金额字符串整数，按币种分组；只统计 `new` 行（重复行单列计数，不计入合计）。`categories_to_create` 在 I3 上线前返回空数组。

**前端降级**：没有该能力时，行数 ≤2000 由客户端读完分页累加，否则只显示笔数。

**验收**：与逐行累加结果逐字段相等（含退款、跨币种、重复）；状态非 ready 返回 409；版本不符 409；他人 404/403 同现有规则。

## 4. I2 分类对应项统计 `import-requirement-stats-v1`（P1）

**接口**：现有 `GET …/{stage_id}/requirements` 的每个 item 增加可选字段：

```json
{"row_count": 38, "totals": [{"currency": "CNY", "currency_scale": 2, "amount_minor": "156810"}]}
```

- 统计该原始名称/标识在本批中被引用的行数和金额（按币种）。parse 时与 requirements 一起持久化，requirements hash 计算**不包含**这两个字段（避免改变既有映射哈希）。

**前端降级**：不显示笔数和金额，按首次出现顺序排列。

## 5. I3 发布事务内创建缺失分类 `import-create-categories-v1`（P1）

**为什么**：用户已确认“缺分类默认新建同名分类”（D1）。现在前端只能先在本机建分类、推送、等服务端接受后再把新 ID 写进映射——慢且有中间失败态。

**契约**：`StageMapping` 增加可选字段：

```json
"create_categories": [
  {"source_key": "支出 · 宵夜", "name": "宵夜", "kind": "expense", "parent_source_key": null, "client_id": "<uuid>"}
]
```

- 映射里引用 `client_id` 即表示“用将要创建的分类”。`client_id` 是客户端预先生成的 UUID，作为新分类的实体 ID（与现有按用户隔离的来源重写规则一致；若规则要求重写，则返回映射表）。
- preview 时**不写**账本，只校验名称/类型合法、同账本无同类型同名冲突（有则 409 并给出冲突的现有分类 ID，前端改为映射到它）。
- apply 时在**同一发布事务**内先创建分类、再写账单；任一失败全部回滚。创建的分类作为本批次的一部分，撤销时若分类未被批次外账单引用则一并删除（撤销语义写进契约），否则保留分类并在撤销结果里说明。
- 同步：新分类与账单一起进入同一组 publication，客户端通过现有 group pull 安装。

**前端降级**：本机建分类 → 等同步确认 → 再保存映射（已在导入页实现，见 `lib/features/data_tools/`）。

**验收**：preview 零写入；apply 原子；重放幂等；撤销恢复（含“分类已被后续账单使用”分支）；同名冲突 409；他人账本拒绝。

## 6. C1 分类字标 `category-glyph-v1`（P2）

- `contracts/management-v1.md` 与同步 payload 的 category 闭合字段增加可选 `glyph`：1 个字形（grapheme）、非空白、≤ 8 个 UTF-16 码元。
- 服务端校验同 `icon`；客户端 `ledger_validation.dart` 的 `_categoryFields` 同步加入（这一步由前端实现，后端只需契约与服务端校验）。
- 前端已在读取 `payload['glyph']`（`FtGlyph.of(name, glyph: …)`），缺省取名称首字。

## 7. I4 钱迹分类路径 `qianji-category-path-v1`（P2）

- `contracts/qianji-export-v1.md`：映射键在声明该能力时改为 `收入 · 一级 / 二级`（有二级时），并在 requirement 里提供 `parent_name`。旧键继续接受。
- 与 I3 配合：`create_categories` 可带 `parent_source_key`，同批先建父再建子。

## 8. I5 生产 worker 轮询（P2，需用户授权）

- 把生产运行配置 `worker_poll_seconds` 从 1.0 调到 0.5（后台“运行配置”页即可，配置有版本 CAS）。观察 CPU 与数据库连接一周。前端已把状态轮询改为前 10 秒 500ms。

## 9. I6 统一导入记录（P3）

- `GET /api/v1/data-tools/import-history?cursor=`：本人可见的 stage 与旧导入批次合并列表：文件名、格式、时间、笔数、状态（进行中 / 已导入 / 已撤销 / 已放弃 / 已过期）、可否撤销。只读、分页 ≤100。
- 前端降级：本机保存的导入记录 + 现有“操作历史”接口拼合。

## 10. 集成与交付

以上是原定验收目标和请求示例。实际字段、约束与能力协商以[导出的接口定义](../../../contracts/openapi.json)、[同步模块](../../modules/sync.md)和[导入模块](../../modules/data-tools.md)为准。S1 对应 6b847d9，I1/I2 对应 fe87737，I3/I4 对应 cbddab2，I6 对应 ab8a79d，C1 对应 007983a。测试及 0.1.3+4 本地交付范围见[续作记录](../../logs/2026-12-20_ux-delivery.md)。新服务需同步安装依赖、将数据库迁移到 0018、更新 API 与 worker。生产未执行这些操作。
