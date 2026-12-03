import Flutter
import UIKit
import CoreMotion

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {

  private let methodChannelName = "com.example.revivalstep_tracker/pedometer"
  private let eventChannelName = "com.example.revivalstep_tracker/pedometer_stream"

  private let pedometer = CMPedometer()
  private var eventSink: FlutterEventSink?
  private var channelsConfigured = false

  private var walkId: String = ""
  private var isTracking: Bool = false
  private var isPaused: Bool = false

  // List of active intervals: (start, end)
  // When active, the last interval's end is nil until paused or finished.
  private var intervals: [(start: Date, end: Date?)] = []
  private var liveCurrentIntervalSteps: Int = 0
  private var completedIntervalsTotalSteps: Int = 0

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    setupChannels(binaryMessenger: engineBridge.applicationRegistrar.messenger())
  }

  private func setupChannels(binaryMessenger: FlutterBinaryMessenger) {
    guard !channelsConfigured else { return }
    channelsConfigured = true

    let methodChannel = FlutterMethodChannel(name: methodChannelName, binaryMessenger: binaryMessenger)
    let eventChannel = FlutterEventChannel(name: eventChannelName, binaryMessenger: binaryMessenger)

    eventChannel.setStreamHandler(self)

    methodChannel.setMethodCallHandler { [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) in
      guard let self = self else { return }

      switch call.method {
      case "isStepCountingAvailable":
        result(CMPedometer.isStepCountingAvailable())

      case "startTracking":
        let args = call.arguments as? [String: Any]
        let id = args?["walkId"] as? String ?? UUID().uuidString
        self.startTracking(walkId: id, result: result)

      case "pauseTracking":
        self.pauseTracking(result: result)

      case "resumeTracking":
        self.resumeTracking(result: result)

      case "stopTracking":
        self.stopTracking(result: result)

      case "reconcileIntervals":
        self.reconcileAllIntervals { totalSteps in
          result(["totalSteps": totalSteps])
        }

      case "getTrackingStatus":
        result([
          "walkId": self.walkId,
          "isTracking": self.isTracking,
          "isPaused": self.isPaused,
          "steps": self.completedIntervalsTotalSteps + self.liveCurrentIntervalSteps
        ])

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func startTracking(walkId: String, result: @escaping FlutterResult) {
    guard CMPedometer.isStepCountingAvailable() else {
      result(FlutterError(code: "PEDOMETER_UNAVAILABLE", message: "Step counting is not available on this device", details: nil))
      return
    }

    self.walkId = walkId
    self.isTracking = true
    self.isPaused = false
    self.intervals.removeAll()
    self.completedIntervalsTotalSteps = 0
    self.liveCurrentIntervalSteps = 0

    let now = Date()
    self.intervals.append((start: now, end: nil))

    pedometer.startUpdates(from: now) { [weak self] (data, error) in
      guard let self = self, let data = data, error == nil else { return }
      DispatchQueue.main.async {
        if self.isTracking && !self.isPaused {
          self.liveCurrentIntervalSteps = data.numberOfSteps.intValue
          self.emitStepUpdate(status: "active")
        }
      }
    }

    result(true)
  }

  private func pauseTracking(result: @escaping FlutterResult) {
    guard isTracking && !isPaused else {
      result(false)
      return
    }

    isPaused = true
    pedometer.stopUpdates()

    let now = Date()
    if let lastIndex = intervals.indices.last, intervals[lastIndex].end == nil {
      let intervalStart = intervals[lastIndex].start
      intervals[lastIndex].end = now

      // Query exact steps for this closed interval
      pedometer.queryPedometerData(from: intervalStart, to: now) { [weak self] (data, error) in
        guard let self = self else { return }
        DispatchQueue.main.async {
          let intervalSteps = data?.numberOfSteps.intValue ?? self.liveCurrentIntervalSteps
          self.completedIntervalsTotalSteps += intervalSteps
          self.liveCurrentIntervalSteps = 0
          self.emitStepUpdate(status: "paused")
          result(true)
        }
      }
    } else {
      completedIntervalsTotalSteps += liveCurrentIntervalSteps
      liveCurrentIntervalSteps = 0
      emitStepUpdate(status: "paused")
      result(true)
    }
  }

  private func resumeTracking(result: @escaping FlutterResult) {
    guard isTracking && isPaused else {
      result(false)
      return
    }

    isPaused = false
    let now = Date()
    intervals.append((start: now, end: nil))
    liveCurrentIntervalSteps = 0

    pedometer.startUpdates(from: now) { [weak self] (data, error) in
      guard let self = self, let data = data, error == nil else { return }
      DispatchQueue.main.async {
        if self.isTracking && !self.isPaused {
          self.liveCurrentIntervalSteps = data.numberOfSteps.intValue
          self.emitStepUpdate(status: "active")
        }
      }
    }

    emitStepUpdate(status: "active")
    result(true)
  }

  private func stopTracking(result: @escaping FlutterResult) {
    guard isTracking else {
      result(0)
      return
    }

    pedometer.stopUpdates()
    let now = Date()

    if let lastIndex = intervals.indices.last, intervals[lastIndex].end == nil {
      intervals[lastIndex].end = now
    }

    reconcileAllIntervals { [weak self] totalSteps in
      guard let self = self else { return }
      self.isTracking = false
      self.isPaused = false
      self.emitStepUpdate(status: "stopped")
      result(totalSteps)
    }
  }

  // Reconciles all active intervals using queryPedometerData(from:to:)
  // Recovers accumulated steps even if live updates were suspended during background/lock
  private func reconcileAllIntervals(completion: @escaping (Int) -> Void) {
    guard !intervals.isEmpty else {
      completion(0)
      return
    }

    let group = DispatchGroup()
    var intervalCounts: [Int] = Array(repeating: 0, count: intervals.count)

    for (index, interval) in intervals.enumerated() {
      let start = interval.start
      let end = interval.end ?? Date()

      group.enter()
      pedometer.queryPedometerData(from: start, to: end) { (data, error) in
        if let data = data, error == nil {
          intervalCounts[index] = data.numberOfSteps.intValue
        } else {
          // Fallback if historical query returns error
          intervalCounts[index] = 0
        }
        group.leave()
      }
    }

    group.notify(queue: .main) { [weak self] in
      let total = intervalCounts.reduce(0, +)
      self?.completedIntervalsTotalSteps = total
      self?.liveCurrentIntervalSteps = 0
      completion(total)
    }
  }

  private func emitStepUpdate(status: String) {
    let total = completedIntervalsTotalSteps + liveCurrentIntervalSteps
    let payload: [String: Any] = [
      "walkId": walkId,
      "steps": total,
      "status": status,
      "timestamp": Int(Date().timeIntervalSince1970 * 1000)
    ]
    eventSink?(payload)
  }
}

extension AppDelegate: FlutterStreamHandler {
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }
}
