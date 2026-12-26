import ActivityKit

/// The type the app and the widget extension share. ActivityKit matches the
/// two by this type's name, so it exists once and both targets compile this
/// file. Nothing is fixed for the life of an activity: it follows the queue
/// from title to title, so everything is in the state.
struct DownloadActivityAttributes: ActivityAttributes {
  typealias ContentState = DownloadActivityState
}
