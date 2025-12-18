/**
 * Screen Capture Bridge C 接口
 *
 * 为 Rust 提供 FFI 调用的 C 接口
 *
 * @author Anner
 * @since 1.0
 * Created on 2025-12-18
 */

#ifndef CAPTURE_BRIDGE_H
#define CAPTURE_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

/// 帧回调函数类型
/// @param data JPEG 图像数据指针
/// @param length 数据长度
/// @param width 图像宽度
/// @param height 图像高度
typedef void (*FrameCallback)(
    const uint8_t* data,
    size_t length,
    int width,
    int height
);

// 基础版本信息
#define CAPTURE_BRIDGE_VERSION "1.0.0"

/**
 * 启动屏幕捕获
 *
 * @param cb 帧回调函数，捕获到帧时会调用此函数
 * @param target_width 目标宽度（缩放）
 * @param target_height 目标高度（缩放）
 * @return 0 成功，非 0 失败
 */
int start_capture(FrameCallback cb, int target_width, int target_height);

/**
 * 停止屏幕捕获
 *
 * @return 0 成功，非 0 失败
 */
int stop_capture();

/**
 * 检查捕获是否正在运行
 *
 * @return 1 运行中，0 未运行
 */
int is_capture_running();

/**
 * 获取版本信息
 *
 * @return 版本字符串指针
 */
const char* get_version();

#endif // CAPTURE_BRIDGE_H