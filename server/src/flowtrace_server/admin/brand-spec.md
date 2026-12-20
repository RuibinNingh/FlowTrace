# 流迹管理后台界面

后台沿用客户端的「纸面账页」。页面直接展示服务器的真实数据，桌面侧栏和手机底栏共享同一份权限判断。管理员查找账号、生成邀请和处理异常时，先看到对象、时间和状态，详细编号、校验结果和高风险操作在下一层展开。

## 组件与样式

- 先检查 `templates/components.html`。用 `ui.section` 分组，`ui.line` 做导航和状态行，`ui.stamp` 处理有时区的时间，`iso_time` 用于任务和清单的时间字符串。复用 `ui.account`、`ui.invitation`、`ui.invitation_form`，避免多个入口的操作字段分叉。
- `static/admin.css` 存放客户端同源的颜色、字体、间距、分隔和动效。暖纸底、墨色正文，蓝色突出主要操作。绿色和红色均配状态文字。Manrope、OFL 与流迹图标由服务器同源提供。后台表单和响应式表格写在 `static/pages.css`。禁止引入网络字体或第三方脚本。
- 桌面从 880px 起使用 232px 侧栏，概况双栏，敏感操作窄栏。手机优先显示账号数量和关键警报。服务管理员用底部加号发邀请。恢复管理员的导航只放可访问页面。触控目标至少 44px，支持暗色、键盘和减少动效。
- 列表行使用 `details.record[data-sheet] > summary.row + div.sheet-body`。无脚本时原地展开，脚本只移动真实表单到原生弹窗，关闭后归位并恢复焦点。复杂对比表格的每个单元格要有与表头一致的 `data-label`。长编号可折行，确认页完整显示目标。
- 管理变更由服务端重新核验角色、Origin、CSRF、目标、密码及版本。界面隐藏入口只为简化操作。邀请明文只出现在生成结果中。仅将外观偏好保存到本机，不缓存或输出私人数据。

## 验证

使用隔离的 PostgreSQL 库和独立 Chrome 上下文。检查 320、390、880、1280 四个宽度以及明暗外观。页面用 `tests/e2e/admin/paper_acceptance.cjs`，服务端用 `tests/admin`、`tests/test_admin_rendering.py`、`tests/test_identity.py`，按影响追加配置、任务、备份与恢复用例。
