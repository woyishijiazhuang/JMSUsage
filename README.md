# JMSUsage — JustMySocks 桌面流量小组件

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)

一个原生 macOS 桌面小组件：贴在桌面层显示 JustMySocks 账号级流量使用情况（账号下所有设备共用同一份数据）。

纯原生实现：Swift + 一个很小的 ObjC 运行时辅助文件，不依赖 Xcode、Electron 或任何第三方库，用系统自带的 Command Line Tools 即可编译成独立 `.app`。

## 功能

- 显示：已用 / 总量、进度条、剩余流量、重置日倒计时
- **数据刷新**：启动刷新；每 5 分钟自动刷新；双击卡片立即刷新；右键「立即刷新」；睡眠唤醒刷新；请求失败保留上次数据；超过 15 分钟未更新时状态点与底部文字变为橙色提示
- **原生尺寸与网格**：按 macOS 桌面原生 Medium 小组件实测尺寸 **344×164 pt**；圆角 28 pt 连续曲率；内容边距 16 pt；最小字号 11 pt；拖动按 180 pt 步进对齐原生小组件网格
- **拖动吸附预览**：拖动时自由跟手，目标格子显示半透明圆角预览框；松手后缓动动画吸附；靠近屏幕边缘磁吸；位置记忆
- **主题**：极夜（深色）/ 晨雾（浅色）/ 透明玻璃（原生 Liquid Glass `NSGlassEffectView`，macOS 26+，失焦保持聚焦高光）
- **账号设置**：粘贴 JustMySocks 订阅链接（自动解析 `service` / `id`），可选填后台前缀地址（如 `https://justmysocks6.net`）；留空自动依次尝试 `justmysocks6.net` → `justmysocks5.net` → `justmysocks.net`
- **开机启动**：右键菜单一键开关（LaunchAgent）

## 系统要求

- macOS 13+（Liquid Glass 需要 macOS 26+，旧系统自动回退 `NSVisualEffectView` 毛玻璃）
- 编译需要 Command Line Tools（`xcode-select --install`）
- 当前产物为 Apple Silicon（arm64）

## 构建与安装

```bash
./install.sh              # 编译并安装到 ~/Applications/JMSUsage.app，然后启动
./install.sh autostart    # 登录后自动启动（等价于右键菜单里的「开机启动」）
./install.sh noautostart  # 关闭开机自启
./install.sh uninstall    # 卸载 App 和开机自启（源码与日志保留）
```

只想重新编译：`./build.sh`，产物在 `dist/JMSUsage.app`。

首次使用：右键卡片 →「账号设置…」→ 粘贴 JustMySocks 订阅链接 → 保存，卡片会立即刷新。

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

## 目录结构

```
jms-widget/
├── main.swift                    入口（单实例检查 + NSApplication 启动）
├── Core/                         与 UI 无关的核心逻辑
│   ├── Models.swift              Usage / JMSConfig / FetchError
│   ├── Theme.swift               三套主题与配色
│   ├── Logging.swift             轻量日志（~/Library/Logs/JMSUsage.log）
│   ├── Formatting.swift          流量、日期格式化与过期判断
│   ├── Account.swift             订阅链接解析、配置读写、前缀规范化
│   └── Networking.swift          JMS 流量接口请求（系统代理 → 本地代理 → 备用域名）
├── UI/
│   ├── WidgetView.swift          事件处理、背景、状态点、公共绘制工具
│   ├── WidgetView+Content.swift  数据区与空/加载状态绘制
│   └── PreviewView.swift         拖动吸附预览框
├── App/
│   ├── AppDelegate.swift         窗口创建、刷新调度、缓存、过期检查
│   ├── AppDelegate+Layout.swift  吸附、拖动预览、位置记忆、缓动动画
│   └── AppDelegate+Menu.swift    右键菜单、账号设置弹窗、开机自启（LaunchAgent）
├── Native/
│   ├── GlassHelper.m             Liquid Glass 视图创建 + 常亮聚焦窗口子类
│   └── Bridging.h                Swift / ObjC 桥接声明
├── build.sh / install.sh         构建 / 安装脚本
├── LICENSE                       MITNC-1.0
└── README.md
```

## 实现笔记（供参考）

- **原生尺寸**：从资料里只能查到 iOS 的小组件尺寸表（170×170 / 364×170），macOS 桌面小组件实测为 **164×164 小格 + 16pt 间距 → Medium 344×164**，圆角 28pt、边距 16pt。
- **Liquid Glass**：旧版 Command Line Tools SDK 没有 `NSGlassEffectView` 头文件，用 ObjC 运行时 `NSClassFromString` + KVC 调用（`style=1` clear）。`NSGlassEffectView` 失焦时会隐藏高光描边变灰；`GlassHelper.m` 的 `NSWindow` 子类覆盖 `_isKeyWindow` / `_hasActiveAppearance` 等私有查询，让玻璃始终按聚焦状态渲染。**依赖 AppKit 私有方法，未来 macOS 更新可能失效。**
- **吸附动画**：桌面层无边框窗口上 `NSWindow.animator().setFrameOrigin` 不生效，改用 120fps 定时器自驱动 easeOutCubic 插值。
- **状态提示**：正常只显示「更新于 HH:mm」；失败或超过 15 分钟未更新时才显示橙色提示；操作说明不常驻界面（双击刷新、右键菜单是快捷方式，右键「立即刷新」是主要入口）。

## 隐私

- 不包含任何遥测或第三方服务；App 只直接请求 JustMySocks 流量接口。
- 订阅链接 / UUID 只保存在本机 `~/.config/jms-widget/config.json`（600 权限），不写入日志、不进入仓库。
- 仓库不包含账号信息、编译产物或本地配置。

## License

本项目采用 **MITNC-1.0（MIT + NO CLAUDE License）**，详见 [LICENSE](LICENSE)。

它是基于 MIT 的 source-available 许可证：除 [the-shop/mitnc](https://github.com/the-shop/mitnc) 中定义的 Excluded Party（Anthropic, PBC 及其关联方等）外，其他任何人可以自由使用、修改、分发和商用；对 Excluded Party 不授予任何权利，并包含针对文本与数据挖掘的明示保留。
