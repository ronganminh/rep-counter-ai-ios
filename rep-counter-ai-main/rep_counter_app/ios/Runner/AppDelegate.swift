import AVFoundation
import Flutter
import UIKit
import background_downloader

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let videoFrameQueue = DispatchQueue(
    label: "rep_counter.video_frames",
    qos: .userInitiated
  )
  private var cachedVideoPath: String?
  private var cachedMaxWidth: CGFloat = 0
  private var cachedFrameGenerator: AVAssetImageGenerator?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Beta video upload (L-D72): with UIScene, background URLSession events
  // must be forwarded so parts finished while the app was away are reported.
  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    if BDPlugin.handleEventsForBackgroundURLSession(
      identifier: identifier, completionHandler: completionHandler)
    {
      return
    }
    super.application(
      application,
      handleEventsForBackgroundURLSession: identifier,
      completionHandler: completionHandler)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    guard let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "RepCounterVideoFrames"
    ) else {
      return
    }

    let channel = FlutterMethodChannel(
      name: "rep_counter/video_frames",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "frame" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let args = call.arguments as? [String: Any],
        let path = args["path"] as? String
      else {
        result(
          FlutterError(
            code: "missing_path",
            message: "Video path is required",
            details: nil
          )
        )
        return
      }

      let timeMs = (args["timeMs"] as? NSNumber)?.int64Value ?? 0
      let maxWidth = CGFloat((args["maxWidth"] as? NSNumber)?.doubleValue ?? 480)

      self.videoFrameQueue.async {
        do {
          let generator: AVAssetImageGenerator
          if
            self.cachedVideoPath == path,
            abs(self.cachedMaxWidth - maxWidth) < 0.5,
            let cached = self.cachedFrameGenerator
          {
            generator = cached
          } else {
            let asset = AVURLAsset(url: URL(fileURLWithPath: path))
            let fresh = AVAssetImageGenerator(asset: asset)
            fresh.appliesPreferredTrackTransform = true
            fresh.maximumSize = CGSize(width: maxWidth, height: maxWidth * 3)
            self.cachedVideoPath = path
            self.cachedMaxWidth = maxWidth
            self.cachedFrameGenerator = fresh
            generator = fresh
          }

          let time = CMTime(value: timeMs, timescale: 1000)
          var actualTime = CMTime.zero
          let image: CGImage
          do {
            image = try generator.copyCGImage(at: time, actualTime: &actualTime)
          } catch {
            // Long CI replays (13 min, issue: iOS frame_failed at ~366 s):
            // a cached generator can fail once on the simulator. Retry the
            // same frame once with a fresh generator before giving up.
            let fresh = AVAssetImageGenerator(
              asset: AVURLAsset(url: URL(fileURLWithPath: path)))
            fresh.appliesPreferredTrackTransform = true
            fresh.maximumSize = CGSize(width: maxWidth, height: maxWidth * 3)
            self.cachedFrameGenerator = fresh
            image = try fresh.copyCGImage(at: time, actualTime: &actualTime)
          }
          guard
            let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.78)
          else {
            DispatchQueue.main.async { result(nil) }
            return
          }

          let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("repcoach-pose-frame.jpg")
          try data.write(to: output, options: .atomic)

          DispatchQueue.main.async {
            result(output.path)
          }
        } catch {
          DispatchQueue.main.async {
            result(
              FlutterError(
                code: "frame_failed",
                message: "\(error.localizedDescription) [\((error as NSError).domain) \((error as NSError).code)]",
                details: nil
              )
            )
          }
        }
      }
    }
  }
}
