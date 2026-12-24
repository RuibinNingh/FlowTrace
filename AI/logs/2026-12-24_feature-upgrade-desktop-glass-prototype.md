# 2026-12-24 功能升级：电脑端玻璃示例

> **任务**
> - 标识：feature-upgrade-desktop-glass-prototype
> - 状态：已交付

## 背景

用户原话：“电脑的玻璃拟态没有什么好的展现形式吗?不强行套”，看过方案后回复“可以,做示例我看看”。原示例把手机的玻璃位置搬到电脑端，首页几乎看不出变化。本任务接续[包 0 示例](2026-12-23_feature-upgrade-prototype.md)，基线为 `feature-upgrade` 分支的 `2984b74`，执行环境为 Windows 本机与系统 Chrome，只用虚构数据。

## 行为变化

正式客户端和服务端没有变化。示例的电脑端开启玻璃后：

- Windows 外壳的侧栏和标题栏透出模拟壁纸的颜色，可切换三种壁纸；浏览器外壳的侧栏保持纸面。
- 流水和统计页的月份、日历、搜索、月/年切换变成悬浮玻璃，账单从下面滚过。
- 账单可以右键打开玻璃菜单，内容与正式应用一致。
- 弹窗、记一笔、账单详情和轻提示回到纸面。
- 可以用网址参数直接打开指定状态，例如 `?view=desk&glass=on`。

手机端的玻璃效果不变。

## 影响文件

- `AI/plans/feature-upgrade/prototype/` 的 `index.html`、`upgrade.css`、`upgrade.js`、`glass.js`。
- `tests/e2e/feature-upgrade/prototype_check.cjs`：增加右键菜单、统计页、暗色、浏览器外壳和弹窗为纸面的检查。
- `AI/plans/feature-upgrade/` 的 `plan.md`、`progress.md`。

## 已执行验证

- `node tests/e2e/feature-upgrade/prototype_check.cjs` 两次均输出 `prototype ok`，没有页面错误。
- 人工查看亮色、暗色、Windows、浏览器和手机截图。首轮后修正三处：侧栏颜色过重、工具条后面的字干扰月份、“月 / 年”没有垂直居中。

## 未执行验证

- 用户尚未确认示例。
- 侧栏材质是用网页模拟的，没有在 Flutter 窗口上试过；滚动时的实际帧率也没有测。
- 没有测量玻璃上文字的对比度，只做了人工查看。
- 没有推送或部署。
