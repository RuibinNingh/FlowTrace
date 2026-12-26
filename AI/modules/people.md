# 一起记的人与账号资料

> - 职责：本人资料、共享成员审批、私人人物、账单归属与退出快照。
> - 入口：`server/src/flowtrace_server/profiles/`、`people/`、`books/membership.py`、`books/departures.py`、迁移 `0022_people`。
> - 不变量：成员权限与人物分开；归属不进账单正文；退出由锁内作业处理；快照不进账务查询。
> - 必跑测试：隔离 PostgreSQL 下 `python -m pytest tests/people tests/sync tests/ai_access tests/jobs tests/data_tools`。
> - 相关：[成员](members.md)、[权限](../../contracts/permissions.md)、[API](../../contracts/api.md)、[同步](sync.md)、[作业](jobs.md)。

一期服务端由 `profiles-v1`、`book-equal-v1`、`people-v1`、`bill-attribution-v1` 和 `book-leave-v1` 协商。已在册的 owner 和 editor 都可管理；邀请被多人账本使用或申请移出时要求另一位在册成员表态。旧 viewer 保留读取和审批资格。普通应用会话修改资料、表态、确认代记及退出。无共同账本的用户互相看不到头像。头像裁剪、去元数据后存入数据库并随其备份。

归属由服务端按写入时的账户、成员和明确提交的付款人保存。写入、移动、导入撤销、AI 变更都走统一的当前账单权限。账单归属历史从单独分页接口补齐。移出的当前权限立即撤销；本人发起退出时，工作进行期间可读，禁止继续写入。另一位成员可读取脱离统计的历史快照。退出按当前已提交的账单分批处理，作业、账单和快照在同一 PostgreSQL 事务推进。

上线前须用备份副本演练迁移和旧版三端，联调客户端并单独进行正式发布。人情、人物关联确认和账号注销属于二期。
