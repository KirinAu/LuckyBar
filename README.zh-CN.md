<img src="Design/luckybar-app-icon-1024.png" width="112" alt="LuckyBar 图标">

# LuckyBar

[English](README.md) | **简体中文**

一个菜单栏图标，同时显示电池（圆环）、Wi-Fi（中间）和音量（四个点）。
点击它可以查看内存、储存空间、CPU、Wi-Fi、电池和音量。

## 安装

需要 Apple 芯片的 Mac 和 macOS 13 或更高版本。目前只在 macOS 27 上测试过。

1. 在 [Releases 页面](https://github.com/KirinAu/LuckyBar/releases)下载 `LuckyBar-<版本号>.dmg`，打开后把 LuckyBar 拖到“应用程序”（Applications）文件夹。
2. 打开它。这个版本没有经过 Apple 公证，所以第一次打开会被 macOS 拦下。
3. 前往“系统设置”>“隐私与安全性”，点击 LuckyBar 旁边的**仍要打开**。

也可以自己构建，这样不会出现上面的提示。

## 构建

- 构建：`./build.sh`（只需要 Xcode 命令行工具）
- 运行：`open build/LuckyBar.app`
- 打包成 dmg：`./package.sh`
- 把示例图标和面板导出为 PNG：`build/LuckyBar.app/Contents/MacOS/LuckyBar --preview <文件夹>`

## 图标

- **圆环：** 电池电量。接通电源时为绿色，低电量模式时为黄色，电量不高于 20% 时为红色。
- **圆环顶部：** 充电闪电、外接电源插头或电量百分比无框融入前景，背后连续的电量环在经过此处时平滑柔化为半透明磨砂雾感贯穿过去。
- **中间：** Wi-Fi 信号。蓝牙耳机连接时，这里会显示约两秒的蓝色耳机图标。
- **底部彩弧：** 音量（4 段加粗彩色弧段，从左到右为绿、黄、橙、红，按音量比例实色填充；静音时变灰）。
- **图标旁的竖条：** CPU（左）和内存（右）。macOS 报告内存压力时，内存条会变成橙色或红色。
  可以在“自定”>“活动条”中更改。
- **菜单栏功耗（可选）：** 在活动条右侧显示实时整机功耗（如 `16.8W`）。可在“自定”>“菜单栏显示功耗”中开启或关闭。

## 面板

- **功耗：** 在电池下方展示实时功耗流卡片（免 root 直读 AppleSMC；充电时拆分为“充入电池 / 供给电脑”上下两条独立流向线，同时支持电池放电、电源直供与混合放电），并附电池温度与循环次数。可在“自定”>“功耗”中开关。
- **Wi-Fi 与个人热点：** 点击这一行可发现同账号附近 iPhone/iPad 个人热点（显示 5G/蜂窝信号与电量并支持一键唤醒连接）及周边 Wi-Fi 网络。macOS 需要定位权限才能显示网络名称。
  你选择记住的密码保存在登录钥匙串中（“LuckyBar Wi-Fi”）；不记住的密码只会交给 macOS。
- **音量：** 点击箭头可以切换声音输出设备。
- **自定：** 选择面板显示的内容、语言（跟随系统、English 或简体中文），以及是否登录时打开。

## 网速

刘海两侧或下方的黑色区域会显示实时下载和上传速度。K 和 M 分别表示 KB/s 和 MB/s。
它不会挡住鼠标点击，有 App 全屏时会自动隐藏。可以在“自定”>“网速”中更改位置或关闭。

## 致谢

灵感来自 iPhone Duo 的合并状态栏图标。图标设计也参考了同类开源项目
[Status Trio](https://github.com/lingyired/status-trio)，代码为重新编写。
Logo 文件在 `Design/` 中，可以用 `python3 Design/build_logo.py` 重新生成（需要 Google Chrome）。

## 许可证

[MIT](LICENSE)
