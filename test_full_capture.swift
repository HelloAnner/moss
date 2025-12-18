import Foundation
import ScreenCaptureKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// 一个完整测试 - 捕获一帧并保存
var done = false
var displayFound = false

print("=== 完整ScreenCaptureKit测试 ===")

// 第一步：获取屏幕
SCShareableContent.getShareableContentWithCompletionHandler({
    (content: SCShareableContent?, error: Error?) in
    if let error = error {
        print("❌ 获取内容失败: \(error)")
        done = true
        return
    }

    guard let content = content else {
        print("❌ 内容为空")
        done = true
        return
    }

    print("✅ 成功获取内容，屏幕数量: \(content.displays.count)")

    if content.displays.count == 0 {
        print("❌ 没有找到屏幕!")
        done = true
        return
    }

    displayFound = true
    let display = content.displays[0]
    print("✅ 找到屏幕: \(display.frame.size.width)x\(display.frame.size.height)")

    // 创建流配置
    let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
    let config = SCStreamConfiguration()
    config.width = 960
    config.height = 540
    config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
    config.queueDepth = 2

    // Handler for output
    class Handler: NSObject, SCStreamOutput {
        var frameCount = 0

        func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, ofType type: SCStreamOutputType) {
            frameCount += 1
            print("📸 接收到帧 #\(frameCount)")

            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                print("❌ 无法获取pixel buffer")
                return
            }

            // 简单保存测试
            CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            let context = CIContext()

            if let cgImage = context.createCGImage(ciImage, from: ciImage.extent) {
                // 保存到文件
                let home = NSHomeDirectory()
                let path = "\(home)/screen_logs/test_\(frameCount).jpg"
                let url = URL(fileURLWithPath: path)

                if let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
                    let props = [kCGImageDestinationLossyCompressionQuality: 0.7]
                    CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
                    CGImageDestinationFinalize(dest)
                    print("✅ 保存截图: \(path)")
                }
            }

            if frameCount >= 3 {
                // 3帧后停止
                stream.stopCapture {_ in
                    print("✅ 完成测试，共捕获 \(frameCount) 帧")
                    exit(0)
                }
            }
        }
    }

    let handler = Handler()

    do {
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addOutput(handler, type: .screen)

        print("🚀 开始捕获...")
        stream.startCapture { error in
            if let error = error {
                print("❌ 捕获失败: \(error)")
                exit(1)
            } else {
                print("✅ 捕获已启动")
            }
        }
    } catch {
        print("❌ 错误: \(error)")
        exit(1)
    }
}]

// 运行runloop等待结果
print("⏳ 等待测试结果...")
for i in 0...30 {
    if done { break }
    Thread.sleep(forTimeInterval: 0.1)
    RunLoop.current.run(mode: .default, before: Date())
}

if !displayFound {
    print("\n❌ 测试失败 - 没有找到屏幕\n")
    print("请检查:")
    print("1. 系统偏好设置 -> 隐私与安全性 -> 屏幕录制")
    print("2. 确保终端/app有屏幕录制权限")
    print("3. 可能需要重启终端或者重新授权")
    exit(1)
}

print("\n⚠️ 测试超时，检查后台进程状态")
exit(0)
