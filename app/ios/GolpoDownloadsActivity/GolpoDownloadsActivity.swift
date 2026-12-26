import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The download Live Activity (add-search-and-downloads task 3.28): the lock
/// screen presentation and the Dynamic Island ones (task 3.31). The extension
/// only draws the state the app sends; it has no network and no files. Every
/// decision (which words, which buttons, on which iOS version) is in
/// `DownloadActivityPresentation`, tested by `make test-ios-rules`.
@main
struct GolpoDownloadsActivityBundle: WidgetBundle {
  var body: some Widget {
    DownloadLiveActivity()
  }
}

struct DownloadLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: DownloadActivityAttributes.self) { context in
      LockScreenView(text: context.text)
        .widgetURL(DownloadActivityLink.url)
    } dynamicIsland: { context in
      let text = context.text
      let presentation = context.presentation
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Mark(size: 36).padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
          PercentLabel(text: text).font(.title3).padding(.trailing, 4)
            .accessibilityHidden(true)
        }
        DynamicIslandExpandedRegion(.center) {
          // One element that says everything the bar and the percent show, and which buttons follow.
          TitleView(text: text).frame(maxWidth: .infinity, alignment: .leading)
            .spokenAs(text, hint: presentation.actionsHint)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 8) {
            ProgressBlock(text: text).accessibilityHidden(true)
            ActionRow(presentation: presentation)
          }
          .padding(.horizontal, 4)
        }
      } compactLeading: {
        Mark(size: 22)
      } compactTrailing: {
        HStack(spacing: 4) {
          Ring(text: text, size: 18)
          if presentation.compactPercent != nil {
            PercentLabel(text: text).font(.caption2)
          }
        }
        .spokenAs(text)
      } minimal: {
        Ring(text: text, size: 22)
          .spokenAs(text)
      }
      .keylineTint(text.tint)
      // One address for compact, minimal and expanded alike; the buttons keep their own intents.
      .widgetURL(DownloadActivityLink.url)
    }
  }
}

extension ActivityViewContext where Attributes == DownloadActivityAttributes {
  var text: DownloadActivityText {
    if #available(iOS 16.2, *) { return DownloadActivityText(state: state, stale: isStale) }
    return DownloadActivityText(state: state)
  }
}

extension ActivityViewContext where Attributes == DownloadActivityAttributes {
  var presentation: DownloadActivityPresentation {
    DownloadActivityPresentation(
      text: text, osMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
  }
}

extension DownloadActivityText {
  /// The app's colours (`golpo_palette.dart`), light and dark, from the
  /// extension's asset catalog.
  var tint: Color {
    switch state.phase {
    case .downloading, .paused: return Color("Accent")
    case .needsAttention: return Color("Danger")
    case .finished: return Color("Positive")
    }
  }

  /// The sign inside the ring; colour is never the only difference.
  var symbol: String? {
    switch state.phase {
    case .downloading: return nil
    case .paused: return "pause.fill"
    case .needsAttention: return "exclamationmark"
    case .finished: return "checkmark"
    }
  }
}

/// Read by VoiceOver as one element. The background is the system's own, so
/// light, dark and dimmed lock screens stay legible.
struct LockScreenView: View {
  let text: DownloadActivityText

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 12) {
        Mark(size: 40)
        TitleView(text: text)
        Spacer(minLength: 8)
        PercentLabel(text: text).font(.title2)
      }
      ProgressBlock(text: text)
    }
    .padding(16)
    // The system cuts a lock screen activity at 160 points: text grows up to
    // the size that still fits, VoiceOver has all of it.
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .spokenAs(text)
  }
}

extension View {
  /// One element for VoiceOver: the label names the status and the title, the value says the
  /// progress in words ("42 percent, 12 minutes left"), so the percent is never a bare number.
  func spokenAs(_ text: DownloadActivityText, hint: String? = nil) -> some View {
    accessibilityElement(children: .ignore)
      .accessibilityLabel(text.spokenLabel)
      .accessibilityValue(text.spokenValue)
      .accessibilityHint(hint ?? "")
  }
}

struct TitleView: View {
  let text: DownloadActivityText

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: text.state.title).font(.headline).lineLimit(1)
      Text(verbatim: text.status)
        .font(.subheadline)
        .foregroundStyle(text.state.phase == .downloading ? Color.secondary : text.tint)
        .lineLimit(1)
    }
  }
}

/// The bar with the line of sizes, time left and queue under it.
struct ProgressBlock: View {
  let text: DownloadActivityText

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let fraction = text.fraction {
        ProgressView(value: fraction).tint(text.tint).widgetAccentable()
      }
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: text.detail).minimumScaleFactor(0.7)
        Spacer(minLength: 8)
        if let queued = text.queued { Text(verbatim: queued).layoutPriority(1) }
      }
      .font(.footnote)
      .monospacedDigit()
      .foregroundStyle(.secondary)
      .lineLimit(1)
    }
  }
}

struct PercentLabel: View {
  let text: DownloadActivityText

  var body: some View {
    if let percent = text.percent {
      Text(verbatim: percent)
        .fontWeight(.semibold)
        .monospacedDigit()
        .foregroundStyle(text.tint)
        .lineLimit(1)
        .fixedSize()
    }
  }
}

struct Ring: View {
  let text: DownloadActivityText
  let size: CGFloat

  var body: some View {
    ZStack {
      Circle().stroke(text.tint.opacity(0.3), lineWidth: 3)
      Circle()
        .trim(from: 0, to: text.fraction ?? 0)
        .stroke(text.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
        .rotationEffect(.degrees(-90))
        .widgetAccentable()
      if let symbol = text.symbol {
        Image(systemName: symbol)
          .font(.system(size: size * 0.42, weight: .bold))
          .foregroundStyle(text.tint)
      }
    }
    .frame(width: size, height: size)
    .padding(1.5)
  }
}

/// The logo, a copy of `docs/brand/logo.svg` (compared by
/// `live_activity_extension_test.dart`).
struct Mark: View {
  let size: CGFloat

  var body: some View {
    Image("GolpoMark")
      .resizable()
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

/// The expanded presentation's buttons (iOS 17 and later; none before, see
/// `DownloadActivityPresentation.actions`). Each one is an App Intent that carries the id of the
/// entry drawn here, and is read by VoiceOver as "Pause Dracula".
struct ActionRow: View {
  let presentation: DownloadActivityPresentation

  var body: some View {
    if #available(iOS 17.0, *), let id = presentation.state.entryId {
      HStack(spacing: 10) {
        ForEach(presentation.actions, id: \.self) { action in
          switch action {
          case .pause: ActionButton(action, presentation, PauseDownloadIntent(entryId: id))
          case .resume: ActionButton(action, presentation, ResumeDownloadIntent(entryId: id))
          case .cancel: ActionButton(action, presentation, CancelDownloadIntent(entryId: id))
          case .play: ActionButton(action, presentation, PlayDownloadIntent(entryId: id))
          }
        }
      }
    }
  }
}

@available(iOS 17.0, *)
struct ActionButton<Intent: AppIntent>: View {
  let action: DownloadActivityAction
  let presentation: DownloadActivityPresentation
  let intent: Intent

  init(_ action: DownloadActivityAction, _ presentation: DownloadActivityPresentation, _ intent: Intent) {
    self.action = action
    self.presentation = presentation
    self.intent = intent
  }

  var body: some View {
    Button(intent: intent) {
      Label(action.visibleText, systemImage: action.systemImage)
        .font(.subheadline.weight(.semibold))
        .frame(maxWidth: .infinity, minHeight: 44)
    }
    .buttonStyle(.plain)
    .background(Capsule().fill(presentation.text.tint.opacity(0.25)))
    .accessibilityLabel(presentation.label(for: action))
    .accessibilityHint(presentation.hint(for: action))
  }
}
