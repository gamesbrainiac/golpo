import Flutter
import Network
import UIKit
import dnssd

/// Finds out why the user's own AI server could not be reached
/// (add-book-summaries task 2.3). Channel
/// `me.nafiulis.golpo/local_network_permission`:
///
/// - `probe` (`host`, `port`): `refused` when iOS keeps Golpo from the local
///   network, `reached` when a connection can be made now, else `unknown`.
///
/// iOS has no call that says whether the user allowed the local network. Only
/// a `NWConnection` that is kept from it says so (Apple TN3179), and the
/// app's own client uses plain sockets, which fail as if the server were not
/// there. So this makes one TCP connection to the same host and port after
/// such a failure, sends no data on it and closes it at once.
///
/// Network framework can only be asked to prefer a direct connection: when that
/// fails and a proxy is set for the Wi-Fi, it may go through the proxy, which
/// then learns the host and port. There is no way to rule that out.
///
/// The first connection to the local network fails while iOS still shows its
/// question. The app is inactive then, so the answer waits until it is active
/// again, for `cap` at most. In the background iOS refuses without asking, so
/// what happens there is not the user's answer and counts as `unknown`.
///
/// Written without a device: iOS simulators have no local network privacy, so
/// SUM-306 has to try this on an iPhone.
final class LocalNetworkProbe {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "me.nafiulis.golpo/local_network_permission", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "probe" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: Any],
        let host = args["host"] as? String, !host.isEmpty,
        let number = args["port"] as? Int,
        let raw = UInt16(exactly: number), raw > 0,
        let port = NWEndpoint.Port(rawValue: raw)
      else {
        result("unknown")
        return
      }
      LocalNetworkProbe(host: NWEndpoint.Host(host), port: port, answer: { result($0) }).start()
    }
  }

  /// Without a word from iOS after this time, nothing is known.
  private static let limit: TimeInterval = 5
  /// The longest wait for the user's answer.
  private static let cap: TimeInterval = 60
  /// Time for the question to appear, and for the connection to be made after a yes.
  private static let grace: TimeInterval = 1.5

  private let connection: NWConnection
  private var answer: ((String) -> Void)?
  private var isRefused = false
  private var observers: [NSObjectProtocol] = []

  private init(host: NWEndpoint.Host, port: NWEndpoint.Port, answer: @escaping (String) -> Void) {
    let parameters = NWParameters.tcp
    parameters.preferNoProxies = true
    connection = NWConnection(host: host, port: port, using: parameters)
    self.answer = answer
  }

  /// Everything runs on the main queue. The closures keep the probe alive until `finish`.
  private func start() {
    guard UIApplication.shared.applicationState != .background else { return finish("unknown") }
    let center = NotificationCenter.default
    observers = [
      center.addObserver(
        forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { _ in self.decideSoon() },
      center.addObserver(
        forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
      ) { _ in self.finish("unknown") },
    ]
    connection.stateUpdateHandler = { state in
      switch state {
      case .ready:
        self.finish("reached")
      case .waiting(let error):
        self.isRefused = self.isDenied(error)
        if self.isRefused { self.decideSoon() } else { self.finish("unknown") }
      case .failed:
        self.finish("unknown")
      default:
        break
      }
    }
    connection.start(queue: .main)
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.limit) {
      if !self.isRefused { self.finish("unknown") }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.cap) { [weak self] in
      self?.finish("unknown")
    }
  }

  private func isDenied(_ error: NWError) -> Bool {
    if case .dns(let code) = error, code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) {
      return true
    }
    return connection.currentPath?.unsatisfiedReason == .localNetworkDenied
  }

  /// A refusal counts once the app is active: before, the question is still open.
  private func decideSoon() {
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.grace) {
      if self.isRefused, UIApplication.shared.applicationState == .active {
        self.finish("refused")
      }
    }
  }

  private func finish(_ word: String) {
    guard let answer = answer else { return }
    self.answer = nil
    observers.forEach(NotificationCenter.default.removeObserver)
    observers = []
    connection.stateUpdateHandler = nil
    connection.cancel()
    answer(word)
  }
}
