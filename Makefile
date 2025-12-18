# Screen Recorder 构建和运行脚本 - v1.4 (2K高清版)
# 使用: make build 或 make start

# 项目配置
BIN_NAME = screen_recorder
LIB_NAME = libcapture_bridge.dylib
TARGET_DIR = target/release
SCREEN_LOGS = $(HOME)/screen_logs

.PHONY: all build start status clean fresh check-deps help

# 默认目标 - 完整构建并运行
all: build start

# 环境检查
check-deps:
	@echo "=== 环境检查 ==="
	@# 检查 macOS 版本
	@$(eval MACOS_VERSION := $(shell sw_vers -productVersion 2>/dev/null || echo "unknown"))
	@echo "macOS 版本: $(MACOS_VERSION)"
	@# 检查命令行工具
	@command -v clang >/dev/null 2>&1 || { echo "❌ 错误: 未找到 clang (安装 Xcode Command Line Tools)"; exit 1; }
	@command -v cargo >/dev/null 2>&1 || { echo "❌ 错误: 未找到 cargo (安装 Rust)"; exit 1; }
	@# 检查 ScreenCaptureKit 可用性 (macOS 12.3+)
	@sw_vers -productVersion | grep -E "^1[2-9]\." >/dev/null || (echo "⚠️  警告: ScreenCaptureKit 需要 macOS 12.3+"; echo "当前版本可能无法正常工作")
	@echo "✅ 环境检查通过"

# 完整构建
build: check-deps
	@echo "=== 开始完整构建 ==="
	@echo "1. 编译 Objective-C 动态库..."
	@cd capture-bridge && \
		clang -dynamiclib -fPIC -O2 -mmacosx-version-min=12.0 \
		-install_name @rpath/$(LIB_NAME) \
		-framework Foundation -framework ScreenCaptureKit -framework CoreGraphics \
		-framework CoreVideo -framework CoreMedia -framework ImageIO \
		-framework CoreServices -framework CoreImage \
		sources/CaptureBridge.m -o $(LIB_NAME) 2>&1 | grep -v "warning: 'SC" || true
	@echo "✅ 动态库编译完成"

	@echo "2. 复制动态库到目标目录..."
	@mkdir -p $(TARGET_DIR)
	@cp capture-bridge/$(LIB_NAME) $(TARGET_DIR)/
	@echo "✅ 动态库复制完成"

	@echo "3. 编译 Rust 主程序..."
	@cargo build --release --quiet 2>&1 | grep -v "warning:" || true
	@echo "✅ 编译完成"

	@echo ""
	@echo "=== 构建成功 ==="
	@ls -lh $(TARGET_DIR)/$(BIN_NAME) $(TARGET_DIR)/$(LIB_NAME)
	@echo ""
	@echo "版本信息:"
	@strings $(TARGET_DIR)/$(LIB_NAME) 2>/dev/null | grep -E "^[0-9]+\.[0-9]+\.[0-9]+$$" | head -1 | xargs -I {} echo "  动态库版本: {}"
	@echo "  Rust程序版本: v1.4 (2K)"

# 运行程序
start: build
	@echo "=== 启动程序 ==="
	@if [ ! -f "$(TARGET_DIR)/$(BIN_NAME)" ]; then \
		echo "❌ 错误: 程序未正确编译"; \
		exit 1; \
	fi
	@echo "输出目录: $(SCREEN_LOGS)"
	@mkdir -p $(SCREEN_LOGS)
	@# 先停止可能存在的旧进程
	@echo "清理旧进程..."
	@pkill -f $(BIN_NAME) 2>/dev/null || true
	@sleep 1
	@echo "设置动态库路径并启动..."
	@cd $(TARGET_DIR) && nohup sh -c 'DYLD_LIBRARY_PATH=. ./$$(basename $(BIN_NAME))' > /dev/null 2>&1 &
	@sleep 2
	@if pgrep -f "$(BIN_NAME)" >/dev/null; then \
		echo "✅ 程序已启动 (PID: $$(pgrep -f $(BIN_NAME)))"; \
		echo ""; \
		echo "监控运行情况: make status"; \
		echo "停止程序: make stop"; \
	else \
		echo "❌ 启动失败，请检查权限"; \
		echo "请确保在『系统设置』→『隐私与安全性』→『屏幕录制』中授权"; \
		exit 1; \
	fi

# 停止程序
stop:
	@echo "=== 停止程序 ==="
	@pkill -f $(BIN_NAME) 2>/dev/null && echo "✅ 程序已停止" || echo "ℹ️ 程序未运行"

# 状态统计
status:
	@echo "=== 运行状态 ==="
	@if pgrep -f "$(BIN_NAME)" > /dev/null; then \
		echo "✅ 程序运行中 (PID: $$(pgrep -f $(BIN_NAME)))"; \
	else \
		echo "❌ 程序未运行"; \
	fi
	@echo ""
	@echo "=== 截图统计 ==="
	@if [ -d "$(SCREEN_LOGS)" ]; then \
		echo "总截图数: $$(find $(SCREEN_LOGS) -name "*.jpg" 2>/dev/null | wc -l)"; \
		echo "磁盘占用: $$(du -sh $(SCREEN_LOGS) 2>/dev/null | cut -f1)"; \
		echo "最后文件: $$(find $(SCREEN_LOGS) -name "*.jpg" -type f -exec ls -lt {} + 2>/dev/null | head -1 | awk '{print $$9, $$6, $$7, $$8}')"; \
	else \
		echo "截图目录不存在: $(SCREEN_LOGS)"; \
	fi
	@echo ""
	@echo "=== 错误日志 (仅包含错误) ==="
	@if [ -f "run.log" ]; then \
		tail -10 run.log 2>/dev/null || echo "无错误记录"; \
	else \
		echo "无日志文件 (正常运行中)"; \
	fi

# 清理
clean:
	@echo "=== 清理构建文件 ==="
	@cargo clean
	@rm -f run.log
	@rm -f $(TARGET_DIR)/$(LIB_NAME) 2>/dev/null || true
	@echo "✅ 清理完成"

# 清理所有文件（包括截图）
nuke: clean
	@echo "=== 深度清理 ==="
	@rm -rf $(SCREEN_LOGS) 2>/dev/null || true
	@echo "✅ 截图目录已清理"

# 重新构建并运行
fresh: clean start

# 快速测试（只编译并运行30秒）
quick-test: check-deps
	@echo "=== 快速测试模式 ==="
	@make build 2>&1 | tail -5
	@echo ""
	@echo "运行30秒测试..."
	@rm -f run.log
	@cd $(TARGET_DIR) && nohup sh -c 'DYLD_LIBRARY_PATH=. ./$$(basename $(BIN_NAME))' >/dev/null 2>&1 &
	@sleep 30
	@pkill -f $(BIN_NAME) 2>/dev/null
	@echo "测试完成。截图文件:"
	@ls -lh $(SCREEN_LOGS)/2025-12-18/*.jpg 2>/dev/null | tail -5 || echo "暂无截图"
	@echo ""
	@echo "错误日志:"
	@cat run.log 2>/dev/null || echo "无错误"

# 帮助信息
help:
	@echo "╔═══════════════════════════════════════════════════════════╗"
	@echo "║  Screen Recorder v1.4 - 2K高清截图系统                   ║"
	@echo "╚═══════════════════════════════════════════════════════════╝"
	@echo ""
	@echo "🔍 基础命令:"
	@echo "  make build      - 完整编译 (环境检查 + 动态库 + Rust)"
	@echo "  make start      - 编译并启动 (自动管理进程)"
	@echo "  make stop       - 停止运行中的程序"
	@echo "  make status     - 查看运行状态和截图统计"
	@echo "  make clean      - 清理构建缓存"
	@echo "  make fresh      - 完全重装并运行"
	@echo ""
	@echo "⚡ 高级命令:"
	@echo "  make quick-test - 快速测试 (运行30秒)"
	@echo "  make nuke       - 深度清理 (删除所有截图和构建)"
	@echo "  make check-deps - 只检查环境"
	@echo ""
	@echo "📊 系统规格:"
	@echo "  • 分辨率: 2560x1440 (2K高清)"
	@echo "  • 间隔: 5秒/张"
	@echo "  • 格式: JPEG (自动压缩)"
	@echo "  • 存储: ~/screen_logs/YYYY-MM-DD/"
	@echo "  • 文件名: YYYY-MM-DD-HH-MM-SS.jpg"
	@echo ""
	@echo "📋 日志说明:"
	@echo "  • 运行日志只在错误时记录"
	@echo "  • make status 查看错误信息"
	@echo "  • 截图成功无日志"
	@echo ""
	@echo "🔧 环境要求:"
	@echo "  • macOS 12.3+ (ScreenCaptureKit)"
	@echo "  • Xcode Command Line Tools"
	@echo "  • Rust (cargo)"
	@echo ""
	@echo "🛠️  故障排查:"
	@echo "  • 权限问题: 系统设置 → 隐私与安全 → 屏幕录制"
	@echo "  • 启动失败: make check-deps 检查环境"
	@echo "  • 无截图: make status 查看错误日志"

