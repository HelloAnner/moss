/**
 * Screen Capture Bridge - iOS 15/17.0+ 版本修正
 */

#import <Foundation/Foundation.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <CoreImage/CoreImage.h>

#import "../capture.h"

static FrameCallback g_frame_callback = NULL;
static BOOL g_is_running = NO;
static SCStream* g_stream = nil;
static dispatch_queue_t g_capture_queue = nil;
static int g_target_width = 2560;   // 2K分辨率升级
static int g_target_height = 1440;  // 2560x1440

// Handler for screen output (implements SCStreamOutput protocol)
@interface SafeCaptureHandler : NSObject <SCStreamOutput>
@end

@implementation SafeCaptureHandler

- (void)stream:(SCStream *)stream
didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
        ofType:(SCStreamOutputType)type {

    static int frameCounter = 0;
    frameCounter++;

    if (!g_frame_callback || !g_is_running) {
        return;
    }

    @try {
        CVPixelBufferRef pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
        if (!pixelBuffer) return;

        CVPixelBufferLockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
        CIImage* ciImage = [CIImage imageWithCVPixelBuffer:pixelBuffer];
        CIContext* ciContext = [CIContext contextWithOptions:nil];
        CGImageRef cgImage = [ciContext createCGImage:ciImage fromRect:ciImage.extent];

        if (!cgImage) {
            CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
            return;
        }

        CFMutableDataRef jpegData = CFDataCreateMutable(kCFAllocatorDefault, 0);
        CGImageDestinationRef dest = CGImageDestinationCreateWithData(
            jpegData, (__bridge CFStringRef)@"public.jpeg", 1, NULL
        );

        if (dest) {
            CGFloat quality = 0.65;
            CFNumberRef qnum = CFNumberCreate(NULL, kCFNumberFloatType, &quality);
            const void* keys[1] = { kCGImageDestinationLossyCompressionQuality };
            const void* values[1] = { qnum };
            CFDictionaryRef props = CFDictionaryCreate(NULL, keys, values, 1,
                &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);

            CGImageDestinationAddImage(dest, cgImage, props);
            CGImageDestinationFinalize(dest);

            if (CFDataGetLength(jpegData) > 0) {
                @try {
                    g_frame_callback(CFDataGetBytePtr(jpegData), CFDataGetLength(jpegData),
                                   g_target_width, g_target_height);

                    if (frameCounter % 10 == 0) {
                        NSLog(@"[CAPTURE] Frame #%d: %ld bytes", frameCounter, CFDataGetLength(jpegData));
                    }
                } @catch (NSException *e) {
                    NSLog(@"[ERROR] callback exception: %@", e);
                }
            }

            if (props) CFRelease(props);
            if (qnum) CFRelease(qnum);
            CFRelease(dest);
        }

        if (cgImage) CGImageRelease(cgImage);
        if (jpegData) CFRelease(jpegData);
        CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);

    } @catch (NSException *exception) {
        NSLog(@"[ERROR] stream output exception: %@", exception);
    }
}

@end

// Stream delegate for events
@interface StreamDelegate : NSObject <SCStreamDelegate>
- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error;
@end

@implementation StreamDelegate

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    if (error) {
        NSLog(@"[STREAM] Stopped with error: %@", error);
    } else {
        NSLog(@"[STREAM] Stopped normally");
    }
}

@end

static SafeCaptureHandler* g_handler = nil;
static StreamDelegate* g_delegate = nil;

const char* get_version() {
    return "1.3.5";
}

int is_capture_running() {
    return g_is_running ? 1 : 0;
}

int start_capture(FrameCallback cb, int width, int height) {
    if (!cb) {
        NSLog(@"[ERROR] callback is NULL");
        return 1;
    }
    if (g_is_running) {
        NSLog(@"[INFO] already running");
        return 0;
    }

    @try {
        NSLog(@"[INFO] Starting capture: %dx%d", width, height);
        g_frame_callback = cb;
        g_target_width = width;
        g_target_height = height;

        if (!g_capture_queue) {
            g_capture_queue = dispatch_queue_create("com.screen_recorder.capture", DISPATCH_QUEUE_SERIAL);
        }

        // Step 1: Get display info
        __block BOOL gotDisplay = NO;
        __block SCDisplay* mainDisplay = nil;
        dispatch_semaphore_t sema = dispatch_semaphore_create(0);

        [SCShareableContent getShareableContentWithCompletionHandler:^(SCShareableContent *content, NSError *error) {
            if (content && content.displays.count > 0) {
                gotDisplay = YES;
                mainDisplay = content.displays[0];
                NSLog(@"[INFO] Found display: %dx%d (target: 2560x1440)",
                      (int)mainDisplay.frame.size.width, (int)mainDisplay.frame.size.height);
            }
            dispatch_semaphore_signal(sema);
        }];

        dispatch_semaphore_wait(sema, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC));

        if (!gotDisplay || !mainDisplay) {
            NSLog(@"[ERROR] No display found");
            return 2;
        }

        // Step 2: Create filter & config
        @try {
            NSLog(@"[DEBUG] creating filter...");
            SCContentFilter* filter = [[SCContentFilter alloc]
                initWithDisplay:mainDisplay excludingApplications:@[] exceptingWindows:@[]];

            NSLog(@"[DEBUG] creating config...");
            SCStreamConfiguration* config = [[SCStreamConfiguration alloc] init];
            [config setWidth:width];
            [config setHeight:height];
            config.minimumFrameInterval = CMTimeMake(1, 1);
            config.queueDepth = 2;

            // Step 3: Create handlers
            if (!g_handler) {
                g_handler = [[SafeCaptureHandler alloc] init];
            }
            if (!g_delegate) {
                g_delegate = [[StreamDelegate alloc] init];
            }

            // Step 4: Create stream
            NSLog(@"[DEBUG] creating stream...");
            g_stream = [[SCStream alloc] initWithFilter:filter configuration:config delegate:g_delegate];

            // Step 5: Add output - CORRECT API for macOS 13/14/15
            NSLog(@"[DEBUG] adding stream output...");
            NSError* addError = nil;

            // 正确的方法签名对于macOS 13+:
            // - (BOOL)addStreamOutput:(id<SCStreamOutput>)output
            //                   type:(SCStreamOutputType)type
            //     sampleHandlerQueue:(dispatch_queue_t)queue
            //                    error:(NSError **)error;
            if ([g_stream respondsToSelector:@selector(addStreamOutput:type:sampleHandlerQueue:error:)]) {

                // 使用方法调用
                BOOL success = [g_stream addStreamOutput:g_handler
                                                   type:SCStreamOutputTypeScreen
                                     sampleHandlerQueue:g_capture_queue
                                                  error:&addError];

                if (!success || addError) {
                    NSLog(@"[ERROR] addStreamOutput failed: %@  (success=%d)", addError, success);
                    return 4;
                }
                NSLog(@"[DEBUG] addStreamOutput success");
            } else {
                NSLog(@"[ERROR] SCStream does not have addStreamOutput:type:sampleHandlerQueue:error:");
                return 4;
            }

            // Step 6: Start capture
            NSLog(@"[DEBUG] starting capture...");
            __block int result = 0;
            dispatch_semaphore_t start_sema = dispatch_semaphore_create(0);

            [g_stream startCaptureWithCompletionHandler:^(NSError *startError) {
                if (startError) {
                    NSLog(@"[ERROR] start failed: %@", startError);
                    result = 5;
                } else {
                    g_is_running = YES;
                    NSLog(@"[SUCCESS] Capture started!");
                }
                dispatch_semaphore_signal(start_sema);
            }];

            dispatch_semaphore_wait(start_sema, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
            return result;

        } @catch (NSException *e) {
            NSLog(@"[ERROR] Filter/Stream creation failed: %@", e);
            return 3;
        }

    } @catch (NSException *e) {
        NSLog(@"[ERROR] Unexpected error: %@", e);
        return 99;
    }
}

int stop_capture() {
    if (!g_is_running) return 0;
    g_is_running = NO;

    @try {
        dispatch_semaphore_t sema = dispatch_semaphore_create(0);
        [g_stream stopCaptureWithCompletionHandler:^(NSError *error) {
            NSLog(@"[INFO] Capture stopped: %@", error ? error : @"SUCCESS");
            g_stream = nil;
            g_frame_callback = NULL;
            dispatch_semaphore_signal(sema);
        }];

        dispatch_semaphore_wait(sema, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC));
        return 0;
    } @catch (NSException *e) {
        NSLog(@"[ERROR] Stop failed: %@", e);
        return 1;
    }
}
