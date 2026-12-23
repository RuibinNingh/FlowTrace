# 2026-12-23 功能升级包 0：可点击示例

> **任务**
> - 标识：feature-upgrade-prototype
> - 状态：已交付

## 背景

用户原话：“开始做吧，执行整个计划”。本任务是[功能升级计划](../plans/feature-upgrade/plan.md)的包 0：先做出可点击的界面示例，供用户确认后再改正式界面。基线为 `feature-upgrade` 分支的 `8b1438c`。执行环境为 Windows 本机与系统 Chrome，只使用合成数据。

## 行为变化

正式客户端和服务端没有变化。示例可在手机/桌面、亮色/暗色之间切换，包含：

- 记账页的多行备注、常驻标签行和 `#` 候选。
- 能识别日期、金额、标签、分类和类型的搜索页。
- “连接 AI”的创建密钥、风险提示、完全访问警告、操作记录与撤销。
- 实验室开关，以及关闭、液态、磨砂三种玻璃效果。

## 影响文件

- 新增 `AI/plans/feature-upgrade/prototype/`：示例页面、样例数据、搜索规则演示和玻璃滤镜。旧示例 `ux-overhaul/prototype/` 只被引用，没有改动。
- 新增 `tests/e2e/feature-upgrade/prototype_check.cjs`：用 Chrome 走完示例主流程并截图。
- 更新 `AI/plans/feature-upgrade/progress.md` 和本记录。

## 已执行验证

- `node --check` 检查示例脚本，全部通过。
- `node tests/e2e/feature-upgrade/prototype_check.cjs` 共三次，均输出 `prototype ok`，没有页面错误。后两次分别在修正首批界面问题和玻璃折射之后执行。
- 人工查看截图后修正：标签候选被裁切、弹层透出按钮蓝光、窄窗口顶栏文字竖排、液态导航过实。
- 对比开启和关闭滤镜的画面，发现折射位移过大，导航背后的一行字重复出现三次。把最大位移限制为边缘带的一半后，亮暗两套、两个滚动位置都不再重复，导航文字清楚。

## 未执行验证

- 用户尚未确认示例。确认后再把新增规则写进[设计规范](../plans/ux-overhaul/design-spec.md)。
- 示例的折射只在 Chrome 上看过，其他浏览器走磨砂，没有逐个测试。示例不能代表 Flutter 的实际帧率。
- 没有推送或部署。
