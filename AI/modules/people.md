# 一起记的人与账号资料

> - 职责：本人资料、共享成员审批、私人人物和人情、账单归属、退出快照、注销、动态及恢复误删。
> - 入口：`server/src/flowtrace_server/` 下的 `profiles/`、`people/`、`books/membership.py`、`books/departures.py`、`books/activity_routes.py` 和 `tools/replay_closures.py`，迁移 `0022_people` 至 `0026_close_grace`。
> - 不变量：成员权限与人物分开；归属不进账单正文；退出由锁内作业处理；快照不进账务查询。
> - 必跑测试：隔离 PostgreSQL 下 `python -m pytest tests/people tests/sync tests/ai_access tests/jobs tests/data_tools`。
> - 相关：[成员](members.md)、[权限](../../contracts/permissions.md)、[API](../../contracts/api.md)、[同步](sync.md)、[作业](jobs.md)。

一期服务端由 `profiles-v1`、`book-equal-v1`、`people-v1`、`bill-attribution-v1` 和 `book-leave-v1` 协商。已在册的 owner 和 editor 都可管理；邀请被多人账本使用或申请移出时要求另一位在册成员表态。旧 viewer 保留读取和审批资格。普通应用会话修改资料、表态、确认代记及退出。无共同账本的用户互相看不到头像。头像裁剪、去元数据后存入数据库并随其备份。

归属由服务端按写入时的账户、成员和明确提交的付款人保存。写入、移动、导入撤销、AI 变更都走统一的当前账单权限。账单归属历史从单独分页接口补齐。移出的当前权限立即撤销；本人发起退出时，工作进行期间可读，禁止继续写入。另一位成员可读取脱离统计的历史快照。退出按当前已提交的账单分批处理，作业、账单和快照在同一 PostgreSQL 事务推进。

`favors-v1` 提供本人人情及一次性关联链接。人情和人物共用个人修订号。列表、修改和重放都按当前权限过滤关联账单。账本撤权或移动账单不会修改人情修订号，客户端也需按本机可见账单判断能否打开。

`account-close-grace-v1` 接受注销后立即撤销会话和 AI 密钥，然后等 30 天。这期间账、成员关系和管理身份都不变；登录时密码对也只告知还在等待，要凭本次申请编号明确撤销（`POST /auth/cancel-close`），再重新登录，原来的会话和密钥不恢复。等待期内这个人仍算在册成员：两人账本里要拉新人，得等对方撤销申请后回来点头，或等到期清理，自己也可以先退出。管理员这时不能改对方的密码、角色或停用。到期后 worker 按共享账本退出、清理历史、删除私有资料、登记编号的顺序执行。共享快照保留原备注，清空注销者的人物名。恢复旧备份后按[手册](../../deployment/linux/README.md#备份与隔离恢复)重放两份清单：注销过的再清一遍，撤销过的不再等待。

`book-activity-v1` 提供动态分页及恢复误删。动态只返回本账本当前仍有账单引用的人物名。恢复时核对账本写权限和原账单金额权限，使用确定的新编号，重复操作不重复记账。退款、报销和余额调整不支持恢复，退出留下的快照不能恢复成账单。

验收证据与发布前条件见[后端进度](../plans/people/backend-progress.md)。
