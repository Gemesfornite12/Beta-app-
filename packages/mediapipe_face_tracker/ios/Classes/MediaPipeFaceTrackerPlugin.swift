import AVFoundation
import Flutter
import MediaPipeTasksVision
import UIKit

/// iOS AVFoundation + MediaPipe pipeline. Camera pixels remain native; the event
/// channel only publishes normalized landmark coordinates and frame dimensions.
public final class MediaPipeFaceTrackerPlugin: NSObject, FlutterPlugin, FlutterStreamHandler,
    AVCaptureVideoDataOutputSampleBufferDelegate {
  private let cameraQueue = DispatchQueue(label: "com.omnistudio.face-tracker.camera")
  private var registrar: FlutterPluginRegistrar?
  private var eventSink: FlutterEventSink?
  private var session: AVCaptureSession?
  private var photoOutput: AVCapturePhotoOutput?
  private var videoOutput: AVCaptureVideoDataOutput?
  private var landmarker: FaceLandmarker?
  private var frameTexture: FaceCameraTexture?
  private var textureId: Int64?
  private var lastTimestampMs: Int = 0
  private var photoCapture: PhotoCapture?
  private var lifecycleObservers: [NSObjectProtocol] = []
  private var shouldRunWhenActive = false

  override public init() {
    super.init()
    let center = NotificationCenter.default
    lifecycleObservers.append(center.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
    ) { [weak self] _ in
      self?.cameraQueue.async {
        guard let self, self.shouldRunWhenActive else { return }
        self.session?.stopRunning()
      }
    })
    lifecycleObservers.append(center.addObserver(
      forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil
    ) { [weak self] _ in
      self?.cameraQueue.async {
        guard let self, self.shouldRunWhenActive,
              UIApplication.shared.applicationState == .active,
              let session = self.session, !session.isRunning else { return }
        session.startRunning()
      }
    })
  }

  deinit {
    lifecycleObservers.forEach { NotificationCenter.default.removeObserver($0) }
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = MediaPipeFaceTrackerPlugin()
    instance.registrar = registrar

    let methods = FlutterMethodChannel(
      name: "omnistudio/face_tracker", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: methods)

    let events = FlutterEventChannel(
      name: "omnistudio/face_tracker/events", binaryMessenger: registrar.messenger())
    events.setStreamHandler(instance)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      start(result)
    case "stop":
      stop(result: result)
    case "capture":
      capture(result)
    case "dispose":
      stop(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError? {
    eventSink = events
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private func start(_ result: @escaping FlutterResult) {
    shouldRunWhenActive = true
    if let textureId, session?.isRunning == true {
      result(["textureId": textureId])
      return
    }
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      configureAndStart(result)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
        guard let self else { return }
        guard granted else {
          DispatchQueue.main.async {
            result(FlutterError(code: "camera_permission_denied",
                                message: "Camera permission was denied.", details: nil))
          }
          return
        }
        self.configureAndStart(result)
      }
    default:
      result(FlutterError(code: "camera_permission_denied",
                          message: "Camera permission is unavailable in Settings.", details: nil))
    }
  }

  private func configureAndStart(_ result: @escaping FlutterResult) {
    cameraQueue.async { [weak self] in
      guard let self else { return }
      do {
        try self.configureSession()
        let texture = FaceCameraTexture()
        DispatchQueue.main.async {
          guard let registrar = self.registrar else {
            result(FlutterError(code: "plugin_detached", message: "Camera plugin detached.", details: nil))
            return
          }
          self.frameTexture = texture
          self.textureId = registrar.textures().register(texture)
          self.cameraQueue.async {
            guard let session = self.session else {
              DispatchQueue.main.async {
                result(FlutterError(code: "camera_unavailable", message: "Camera session unavailable.", details: nil))
              }
              return
            }
            session.startRunning()
            let id = self.textureId
            DispatchQueue.main.async {
              guard let id else {
                result(FlutterError(code: "no_texture", message: "Could not register camera texture.", details: nil))
                return
              }
              result(["textureId": id])
            }
          }
        }
      } catch {
        self.cleanupSession()
        DispatchQueue.main.async {
          result(FlutterError(code: "camera_start_failed", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func configureSession() throws {
    let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
      ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    guard let device else {
      throw NSError(domain: "OmniStudioFaceTracker", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "No camera is available."])
    }

    let input = try AVCaptureDeviceInput(device: device)
    let captureSession = AVCaptureSession()
    captureSession.beginConfiguration()
    captureSession.sessionPreset = .high
    guard captureSession.canAddInput(input) else {
      throw NSError(domain: "OmniStudioFaceTracker", code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Could not add camera input."])
    }
    captureSession.addInput(input)

    let photos = AVCapturePhotoOutput()
    guard captureSession.canAddOutput(photos) else {
      throw NSError(domain: "OmniStudioFaceTracker", code: 3,
                    userInfo: [NSLocalizedDescriptionKey: "Could not configure photo capture."])
    }
    captureSession.addOutput(photos)

    let video = AVCaptureVideoDataOutput()
    video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    video.alwaysDiscardsLateVideoFrames = true
    guard captureSession.canAddOutput(video) else {
      throw NSError(domain: "OmniStudioFaceTracker", code: 4,
                    userInfo: [NSLocalizedDescriptionKey: "Could not configure camera frames."])
    }
    captureSession.addOutput(video)
    video.setSampleBufferDelegate(self, queue: cameraQueue)

    if let connection = video.connection(with: .video) {
      if connection.isVideoOrientationSupported { connection.videoOrientation = .portrait }
      if device.position == .front && connection.isVideoMirroringSupported {
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = true
      }
    }
    if let connection = photos.connection(with: .video) {
      if connection.isVideoOrientationSupported { connection.videoOrientation = .portrait }
      if device.position == .front && connection.isVideoMirroringSupported {
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = true
      }
    }

    let modelPath = try Self.modelPath()
    let options = FaceLandmarkerOptions()
    options.baseOptions.modelAssetPath = modelPath
    options.runningMode = .video
    options.numFaces = 1
    options.minFaceDetectionConfidence = 0.5
    options.minFacePresenceConfidence = 0.5
    options.minTrackingConfidence = 0.5
    let faceLandmarker = try FaceLandmarker(options: options)

    captureSession.commitConfiguration()
    session = captureSession
    photoOutput = photos
    videoOutput = video
    landmarker = faceLandmarker
    lastTimestampMs = 0
  }

  private static func modelPath() throws -> String {
    let pluginBundle = Bundle(for: MediaPipeFaceTrackerPlugin.self)
    if let resourceBundleURL = pluginBundle.url(forResource: "MediaPipeFaceTrackerAssets", withExtension: "bundle"),
       let resourceBundle = Bundle(url: resourceBundleURL),
       let path = resourceBundle.path(forResource: "face_landmarker", ofType: "task") {
      return path
    }
    if let path = pluginBundle.path(forResource: "face_landmarker", ofType: "task") {
      return path
    }
    throw NSError(domain: "OmniStudioFaceTracker", code: 6,
                  userInfo: [NSLocalizedDescriptionKey: "Bundled MediaPipe face_landmarker.task model is missing."])
  }

  public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                            from connection: AVCaptureConnection) {
    guard output is AVCaptureVideoDataOutput,
          let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    frameTexture?.update(pixelBuffer)
    if let textureId { registrar?.textures().textureFrameAvailable(textureId) }

    guard let landmarker else { return }
    do {
      let image = try MPImage(sampleBuffer: sampleBuffer)
      let rawTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
      let reportedTime = Int(CMTimeGetSeconds(rawTime) * 1000)
      let timestamp = max(reportedTime, lastTimestampMs + 1)
      lastTimestampMs = timestamp
      let result = try landmarker.detect(videoFrame: image, timestampInMilliseconds: timestamp)
      let faces: [[[Double]]] = result.faceLandmarks.map { landmarks in
        landmarks.map { [Double($0.x), Double($0.y), Double($0.z)] }
      }
      let event: [String: Any] = [
        "width": CVPixelBufferGetWidth(pixelBuffer),
        "height": CVPixelBufferGetHeight(pixelBuffer),
        // The front-camera output is mirrored before both preview and inference.
        "mirrored": false,
        "faces": faces,
      ]
      DispatchQueue.main.async { [weak self] in self?.eventSink?(event) }
    } catch {
      // A transient inference failure drops only this frame; camera capture stays live.
    }
  }

  private func capture(_ result: @escaping FlutterResult) {
    cameraQueue.async { [weak self] in
      guard let self, let output = self.photoOutput, self.session?.isRunning == true else {
        DispatchQueue.main.async {
          result(FlutterError(code: "camera_not_running", message: "Camera is not running.", details: nil))
        }
        return
      }
      let capture = PhotoCapture { path, error in
        DispatchQueue.main.async {
          if let error {
            result(FlutterError(code: "capture_failed", message: error.localizedDescription, details: nil))
          } else {
            result(path)
          }
        }
        self.cameraQueue.async { self.photoCapture = nil }
      }
      self.photoCapture = capture
      output.capturePhoto(with: AVCapturePhotoSettings(), delegate: capture)
    }
  }

  private func stop(result: @escaping FlutterResult) {
    shouldRunWhenActive = false
    cameraQueue.async { [weak self] in
      guard let self else { return }
      self.cleanupSession()
      DispatchQueue.main.async {
        if let id = self.textureId { self.registrar?.textures().unregisterTexture(id) }
        self.textureId = nil
        self.frameTexture = nil
        result(nil)
      }
    }
  }

  private func cleanupSession() {
    if let activeSession = session {
      if activeSession.isRunning { activeSession.stopRunning() }
      videoOutput?.setSampleBufferDelegate(nil, queue: nil)
      activeSession.inputs.forEach { activeSession.removeInput($0) }
      activeSession.outputs.forEach { activeSession.removeOutput($0) }
    }
    session = nil
    photoOutput = nil
    videoOutput = nil
    landmarker = nil
    photoCapture = nil
  }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    shouldRunWhenActive = false
    cameraQueue.sync { cleanupSession() }
    if let textureId { registrar.textures().unregisterTexture(textureId) }
    textureId = nil
    frameTexture = nil
    self.registrar = nil
  }
}

private final class FaceCameraTexture: NSObject, FlutterTexture {
  private let lock = NSLock()
  private var current: CVPixelBuffer?

  func update(_ pixelBuffer: CVPixelBuffer) {
    lock.lock()
    current = pixelBuffer
    lock.unlock()
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    let pixelBuffer = current
    lock.unlock()
    guard let pixelBuffer else { return nil }
    return Unmanaged.passRetained(pixelBuffer)
  }
}

private final class PhotoCapture: NSObject, AVCapturePhotoCaptureDelegate {
  private let completion: (String?, Error?) -> Void

  init(completion: @escaping (String?, Error?) -> Void) { self.completion = completion }

  func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto,
                   error: Error?) {
    if let error { completion(nil, error); return }
    guard let data = photo.fileDataRepresentation() else {
      completion(nil, NSError(domain: "OmniStudioFaceTracker", code: 5,
                              userInfo: [NSLocalizedDescriptionKey: "Captured photo was empty."]))
      return
    }
    do {
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OmniStudioCamera", isDirectory: true)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let destination = directory.appendingPathComponent("capture-\(UUID().uuidString).jpg")
      try data.write(to: destination, options: .atomic)
      completion(destination.path, nil)
    } catch {
      completion(nil, error)
    }
  }
}
