import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  // Files opened with Golpo (see `IncomingFiles` in AppDelegate.swift).
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    let urls = connectionOptions.urlContexts.map { $0.url }
    IncomingFiles.accept(urls)
    SceneDelegate.openDownloadsIfAsked(urls)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    let urls = URLContexts.map { $0.url }
    // A tap on the download Live Activity (task 3.47): ours alone is not passed to Flutter, so
    // its deep-link handling never tries to open it as a route. Any other URL goes as before.
    if !DownloadActivityLink.decide(urls).keepFromFlutter {
      super.scene(scene, openURLContexts: URLContexts)
    }
    IncomingFiles.accept(urls)
    SceneDelegate.openDownloadsIfAsked(urls)
  }

  /// Submits `openDownloads` for a tap on the activity, also on a cold start (the hub keeps it
  /// until Dart listens). `DownloadActivityLink` decides; the app has no URL scheme registered.
  private static func openDownloadsIfAsked(_ urls: [URL]) {
    guard DownloadActivityLink.decide(urls).opensDownloads,
      let command = DownloadActivityCommand(kind: .openDownloads, entryId: nil)
    else { return }
    DownloadActivityCommandHub.shared.submit(command)
  }
}
