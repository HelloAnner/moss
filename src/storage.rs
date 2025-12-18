//! 存储管理模块
//!
//! 处理截图文件的存储、命名和清理
//!
//! - Author: Anner
//! - Created: 2025-12-18

use std::fs;
use std::io::Write;
use std::path::PathBuf;
use chrono::{DateTime, Local, Duration, NaiveDate};
use super::config::Config;

/// 存储管理器
pub struct StorageManager {
    config: Config,
}

impl StorageManager {
    /// 创建存储管理器
    pub fn new(config: Config) -> Self {
        Self { config }
    }

    /// 初始化存储目录
    pub fn init(&self) -> Result<(), String> {
        let output_path = self.config.get_output_path();
        let today_path = self.config.get_today_path();

        // 创建输出目录
        fs::create_dir_all(&output_path)
            .map_err(|e| format!("无法创建输出目录: {}", e))?;

        // 创建今天目录
        fs::create_dir_all(&today_path)
            .map_err(|e| format!("无法创建今天目录: {}", e))?;

        Ok(())
    }

    /// 保存截图数据
    pub fn save_screenshot(&self, data: &[u8]) -> Result<PathBuf, String> {
        use chrono::{Datelike, Timelike};

        let timestamp = Local::now();
        // 格式: 2025-12-18-18-44-01.jpg (精确到秒)
        let filename = format!(
            "{}-{:02}-{:02}-{:02}-{:02}-{:02}.jpg",
            timestamp.year(),
            timestamp.month(),
            timestamp.day(),
            timestamp.hour(),
            timestamp.minute(),
            timestamp.second()
        );

        let today_path = self.config.get_today_path();
        let file_path = today_path.join(&filename);

        let mut file = fs::File::create(&file_path)
            .map_err(|e| format!("无法创建文件: {}", e))?;

        file.write_all(data)
            .map_err(|e| format!("无法写入文件: {}", e))?;

        Ok(file_path)
    }

    /// 自动清理旧文件
    pub fn cleanup(&self) -> Result<(), String> {
        if !self.config.auto_cleanup {
            return Ok(());
        }

        let output_path = self.config.get_output_path();
        if !output_path.exists() {
            return Ok(());
        }

        let now = Local::now();
        let cutoff_date = now - Duration::days(self.config.retention_days);

        // 遍历所有日期目录
        for entry in fs::read_dir(&output_path)
            .map_err(|e| format!("无法读取目录: {}", e))?
        {
            let entry = entry.map_err(|e| format!("无法读取目录项: {}", e))?;
            let path = entry.path();

            if !path.is_dir() {
                continue;
            }

            // 获取目录名（日期）
            let dir_name = path.file_name()
                .and_then(|n| n.to_str())
                .unwrap_or("");

            // 解析日期
            if let Ok(dir_date) = NaiveDate::parse_from_str(dir_name, "%Y-%m-%d") {
                let dir_datetime = dir_date.and_hms_opt(0, 0, 0).unwrap();
                let dir_chrono = DateTime::<Local>::from_naive_utc_and_offset(
                    dir_datetime, Local::now().offset().clone()
                );

                // 如果目录日期早于保留期限，删除
                if dir_chrono < cutoff_date {
                    fs::remove_dir_all(&path)
                        .map_err(|e| format!("无法删除旧目录 {}: {}", dir_name, e))?;
                }
            }
        }

        Ok(())
    }

    /// 获取今天的截图数量
    pub fn get_today_screenshot_count(&self) -> Result<usize, String> {
        let today_path = self.config.get_today_path();

        if !today_path.exists() {
            return Ok(0);
        }

        let count = fs::read_dir(&today_path)
            .map_err(|e| format!("无法读取今天目录: {}", e))?
            .filter_map(|entry| entry.ok())
            .filter(|entry| {
                let path = entry.path();
                path.is_file() && path.extension().map_or(false, |ext| ext == "jpg" || ext == "jpeg")
            })
            .count();

        Ok(count)
    }
}