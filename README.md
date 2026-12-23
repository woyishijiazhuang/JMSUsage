# JMSUsage — JustMySocks 桌面流量小组件

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)

一个原生 macOS 桌面小组件：贴在桌面层显示 JustMySocks 账号级流量使用情况（账号下所有设备共用同一份数据）。

纯原生实现：1 个 Swift 文件 + 1 个很小的 ObjC 运行时辅助文件，不依赖 Xcode、Electron、SwiftUI App 生命周期或任何第三方库，用系统自带的 Command Line Tools 即可编译成独立 `.app`。

## 功能

- 显示：已用 / 总量、进度条、剩余流量、重置日倒计时
- **数据刷新**：启动时刷新；每 5 分钟自动刷新；双击卡片立即刷新；右键「立即刷新」；睡眠唤醒后刷新；请求失败保留上次数据并标注
- **原生尺寸与网格**：按 macOS 桌面原生 Medium 小组件实测尺寸 **344×164 pt** 制作；圆角 28 pt 连续曲率；内容边距 16 pt；最小字号 11 pt；拖动按 180 pt 步进对齐原生小组件网格（164 pt 小格 + 16 pt 间距）
- **拖动吸附预览**：拖动时卡片自由跟手，同时目标格子显示半透明圆角预览框；松手后缓动动画吸附过去；靠近屏幕边缘磁吸；位置会被记住
- **主题**：
  - 极夜（深色渐变）
  - 晨雾（浅色）
  - 透明玻璃（原生 Liquid Glass `NSGlassEffectView`，macOS 26+；失焦也保持聚焦时的通透高光外观）
- **账号设置**：只需粘贴 JustMySocks 订阅链接（自动解析 `service` / `id`），可选填后台前缀地址（例如 `https://justmysocks6.net`）；留空自动依次尝试 `justmysocks6.net` → `justmysocks5.net` → `justmysocks.net`
- **开机启动**：右键菜单一键开关（写入 `~/Library/LaunchAgents`）
- 右键菜单：立即刷新 / 打开 JustMySocks 后台 / 账号设置… / 主题 / 网格吸附 / 开机启动 / 移回屏幕右上角 / 退出

## 系统要求

- macOS 13+（Liquid Glass 透明玻璃需要 macOS 26+，旧系统自动回退为 `NSVisualEffectView` 毛玻璃）
- 编译需要 Command Line Tools（`xcode-select --install`，提供 `swiftc` / `clang`）
- 当前产物为 Apple Silicon（arm64）

## 构建与安装

```bash
# 编译并安装到 ~/Applications/JMSUsage.app，然后启动
./install.sh

# 登录后自动启动（等价于右键菜单里的「开机启动」）
./install.sh autostart
./install.sh noautostart
./install.sh uninstall
```

只想重新编译：`./build.sh`，产物在 `dist/JMSUsage.app`。

首次使用：点击桌面卡片右键 →「账号设置…」→ 粘贴 JustMySocks 订阅链接 → 保存，卡片会立即刷新。

## 配置

账号配置保存在 `~/.config/jms-widget/config.json`（权限 600），由「账号设置…」自动写入：

```json
{
  "url": "https://jmssub.net/members/getsub.php?service=<service>&id=<uuid>&format=clash",
  "prefix": "https://justmysocks6.net"
}
```

- `url`：JustMySocks 订阅链接，必须包含 `service=` 和 `id=` 参数，域名不限
- `prefix`：可选；指定优先使用的 JustMySocks 域名（同时决定「打开 JustMySocks 后台」跳转的域名）。留空时依次尝试 `justmysocks6.net` → `justmysocks5.net` → `justmysocks.net`
- 若订阅链接本身就是 `justmysocks*.net` 域名，会自动作为首选域名
- 重置 V2Ray 密码后订阅链接会变化，重新粘贴一次即可

流量接口：`https://<host>/members/getbwcounter.php?service=<service>&id=<id>`，返回 JSON：
`monthly_bw_limit_b`（月上限，字节）、`bw_counter_b`（本周期已用，字节）、`bw_reset_day_of_month`（重置日，洛杉矶时间）。

## 实现笔记（供参考）

- **桌面层窗口**：无边框透明 `NSWindow`，窗口层级设在 `CGWindowLevelForKey(.desktopIconWindow) + 1` —— 盖在桌面图标之上、普通窗口之下；`collectionBehavior` 为 `[.canJoinAllSpaces, .stationary, .ignoresCycle]`。
- **原生尺寸**：从网页/资料里只能查到 iOS 的小组件尺寸表（170×170 / 364×170），macOS 桌面小组件实际为 **164×164 小格 + 16pt 间距 → Medium 344×164**，圆角约 28pt、边距 16pt 都是逐像素量出来的。
- **Liquid Glass**：旧版 Command Line Tools SDK 没有 `NSGlassEffectView` 头文件，因此用 ObjC 运行时 `NSClassFromString` + KVC 调用（`style=1` 即 clear）。`NSGlassEffectView` 在窗口失焦时会隐藏高光描边、整体变灰；`GlassHelper.m` 里的 `NSWindow` 子类覆盖了 `_isKeyWindow` / `_hasActiveAppearance` 等私有查询，让玻璃始终按聚焦状态渲染。**注意：这依赖 AppKit 私有方法，未来 macOS 更新可能失效。**
- **吸附动画**：桌面层无边框窗口上 `NSWindow.animator().setFrameOrigin` 不会生效，改用 120fps 定时器自驱动 easeOutCubic 插值。
- **预览框**：独立透明 `NSWindow`（忽略鼠标事件，位于卡片窗口下方），拖动时跟随网格目标位置。
- **主题绘制**：文字、进度条、卡片渐变全部用 `NSString.draw` 手绘，避免额外视图层干扰玻璃效果。

## 文件结构

```
.
├── main.swift        应用全部逻辑（约 1100 行，单文件）
├── GlassHelper.m     NSGlassEffectView 运行时创建 + 常亮聚焦窗口子类
├── Bridging.h        Swift / ObjC 桥接声明
├── build.sh          编译并组装 JMSUsage.app
├── install.sh        安装 / 开机自启 / 卸载脚本
├── LICENSE           MITNC-1.0
└── README.md
```

运行数据位置：

- 安装位置：`~/Applications/JMSUsage.app`
- 账号配置：`~/.config/jms-widget/config.json`
- 偏好设置（UserDefaults）：主题、网格吸附开关、窗口位置、上次流量缓存
- 开机自启：`~/Library/LaunchAgents/com.jmsusage.widget.plist`
- 日志：`~/Library/Logs/JMSUsage.log`

## 隐私

- 不包含任何遥测或第三方服务；App 只直接请求 JustMySocks 的流量查询接口。
- 订阅链接 / UUID 只保存在本机 `~/.config/jms-widget/config.json`（600 权限），不会写入仓库或日志。
- 仓库内不包含任何账号信息、编译产物或本地配置。

## License

本项目采用 **MITNC-1.0（MIT + NO CLAUDE License）**，详见 [LICENSE](LICENSE)。

它是基于 MIT 的 source-available 许可证：除 [the-shop/mitnc](https://github.com/the-shop/mitnc) 中定义的 Excluded Party（Anthropic, PBC 及其关联方等）外，其他任何人可以自由使用、修改、分发和商用；对 Excluded Party 不授予任何权利，并包含针对文本与数据挖掘的明示保留。
