## 简介

使用 `freewind/blood` 的 `pkg/ui/web` 将一套保留式 `ui.App` 组件树编译为 **零导入（zero-import）WebAssembly**，并在浏览器里通过 WebGPU（支持自动回退 Canvas 2D）自绘渲染常用交互组件。

## 快速开始

### 环境要求

- Blood 编译器（`blood`）
- `clang`（支持 C23）与 `wasm-ld`（macOS 可通过 `brew install llvm lld` 安装）
- 任意静态 HTTP 服务器（如 `python3 -m http.server`）

### 运行

```bash
chmod +x build.sh
./build.sh
python3 -m http.server -d dist
```

打开终端输出的地址（默认 `http://localhost:8000`）即可体验。

## 注意事项

- 浏览器里的 `ui.web` 采用自绘像素 + 透明 HTML 无障碍镜像层方案，页面底部的「图形层」「文字层」「HTML 无障碍层 + ID」三个开关可以实时拆解观察每一层的工作方式。
- 单行输入框 `ui.kit.field` 通过真实 HTML `<input>` 承接浏览器选区、剪贴板和中文输入法，再将 UTF-16 选区转换为 UTF-8 编辑命令发回 Blood。
- WebGPU 不可用时，渲染器会自动回退到 Canvas 2D。
- 上游 `ui.web.Surface` 在 Wasm 端使用 `ui.OutlineText`（固定 `7pt` 近似字宽）测量文本，`build.sh` 在复制 `dist/render.js` 时会放宽单个 `TextRun` 的硬矩形裁剪，避免浏览器真实字体（如 `system-ui` / `ui-monospace`）略宽于估算值时出现切字；若本机未安装独立 `lld`，`build.sh` 也会自动复用 `rustup` 自带的 `wasm-ld`（LLD 22）并以 `--dev` 模式构建。
- Blood 目前处于早期 pre-alpha 阶段，仅适合体验与原型验证。

## 教程

1. **关键概念与架构**
   - 与 React 操作真实 DOM + Virtual DOM Diff 不同，`pkg/ui/web` 把布局、状态、动画和无障碍树全部编译进单一零导入 Wasm 模块。
   - 每帧调用 `step_surface` 后，Wasm 写出 128 字节 `FrameHeader` 和 12 个二进制平面（`quads`、`tris`、`icons`、`runs`、`glyphs`、`strokes`、`images`、`clips`、`text`、`controls`、`name_bytes`、`surfaces`）。
   - JS 宿主模块（`host.js` / `render.js` / `editor.js`）非常薄，无需 `npm` 或任何打包工具即可直接以原生 ES Module 运行。

2. **Demo 原理**
   - `Controls` 页展示 `button`（五种强调与禁用态）、`switch`、`checkbox`（三态循环）和带滑块动画的 `segments`。
   - `Inputs` 页展示 `field`（可输入中文、支持撤销重做）、`slider`、`progress_bar`、`meter`（随阈值变色）和 `kbd` 快捷键标签。
   - `Visual` 页展示 `card_titled` / `card_toned` 卡片、`motion.Odometer` 滚动数字、`spinner`（GPU 驱动旋转弧）以及 `v.canvas` 矢量绘制曲线。

3. **关键代码解读**
   - `app/package.blood`：通过 `.Git` 依赖固定到 `freewind/blood`，并声明导出符号 `open_surface`、`close_surface`、`step_surface`、`edit_surface`、`read_surface_*`。
   - `app/frame.blood`：将业务 `Model` 与 `ui.web.Surface<Msg>` 封装在 `HostState` 中，用 `std.hot.box_new` / `try_box_take` 暴露给 JS 宿主调用。
   - `app/view.blood`：纯 Elm/MVU 写法，`draw` 声明组件树与消息，`on` 处理状态变更并按需用 `cmds.after` 驱动 `Odometer` 定时动画帧。
   - `build.sh`：调用 `blood build --cdylib --target wasm32-unknown-unknown` 产出 `surface.wasm`，同时把包缓存中的 `pkg/ui/web/js/*` 与 `shaders.wgsl.inc` 复制到 `dist/`。
