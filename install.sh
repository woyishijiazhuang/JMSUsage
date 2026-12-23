#!/bin/bash
# JMSUsage 安装 / 开机自启 / 卸载脚本
set -euo pipefail
cd "$(dirname "$0")"

DEST="$HOME/Applications/JMSUsage.app"
LA="$HOME/Library/LaunchAgents/com.jmsusage.widget.plist"
LABEL="com.jmsusage.widget"
UID_NUM="$(id -u)"

build_and_install() {
    ./build.sh
    mkdir -p "$HOME/Applications"
    pkill -x JMSUsage 2>/dev/null || true
    sleep 1
    rm -rf "$DEST"
    cp -R dist/JMSUsage.app "$DEST"
    open "$DEST"
}

case "${1:-install}" in
    install)
        build_and_install
        echo "==> 已安装并启动: $DEST"
        echo "==> 开机自启: ${0} autostart（在桌面卡片上右键 → 退出 可临时关闭）"
        ;;
    autostart)
        [ -d "$DEST" ] || build_and_install
        mkdir -p "$(dirname "$LA")"
        cat > "$LA" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.jmsusage.widget</string>
    <key>ProgramArguments</key>
    <array>
        <string>$DEST/Contents/MacOS/JMSUsage</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
</dict>
</plist>
PLIST
        launchctl bootout "gui/$UID_NUM" "$LA" 2>/dev/null || true
        launchctl bootstrap "gui/$UID_NUM" "$LA"
        echo "==> 已开启开机自启（${LABEL}）"
        ;;
    noautostart)
        launchctl bootout "gui/$UID_NUM" "$LA" 2>/dev/null || true
        rm -f "$LA"
        echo "==> 已关闭开机自启"
        ;;
    uninstall)
        launchctl bootout "gui/$UID_NUM" "$LA" 2>/dev/null || true
        rm -f "$LA"
        pkill -x JMSUsage 2>/dev/null || true
        rm -rf "$DEST"
        echo "==> 已卸载 JMSUsage（源码和日志保留）"
        ;;
    *)
        echo "用法: $0 [install|autostart|noautostart|uninstall]"
        exit 1
        ;;
esac
