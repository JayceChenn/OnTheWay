<div align="center">

**简体中文** · [English](distribution.en.md)

</div>

# 独立 macOS 安装包

## 当前范围

- Apple Silicon（M 系列），构建目标为 macOS 13.5 或更高版本。
- Node.js 26.12.1、后台服务、诊断页面和七款 Mode 的资源均随 App 打包。
- 奶蛙的模型不进入 App；25 张运行图片和上游非商业许可进入 App。代码的 Apache-2.0 许可不改变素材许可。
- 用户不需要 Node、Homebrew、Xcode 或本项目源码。
- 此流程用于 Mac App Store 之外的直接分发；正式发行遵循下方签名、公证流程。

## 构建

开发者需要 macOS、Node.js 26.8.1+ 和 Xcode Command Line Tools：

```sh
npm run check
npm test
npm run test:macos
# 发行打包前先提交源码改动。
npm run package:macos
```

首次独立构建从 nodejs.org 下载固定版本的官方运行时，验证固定 SHA-256 后才解压；缓存保存在 `.ontheway/downloads/`。应用运行时不下载运行时或素材。

输出到被 Git 忽略的 `dist/`：

- `standalone/OnTheWay.app`
- `OnTheWay-0.1.0-macOS-arm64.dmg`：拖到 Applications 的安装镜像。
- `OnTheWay-0.1.0-macOS-arm64.zip`：同一 App 的压缩包。
- `SHA256SUMS` 和 `release-manifest.json`：安装包校验与构建信息。

`npm run build:macos` 仍生成原来的开发版 `.ontheway/OnTheWay.app`，不会被独立打包命令覆盖。没有新增资源皮肤包接口。

## 版本与源码身份

`package.json` 是 `version`（数字形式的 `major.minor.patch`）及 `buildNumber`（1–9999 的整数）的唯一来源。每次分发新构建时增加构建号。主 App 和伴随启动辅助程序的 `Info.plist` 与 `Contents/Resources/BuildInfo.json` 均使用相同值。

`BuildInfo.json` 和 `release-manifest.json` 同时记录源码提交及工作区是否有改动。发行打包拒绝尚未提交或未跟踪的源码变更，并检查验证阶段源码是否变化；忽略的本机产物不计入。无 Git 的源码归档将 `sourceCommit` 和 `sourceDirty` 记为 `null`；官方草稿和发行包应从干净的 Git 提交构建。开发构建允许有未提交改动，但会如实标记。

构建号、源码身份与签名/公证状态是不同信息。签名或装订票据会改变文件内容，之后必须重新归档和计算校验值。当前打包脚本将 `notarized` 记为 `false`，不上传 Apple，也不声称已完成公证。

## 路径与首次使用

独立版的 `Configuration.json` 只有部署类型和格式版本，不包含开发者绝对路径。原生主程序和伴随启动辅助程序都根据实际 App 位置查找资源。

连接文件与共享授权在当前用户的 `~/Library/Application Support/OnTheWay/runtime/` 下生成；偏好和自定义 Mode 仍使用现有本机存储位置。Codex、Claude 和 DeepSeek 的记录位置根据运行用户解析，不复制开发者的任务、令牌或授权。

内置服务只绑定 `127.0.0.1`，由系统分配空闲端口，再通过当前用户的连接文件交给主程序。未授权默认不读取任何 Agent，不开启 Agent 浮窗与伴随启动；确认授权后才初始化相应开关。

用户操作见 [安装与使用](guide.md)。

## 搬移验证

```sh
npm run test:standalone
```

验证脚本把 App 复制到带空格的新路径，在新的 HOME、空白授权和仅含系统工具的 PATH 中启动内置 Node 服务，检查：

- 运行时不链接 Homebrew 等非系统动态库；搬移后签名完整。
- 主 App 与辅助程序的版本和构建信息一致。
- 全部奶蛙图片及许可证存在。
- 首次启动生成权限为 0600 的连接文件；不在 App 内写入用户状态。
- 未授权拒绝任务事件；授权后可进入运行和等待状态；撤回后停止并清空。

原生回归测试另验证主程序与辅助程序共用的路径解析。以上不是在另一台全新 Mac 上的人工安装验收；其他 macOS 版本、Intel 架构和正式公证仍需分别验证。

## 正式签名与公证

取得 Developer ID Application 证书后，可通过构建环境变量 `ONTHEWAY_SIGN_IDENTITY` 指定证书名称。构建会按内置 Node、登录辅助程序、主 App 的顺序签名，启用 Hardened Runtime；仅 Node 获得 JIT entitlement。

证书名称不是私钥；不要把私钥、Apple 账号口令或公证凭据提交仓库。Apple 公证、票据装订和装订后的安装包校验需要在正式发布前完成。本脚本不会自动上传 Apple 或 GitHub，也不会自动公开仓库。
