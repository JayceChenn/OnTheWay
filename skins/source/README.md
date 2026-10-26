# 奶蛙三维动画源文件

原模型来源于 gyz6666/naiwa-static-model。本目录的改编模型适用 `LICENSE-Naiwa.md` 中的上游非商业限制，不属于项目 Apache-2.0 代码许可范围；公开发行前需确认改编素材的再分发及角色权利范围。

`naiwa-run.blend` 是从用户提供的 `naiwa-refined.blend` 制作的动画工作副本。

- 角色、眼睛、颜色和原始扶肚造型来自输入模型。
- 原模型手臂与肚皮接触表面焊接在一起；跑步工作网格分离手臂、修补躯干并增加肩、肘、髋、膝绑定。
- `Naiwa original idle` 保留完整原始网格，用于扶肚静帧，跑步时隐藏。
- `Naiwa motion rig` 包含 1–24 帧跑步动作，30 fps、0.8 秒循环。相机、灯光及透明背景随文件保存。
- 应用仅打包 `../assets/milkfrog/` 的 24 张跑步 PNG 和 1 张静帧，不加载 `.blend`。

从原始静态模型重建：

```sh
blender -b --python-exit-code 1 --python skins/tools/render_milkfrog.py -- \
  --source '/path/to/naiwa-refined.blend' \
  --output skins/assets/milkfrog \
  --blend-output skins/source/naiwa-run.blend
```

`--preview` 只渲染静帧和四个跑步姿态，方便先检查权重与画面；不会保存动画源文件。脚本在 Blender 5.2.2 上制作与验证，使用 Blender 自带的 Python、NumPy 和 Cycles。原始输入文件不被覆盖。

修改已保存的动画可以直接在 Blender 中调整骨骼关键帧，再以同样尺寸、相机和文件名导出。运行时要求 256×256 RGBA PNG，保持所有帧使用同一画框；不得逐帧裁切，否则会产生位置抖动。`idle.png` 为站姿，`run-00.png` 至 `run-23.png` 为循环动画。

界面播放接口在 `../native/MilkFrogSpriteSkin.swift`，使用共享的不可变图片与 Core Animation 离散关键帧。需要新的角色绘制器时，可沿用这个离线素材流程，通过 `ProgressSkinRenderers.factories` 注册新的 renderer。
