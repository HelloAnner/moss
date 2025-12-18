//! 配置管理模块
//!
//! 管理屏幕录制系统的配置参数
//!
//! - Author: Anner
//! - Created: 2025-12-18

use std::path::PathBuf;

/// 配置结构体
#[derive(Debug, Clone)]
pub struct Config {
    /// 截图输出目录
    pub output_dir: PathBuf,

    /// 截图分辨率宽度
    pub width: u32,

    /// 截图分辨率高度
    pub height: u32,

    /// 截图间隔（秒）
    pub interval_seconds: u64,

    /// 保留天数（自动清理）
    pub retention_days: i64,

    /// 是否启用自动清理
    pub auto_cleanup: bool,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            output_dir: PathBuf::from("~").join("screen_logs"),
            width: 2560,     // 升级到2K分辨率 - 清晰度大幅提升
            height: 1440,    // 2560x1440 (16:9影院级标准)
            interval_seconds: 5,  // 保持5秒间隔，零感知
            retention_days: 1,
            auto_cleanup: true,
        }
    }
}

impl Config {
    /// 创建默认配置
    pub fn new() -> Self {
        Self::default()
    }

    /// 设置输出目录
    pub fn output_dir(mut self, path: PathBuf) -> Self {
        self.output_dir = path;
        self
    }

    /// 设置分辨率
    pub fn resolution(mut self, width: u32, height: u32) -> Self {
        self.width = width;
        self.height = height;
        self
    }

    /// 设置间隔秒数
    pub fn interval(mut self, seconds: u64) -> Self {
        self.interval_seconds = seconds;
        self
    }

    /// 设置保留天数
    pub fn retention(mut self, days: i64) -> Self {
        self.retention_days = days;
        self
    }

    /// 启用/禁用自动清理
    pub fn auto_cleanup(mut self, enabled: bool) -> Self {
        self.auto_cleanup = enabled;
        self
    }

    /// 获取实际的输出目录（展开 ~）
    pub fn get_output_path(&self) -> PathBuf {
        let path_str = self.output_dir.to_string_lossy();
        if path_str.starts_with('~') {
            if let Ok(home) = std::env::var("HOME") {
                return PathBuf::from(home).join(&path_str[2..]);
            }
        }
        self.output_dir.clone()
    }

    /// 获取今天的子目录
    pub fn get_today_path(&self) -> PathBuf {
        use chrono::Datelike;
        let today = chrono::Local::now().format("%Y-%m-%d").to_string();
        self.get_output_path().join(today)
    }
}