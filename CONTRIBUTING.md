<div align="center">

**简体中文** · [English](CONTRIBUTING.en.md)

</div>

# 参与 OnTheWay

欢迎通过 Issue 提交问题和建议，或通过 Pull Request 提交改进。请保持改动范围清晰，说明解决的问题、用户可见效果和验证方式。

## 开发与检查

本机开发需要 macOS、Xcode Command Line Tools 和 Node.js 26.8.1 或更新版本。无需安装 npm 依赖。

```sh
npm run check
npm test
npm run test:macos
npm run build:macos
```

`test:macos` 需要可交互的 macOS 桌面会话。GitHub Actions 检查服务逻辑、独立构建和搬移运行；这些检查不替代真实 Agent 的界面验收。完整打包方式见 [独立发行说明](docs/distribution.md)。

## 进度、授权和资源开销

- 未授权不得读取对应 Agent 的任务，也不得替用户开启伴随启动。
- 百分比是估算，不要用纯计时假装真实进度，也不要把结束状态当作成果验收通过。
- 保持并行任务的稳定排序，避免恢复显示时重放已结束任务。
- 隐藏或遮挡时减少动画和界面开销，同时保留实时任务读取和恢复能力。
- 新增行为应有回归测试；不要把真实对话、命令输出、访问令牌或个人目录提交仓库。

## 自定义 Mode

现有 JSON 配置可修改已支持绘制器的颜色、速度和间距，用户无需重编译即可使用。新增绘制器属于源码扩展，需要重新编译；本项目目前没有资源皮肤包接口。格式与示例见 [skins/README.md](skins/README.md)。

## 许可

提交代码前请确认你有权提供该贡献。除非另外明确声明，代码贡献按项目 Apache-2.0 许可提供；请保留已有署名和第三方声明。

奶蛙模型与动画素材有独立的非商业限制，不属于 Apache-2.0 范围。新增图片、模型或字体时，请附来源和许可，不能仅因代码开源而改变外部素材的许可。
