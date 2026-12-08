# Orca for HarmonyOS

非官方鸿蒙原生客户端。连接 [桌面 Orca](https://github.com/stablyai/orca) 后，可在手机上继续 Agent 聊天、操作终端、浏览工作区和文件。

以官方 Orca Android 1.4.281 的实现为基准。

目前是源码预览版，暂无安装包下载，不支持离线推送。

## 构建与安装

已验证的构建环境：Node.js 24、pnpm 12、DevEco Studio 6.1.1（SDK API 24）。首次构建时在仓库根目录运行：

```sh
npm ci
cp build-profile.example.json5 build-profile.json5
```

用 DevEco Studio 打开工程，配置调试签名后运行到真机。无签名 HAP 不能直接安装。运行 `npm test` 可执行本地测试。

## 配对

在手机上点「添加电脑」，扫描桌面 Orca 的配对二维码，或粘贴配对码。要撤销授权，在桌面 Orca 的已配对设备中移除手机。

## 许可证

[MIT](LICENSE)
