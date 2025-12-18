//! Screen Recorder Library
//!
//! 提供 1s 截图系统的核心功能
//!
//! - Author: Anner
//! - Created: 2025-12-18

pub mod capture;
pub mod storage;
pub mod config;

pub use capture::CaptureManager;
pub use storage::StorageManager;
pub use config::Config;