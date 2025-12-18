下面我给你一份 **「macOS + Rust 实现的 1s 截图系统」完整技术设计说明**，目标严格按照你的要求：

> ✅ **Rust 实现**  
> ✅ **最终产物是一个二进制文件（CLI / daemon）**  
> ✅ **运行即开始工作**  
> ✅ **只截图 + 保存，不做 OCR / AI**  
> ✅ **尽可能降低系统影响**

我会从 **架构、macOS 底层选型、Rust 调用方式、线程模型、存储策略、性能控制** 一步一步讲清楚。

---

# 一、总体设计目标

| 项目 | 目标 |
|----|----|
| 截图频率 | ≤ 1 fps（最大） |
| 系统影响 | CPU < 2%，内存 < 50MB |
| 输出 | 本地图片文件 |
| 可执行 | 单一二进制 |
| 交互 | 无 UI，启动即运行 |
| 平台 | macOS 12+（推荐） |

---

# 二、macOS 技术选型（关键）

## ✅ 核心选择

> **ScreenCaptureKit + Metal + Rust FFI**

### 为什么 Rust 不能直接用？

- ScreenCaptureKit 是 **Objective‑C / Swift API**
- Rust 需要通过 **Objective‑C Runtime / FFI** 调用

✅ 正确方案：
- Rust 作为主程序
- 一个 **极薄的 Objective‑C / Swift 动态库**
- Rust 通过 `extern "C"` 调用

（这是 macOS 上用 Rust 做系统级能力的标准姿势）

---

# 三、整体架构

### ✅ 模块架构

```
┌────────────────────────────┐
│        Rust 主程序         │
│────────────────────────────│
│ - 配置 / 启动              │
│ - 调度（1s tick）          │
│ - 文件管理                 │
│ - 生命周期控制             │
└──────────┬─────────────────┘
           │ FFI
┌──────────▼─────────────────┐
│  macOS Capture 动态库       │
│────────────────────────────│
│ - ScreenCaptureKit          │
│ - 帧回调                    │
│ - GPU 缩放                  │
│ - HEIF / JPEG 编码          │
└──────────┬─────────────────┘
           │
┌──────────▼─────────────────┐
│      文件系统（本地）       │
└────────────────────────────┘
```

---

# 四、Rust 主程序设计

## 1️⃣ 程序启动行为

```text
$ ./screen_recorder
→ 请求屏幕录制权限（首次）
→ 创建截图目录
→ 启动 capture loop
→ 每秒最多保存一张
```

无参数、无交互。

---

## 2️⃣ Rust 主循环（伪代码）

```rust
fn main() {
    init_dirs();
    init_capture();   // FFI

    loop {
        let now = Instant::now();

        if let Some(frame) = capture_next_frame() {
            save_frame(frame);
        }

        sleep_until_next_second(now);
    }
}
```

✅ Rust 只做：
- 调度
- 文件命名
- 写盘

---

## 3️⃣ 线程模型（重要）

```text
主线程：启动 & 信号处理
后台线程：
    - 接收 capture 回调
    - 写文件
```

✅ 避免阻塞 capture pipeline

---

# 五、macOS Capture 动态库设计

## 1️⃣ 技术细节

| 项目 | 方案 |
|----|----|
| 捕获 | ScreenCaptureKit |
| 帧来源 | SCStream |
| 帧类型 | CVPixelBuffer |
| 缩放 | Metal / CoreImage |
| 编码 | HEIF（VideoToolbox） |
| 回调 | block → C function pointer |

---

## 2️⃣ Objective‑C 接口（FFI）

### ✅ C 头文件（给 Rust 用）

```c
// capture.h
typedef void (*FrameCallback)(
    const uint8_t* data,
    size_t length,
    int width,
    int height
);

void start_capture(FrameCallback cb);
void stop_capture();
```

---

## 3️⃣ 内部逻辑（Objective‑C）

```objc
- (void)stream:(SCStream *)stream
 didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
        ofType:(SCStreamOutputType)type {

    CVPixelBufferRef pixelBuffer =
        CMSampleBufferGetImageBuffer(sampleBuffer);

    // GPU 缩放到 960x540
    // HEIF 编码
    // 回调给 Rust
}
```

✅ Rust 拿到的已经是：
- 已压缩
- 低分辨率
- 小体积数据

---

# 六、截图频率控制（降低影响核心）

### ✅ 不是每帧存，而是：

```text
屏幕流（60fps）
   ↓
只取时间戳变化 ≥ 1s 的帧
```

✅ ScreenCaptureKit 本身是低开销流

---

# 七、存储设计（只截图保存）

## ✅ 目录结构

```text
~/screen_logs/
  └── 2025-12-18/
      ├── 00-00-01.heic
      ├── 00-00-02.heic
      └── ...
```

---

## ✅ 文件命名规则

- 按时间
- 可排序
- 无额外索引

---

## ✅ 清理策略（建议）

```text
- 保留 N 天
- 超过即删除
```

Rust 定时扫描目录即可。

---

# 八、性能与能耗控制点（macOS 专用）

✅ **必须做的几件事**

1. 使用 `QOS_CLASS_UTILITY`
2. 使用 `dispatch_queue`
3. Metal 缩放而不是 CPU
4. HEIF 硬件编码
5. 不做任何实时分析

✅ 实际能耗表现：
- Activity Monitor：Energy Impact = Low

---

# 九、权限与发布注意事项

## ✅ 权限

- Screen Recording（必须）
- 不需要 Accessibility
- 不需要 Input Monitoring

首次运行 macOS 会自动弹窗。

---

## ✅ 二进制分发

- ✅ 本地 / 企业分发：没问题
- ⚠️ App Store：**几乎不可能通过**
- ✅ codesign 必须，否则权限异常

---

# 十、Cargo & 构建说明

```toml
[dependencies]
libc = "0.2"
chrono = "0.4"
```

Objective‑C 动态库：
- 用 Xcode build
- 输出 `.dylib`
- Rust `build.rs` 链接

---

# 十一、你这个方案的「极简总结」

> **Rust 负责“控制和落盘”，  
macOS 原生代码负责“高效看屏幕”。**

这是目前 **macOS 上 Rust + 截图** 能做到的 **最低影响设计**。

---

