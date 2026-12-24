# 2026-12-24 功能升级：手机导航水滴示例

> **任务**
> - 标识：feature-upgrade-phone-nav-lens
> - 状态：已交付

## 背景

用户原话：“可以 / 手机的玻璃拟态再改改,切换的时候加上滑动特效 / 知道我在说什么吧 / 做一版我看看”，过程中补充“能不能让+号居中?同时兼容特效”。第一句同时确认了[电脑端玻璃](2026-12-24_feature-upgrade-desktop-glass-prototype.md)和其余示例。基线为 `feature-upgrade` 分支的 `9a5678d`，执行环境为 Windows 本机与系统 Chrome，只用虚构数据。

## 行为变化

正式客户端和服务端没有变化。示例的手机端开启液态玻璃后：

- 选中项下面有一块浅色底。切换时它浮起成透镜滑过去，途中拉长，到位后轻轻回弹再落下。
- 可以按住拖动，松手落到最近的一项，松手前不切换页面。
- “记一笔”在导航正中。水滴从上面滑过并折射它，在它上面松手只会切到旁边的页面。
- 导航边缘清晰、能看出弯折，中间磨开。页面内容随切换方向轻移。
- 磨砂模式只滑动浅色底；关闭动效时直接到位；关闭玻璃时导航与现在一致。

## 影响文件

- `AI/plans/feature-upgrade/prototype/`：新增 `nav-lens.js`，修改 `glass.js`、`upgrade.css`、`upgrade.js`、`index.html`。
- `tests/e2e/feature-upgrade/prototype_check.cjs`：增加导航的点击、拖动、键盘、磨砂、关闭动效和关闭玻璃检查。
- `AI/plans/feature-upgrade/` 的 `plan.md`、`progress.md`。

## 已执行验证

- `node tests/e2e/feature-upgrade/prototype_check.cjs` 输出 `prototype ok`，没有页面错误，原有检查一并通过。
- 人工查看亮色、暗色下静止、按住、经过“+”和快速滑动的截图。首轮后减轻了边缘彩色、去掉锯齿，并把水滴改得更扁。
- 电脑上的 Chrome 里，从“资产”切到“流水”约 0.4 秒停稳；这次测量在“+”改回居中之前。

## 未执行验证

- 用户尚未确认这一版。
- 没有在 Flutter 或手机上试过，真机帧率未知。
- 没有测量玻璃上文字的对比度，只做了人工查看。
- 没有推送或部署。
