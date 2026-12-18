import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  // Files opened with Golpo (see `IncomingFiles` in AppDelegate.swift).
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    IncomingFiles.accept(connectionOptions.urlContexts.map { $0.url })
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    IncomingFiles.accept(URLContexts.map { $0.url })
  }
}
