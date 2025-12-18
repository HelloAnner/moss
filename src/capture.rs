//! FFI 捕获模块 - 完整实现
//!
//! - Author: Anner
//! - Created: 2025-12-18

use std::ffi::{c_uchar, c_int};
use std::sync::{Arc, Mutex, Condvar};
use std::time::Duration;

/// 帧数据 - 包含JPEG图像和尺寸信息
#[derive(Debug, Clone)]
pub struct FrameData {
    pub data: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

/// 捕获管理器 - 使用Condvar进行线程同步
pub struct CaptureManager {
    receiver: Arc<(Mutex<Option<FrameData>>, Condvar)>,
    is_running: bool,
}

/// 全局接收器 - 用于FFI回调访问
static mut GLOBAL_RECEIVER: Option<Arc<(Mutex<Option<FrameData>>, Condvar)>> = None;

// FFI 声明
#[link(name = "capture_bridge", kind = "dylib")]
extern "C" {
    fn start_capture(cb: extern "C" fn(*const c_uchar, usize, c_int, c_int), width: c_int, height: c_int) -> c_int;
    fn stop_capture() -> c_int;
    fn is_capture_running() -> c_int;
    fn get_version() -> *const i8;
}

/// 回调函数 - 从Objective-C接收帧数据并通知等待者
extern "C" fn frame_callback(data: *const c_uchar, length: usize, width: c_int, height: c_int) {
    unsafe {
        // 检查是否有活跃的接收器
        if let Some(ref receiver) = GLOBAL_RECEIVER {
            // 检查数据是否有效
            if data.is_null() || length == 0 {
                return;
            }

            // 安全地拷贝数据到Rust堆
            let mut frame_data = Vec::with_capacity(length);
            std::ptr::copy_nonoverlapping(data, frame_data.as_mut_ptr(), length);
            frame_data.set_len(length);

            let frame = FrameData {
                data: frame_data,
                width: width as u32,
                height: height as u32,
            };

            // 更新队列并通知等待者
            let (mutex, condvar) = &**receiver;
            if let Ok(mut guard) = mutex.lock() {
                *guard = Some(frame);
                condvar.notify_one();
            }
        }
    }
}

impl CaptureManager {
    pub fn new() -> Self {
        Self {
            receiver: Arc::new((Mutex::new(None), Condvar::new())),
            is_running: false,
        }
    }

    /// 启动捕获 - 注册回调并启动屏幕捕获
    pub fn start(&mut self, width: u32, height: u32) -> Result<(), String> {
        if self.is_running {
            return Ok(());
        }

        // 保存全局引用供回调使用
        unsafe {
            GLOBAL_RECEIVER = Some(self.receiver.clone());
        }

        // 调用Objective-C启动捕获
        let result = unsafe {
            start_capture(frame_callback, width as c_int, height as c_int)
        };

        if result == 0 {
            self.is_running = true;
            Ok(())
        } else {
            Err(format!("启动失败，错误码: {}. 这通常表示需要屏幕录制权限。", result))
        }
    }

    /// 获取下一帧 - 使用Condvar等待直到有新帧或超时
    pub fn get_next_frame(&self, timeout: Duration) -> Result<Option<FrameData>, String> {
        if !self.is_running {
            return Ok(None);
        }

        let (mutex, condvar) = &*self.receiver;

        // 获取锁并检查是否有缓存的帧
        {
            let mut guard = mutex.lock().map_err(|e| format!("锁获取失败: {}", e))?;
            if let Some(frame) = guard.take() {
                return Ok(Some(frame));
            }
        }

        // 使用Condvar等待新帧
        let guard = match condvar.wait_timeout(
            mutex.lock().map_err(|e| format!("锁获取失败: {}", e))?,
            timeout
        ) {
            Ok((mut guard, timeout_result)) => {
                if timeout_result.timed_out() {
                    return Ok(None);
                }
                // 从超时检查中恢复锁状态
                if guard.is_some() {
                    return Ok(guard.take());
                }
                guard
            }
            Err(e) => return Err(format!("等待失败: {}", e)),
        };

        // 二次检查 - 通常不会执行到这里
        if let Some(frame) = guard.clone() {
            return Ok(Some(frame));
        }

        Ok(None)
    }

    /// 停止捕获 - 释放资源
    pub fn stop(&mut self) -> Result<(), String> {
        if !self.is_running {
            return Ok(());
        }

        let result = unsafe { stop_capture() };

        if result == 0 {
            self.is_running = false;
            unsafe { GLOBAL_RECEIVER = None; }

            // 清空队列
            let (mutex, _) = &*self.receiver;
            if let Ok(mut guard) = mutex.lock() {
                *guard = None;
            }

            Ok(())
        } else {
            Err(format!("停止失败: {}", result))
        }
    }

    /// 检查运行状态
    pub fn is_running(&self) -> bool {
        if !self.is_running {
            return false;
        }
        unsafe { is_capture_running() == 1 }
    }

    /// 获取桥接库版本
    pub fn get_bridge_version() -> String {
        unsafe {
            let ptr = get_version();
            if ptr.is_null() {
                return "unknown".to_string();
            }
            let c_str = std::ffi::CStr::from_ptr(ptr);
            c_str.to_string_lossy().to_string()
        }
    }

    /// 等待启动 - 确保捕获系统真正启动
    pub fn wait_for_start(&self, timeout: Duration) -> Result<(), String> {
        let start = std::time::Instant::now();
        while start.elapsed() < timeout {
            if self.is_running() {
                return Ok(());
            }
            std::thread::sleep(Duration::from_millis(100));
        }
        Err("启动超时".to_string())
    }
}

impl Default for CaptureManager {
    fn default() -> Self {
        Self::new()
    }
}

/// 自动清理 - 确保停止捕获
impl Drop for CaptureManager {
    fn drop(&mut self) {
        if self.is_running {
            let _ = self.stop();
        }
    }
}