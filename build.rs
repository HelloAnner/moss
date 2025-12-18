//! 构建脚本
//!
//! 编译 macOS 动态库并链接到 Rust 程序
//!
//! - Author: Anner
//! - Created: 2025-12-18

use std::env;
use std::fs;
use std::path::Path;
use std::process::Command;

fn main() {
    println!("cargo:rerun-if-changed=capture-bridge/sources/CaptureBridge.m");
    println!("cargo:rerun-if-changed=capture-bridge/capture.h");
    println!("cargo:rerun-if-changed=build.rs");

    // 只在 macOS 上构建
    if env::var("CARGO_CFG_TARGET_OS").unwrap_or_default() != "macos" {
        println!("cargo:warning=This library is only available on macOS");
        return;
    }

    // 动态库在项目根目录
    let bridge_dir = Path::new("capture-bridge");
    let lib_name = "libcapture_bridge.dylib";
    let source_lib = bridge_dir.join(lib_name);

    // 检查源动态库是否存在
    if !source_lib.exists() {
        // 尝试重新编译
        println!("动态库不存在，尝试编译...");
        let build_script = bridge_dir.join("build.sh");

        if build_script.exists() {
            let status = Command::new("bash")
                .arg(build_script.to_str().unwrap())
                .status();

            if status.is_err() || !status.unwrap().success() {
                panic!("编译动态库失败");
            }
        } else {
            panic!("找不到动态库: {} 且构建脚本不存在", source_lib.display());
        }
    }

    // 确保动态库存在
    if !source_lib.exists() {
        panic!("动态库编译后仍不存在: {}", source_lib.display());
    }

    // 获取当前构建输出目录
    let out_dir_str = env::var("OUT_DIR").unwrap();
    println!("cargo:warning=输出目录: {}", out_dir_str);

    // 复制动态库到当前构建目录（确保链接器能找到）
    let out_dir = Path::new(&out_dir_str);
    let target_lib = out_dir.join(lib_name);

    if let Err(e) = fs::copy(&source_lib, &target_lib) {
        println!("cargo:warning=复制动态库失败: {}", e);
    } else {
        println!("cargo:warning=动态库已复制到: {}", target_lib.display());
    }

    // 告诉 Cargo 如何链接
    println!("cargo:rustc-link-search=native={}", out_dir.display());
    println!("cargo:rustc-link-lib=dylib=capture_bridge");

    // 也尝试链接到项目目录（作为备选）
    println!("cargo:rustc-link-search=native={}", bridge_dir.display());

    // 检查 macOS 版本
    if let Ok(version_output) = Command::new("sw_vers").arg("-productVersion").output() {
        if let Ok(version_str) = String::from_utf8(version_output.stdout) {
            let version = version_str.trim();
            println!("cargo:warning=当前 macOS 版本: {}", version);

            if let Some(major) = version.split('.').next().and_then(|s| s.parse::<u32>().ok()) {
                if major < 12 {
                    println!("cargo:warning=警告: ScreenCaptureKit 需要 macOS 12+");
                } else if major == 12 {
                    // macOS 12.3+ required for SCStream
                    println!("cargo:warning=注意: ScreenCaptureKit 需要 macOS 12.3+");
                }
            }
        }
    }
}