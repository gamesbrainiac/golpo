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
    super.scene(scene, openURLContexts: URLContexts)
    let urls = URLContexts.map { $0.url }
    IncomingFiles.accept(urls)
    SceneDelegate.openDownloadsIfAsked(urls)
  }

  /// A tap on the download Live Activity opens exactly `golpo:///downloads` (task 3.31); anything
  /// else with the scheme `golpo` is ignored. Flutter's own deep linking is off
  /// (`FlutterDeepLinkingEnabled` in Info.plist), so this is the only way a link routes.
  private static func openDownloadsIfAsked(_ urls: [URL]) {
    guard urls.contains(where: DownloadActivityCommand.isDownloadsLink) else { return }
    if let command = DownloadActivityCommand(kind: .openDownloads, entryId: nil) {
      DownloadActivityCommandHub.shared.submit(command)
    }
  }
}
