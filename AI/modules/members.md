# 一起记的人：客户端

> **速查**
> - 职责：一本账里有谁、谁付了多少，邀请、点头、移出、退出和快照；自己的人物和人情；昵称、头像、密码和注销；共用账本的最近变动。
> - 入口：`apps/flowtrace/lib/data/people/`、`domain/attribution/`、`features/people/`、`features/identity/`，从「我的 → 一起记的人 / 人物 / 账号」打开。
> - 不变量：谁付的、谁能改、算不算我花的都问 `BillPeople`，页面不各算各的；快照和人情不进合计；服务器没声明的能力不显示入口、不发送字段；换账号后旧回答不再使用。
> - 必跑测试：`test/people/`、`test/identity/`、`test/members/`、`test/ledger/ledger_lens_test.dart`；真实后端用 `python tests/e2e/people/isolated.py`。
> - 相关：[服务端](people.md)、[权限契约](../../contracts/permissions.md)、[客户端同步](client-sync.md)、[报表](reporting.md)、[组件库](ui-kit.md)、[讨论记录](../plans/people/decisions.md)。

## 当前行为

- `PeopleController`（`app.people`）取人员、人物、资料和旧账的归属，按账号存在本机设置里，断网时照样能看。这一点和以前“成员名单不写到设备上”不同。邀请码仍不写到设备上。
- `BillPeople` 把账本和人放在一起：付款人、记录人、`counts`（算不算我花的）、`reach`（能改全部、只能改备注、不能改）。判断规则在 `domain/attribution/`，和服务端跑同一份 `contracts/fixtures/ledger/attribution-cases.json`。
- 每次打开看的是一本账。没有“管账的人”，拉人和移出要另一位点头，两个人的账本谁也移不走谁。
- 退出：账回到个人账本，或输密码一笔勾销。留下的人看到数字空心的快照，不算进合计。
- 人情只记事，不合计，不写谁欠谁。有人情的人物不能删，只能收起。
- 别人都退出后，以前的账仍按原来的算法，不会突然都算成我花的。
- 注销要登录名和密码都对。先写清每本账会怎样；提交后等 30 天，期间所有设备退出。登录时密码对，会看到哪天清掉和“不注销了”，点了才撤销并登录。不清除这台设备上存过的账。
- 最近变动只在共用账本里有；误删的能找回来一次，退款、报销和调整余额找不回来。
- 连旧服务器时（没有 `people-v1`），「一起记的人」退回原来的 `features/members/members_page.dart`。

## 证据与缺口

见[前端完成记录](../logs/2026-12-27_people-client.md)。Windows 安装包和 Android 真机没有走过。旧页面的记录见[落地记录](../logs/2026-12-26_ui-v3-client.md)。
