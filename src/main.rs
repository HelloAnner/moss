//! Screen Recorder 主程序 - 极简版
//! - Author: Anner

use std::fs::OpenOptions;
use std::io::Write;
use std::path::PathBuf;
use std::process;
use std::thread;
use std::time::{Duration, Instant};

use screen_recorder::{CaptureManager, Config, StorageManager};

struct Logger {
    log_file: Option<std::fs::File>,
}

impl Logger {
    fn new() -> Self {
        let log_file = OpenOptions::new()
            .create(true)
            .append(true)
            .open("run.log")
            .ok();
        Self { log_file }
    }

    fn format_line(&self, level: &str, msg: &str) -> String {
        let timestamp = chrono::Local::now().format("%Y-%m-%d %H:%M:%S").to_string();
        format!("[{}] [{}] {}", timestamp, level, msg)
    }

    fn write(&mut self, level: &str, msg: &str) {
        let line = self.format_line(level, msg);
        
        match level {
            "ERROR" => eprintln!("❌ {}", msg),
            "WARN" => println!("⚠️  {}", msg),
            "INFO" => println!("{}", msg),
            _ => {}
        }

        if let Some(file) = &mut self.log_file {
            let _ = writeln!(file, "{}", line);
            let _ = file.flush();
        }
    }

    fn info(&mut self, msg: &str) { self.write("INFO", msg); }
    fn warn(&mut self, msg: &str) { self.write("WARN", msg); }
    fn error(&mut self, msg: &str) { self.write("ERROR", msg); }
}

fn main() {
    let mut logger = Logger::new();

    logger.info("=== Screen Recorder v1.3 ===");
    logger.info("配置: 2560x1440 (2K), 5秒截图");

    let output_dir = if let Ok(home) = std::env::var("HOME") {
        PathBuf::from(home).join("screen_logs")
    } else {
        PathBuf::from("screen_logs")
    };

    let config = Config::new()
        .output_dir(output_dir)
        .resolution(2560, 1440)  // 2K分辨率升级
        .interval(5)
        .retention(1)
        .auto_cleanup(true);

    let storage = StorageManager::new(config.clone());
    match storage.init() {
        Ok(_) => logger.info("存储目录初始化成功"),
        Err(e) => {
            logger.error(&format!("存储初始化失败: {}", e));
            process::exit(1);
        }
    }

    if let Err(e) = storage.cleanup() {
        logger.warn(&format!("初始清理失败: {}", e));
    }

    let mut capture = CaptureManager::new();

    logger.info("正在启动捕获...");
    match capture.start(config.width, config.height) {
        Ok(()) => {
            logger.info("✅ 捕获启动成功");
        }
        Err(e) => {
            logger.error(&format!("启动失败: {}", e));
            logger.error("请检查系统设置 -> 隐私与安全 -> 屏幕录制");
            process::exit(1);
        }
    }

    logger.info("程序运行中，每5秒截图一次");
    logger.info("");

    let mut frame_count: u64 = 0;
    let start_time = Instant::now();

    loop {
        let cycle_start = Instant::now();

        match capture.get_next_frame(Duration::from_millis(10000)) {
            Ok(Some(frame)) => {
                // 只保存截图，不记录到日志
                frame_count += 1;

                match storage.save_screenshot(&frame.data) {
                    Ok(_) => {
                        // 成功无日志记录
                    }
                    Err(e) => {
                        logger.error(&format!("保存截图失败: {}", e));
                    }
                }
            }
            Ok(None) => {
                thread::sleep(Duration::from_millis(100));
            }
            Err(e) => {
                // 只在错误时记录日志
                logger.error(&format!("捕获错误: {}", e));
                break;
            }
        }

        let elapsed = cycle_start.elapsed();
        if elapsed < Duration::from_secs(5) {
            thread::sleep(Duration::from_secs(5) - elapsed);
        }
    }

    logger.info("程序退出");
    let _ = capture.stop();
}
