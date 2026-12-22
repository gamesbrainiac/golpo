/// Walks a converted text model (add-companion-texts task 2.4): every string
/// and every link target in a list of blocks, for tests that assert over the
/// whole model.
library;

import 'package:golpo_core/golpo_core.dart';

/// Every string the model carries: text runs, preformatted text, image paths
/// and alternative text, anchor ids, link chapters, anchors and URLs.
Iterable<String> modelStrings(List<TextBlock> blocks) sync* {
  for (final b in blocks) {
    yield* b.anchorIds;
    switch (b) {
      case ParagraphBlock(:final spans) || HeadingBlock(:final spans):
        yield* _spanStrings(spans);
      case BlockQuoteBlock(:final blocks):
        yield* modelStrings(blocks);
      case ListBlock(:final items):
        for (final i in items) {
          yield* modelStrings(i.blocks);
        }
      case PreformattedBlock(:final text):
        yield text;
      case HorizontalRuleBlock():
        break;
      case TextImageBlock(:final path, :final altText):
        yield path;
        yield altText;
      case TableBlock(:final rows):
        for (final r in rows) {
          for (final c in r) {
            yield* _spanStrings(c.spans);
          }
        }
    }
  }
}

Iterable<String> _spanStrings(List<TextSpanNode> spans) sync* {
  for (final s in spans) {
    switch (s) {
      case TextRun(:final text):
        yield text;
      case LineBreakSpan():
        break;
      case StyledSpan(:final children):
        yield* _spanStrings(children);
      case LinkSpan(:final target, :final children):
        yield* _targetStrings(target);
        yield* _spanStrings(children);
      case NoteReferenceSpan(:final target, :final children):
        yield* _targetStrings(target);
        yield* _spanStrings(children);
    }
  }
}

Iterable<String> _targetStrings(TextLinkTarget t) sync* {
  switch (t) {
    case InternalLinkTarget(:final chapterId, :final anchorId):
      yield chapterId;
      if (anchorId != null) yield anchorId;
    case ExternalLinkTarget(:final url):
      yield url;
  }
}

/// Every link target in the model, note references included.
Iterable<TextLinkTarget> modelTargets(List<TextBlock> blocks) sync* {
  Iterable<TextLinkTarget> spans(List<TextSpanNode> list) sync* {
    for (final s in list) {
      switch (s) {
        case LinkSpan(:final target, :final children):
          yield target;
          yield* spans(children);
        case NoteReferenceSpan(:final target, :final children):
          yield target;
          yield* spans(children);
        case StyledSpan(:final children):
          yield* spans(children);
        case TextRun() || LineBreakSpan():
          break;
      }
    }
  }

  for (final b in blocks) {
    switch (b) {
      case ParagraphBlock(spans: final s) || HeadingBlock(spans: final s):
        yield* spans(s);
      case BlockQuoteBlock(:final blocks):
        yield* modelTargets(blocks);
      case ListBlock(:final items):
        for (final i in items) {
          yield* modelTargets(i.blocks);
        }
      case TableBlock(:final rows):
        for (final r in rows) {
          for (final c in r) {
            yield* spans(c.spans);
          }
        }
      case PreformattedBlock() || HorizontalRuleBlock() || TextImageBlock():
        break;
    }
  }
}

/// Every span in the model, depth first.
Iterable<TextSpanNode> modelSpans(List<TextBlock> blocks) sync* {
  Iterable<TextSpanNode> walk(List<TextSpanNode> list) sync* {
    for (final s in list) {
      yield s;
      switch (s) {
        case StyledSpan(:final children) ||
            LinkSpan(:final children) ||
            NoteReferenceSpan(:final children):
          yield* walk(children);
        case TextRun() || LineBreakSpan():
          break;
      }
    }
  }

  for (final b in blocks) {
    switch (b) {
      case ParagraphBlock(spans: final s) || HeadingBlock(spans: final s):
        yield* walk(s);
      case BlockQuoteBlock(:final blocks):
        yield* modelSpans(blocks);
      case ListBlock(:final items):
        for (final i in items) {
          yield* modelSpans(i.blocks);
        }
      case TableBlock(:final rows):
        for (final r in rows) {
          for (final c in r) {
            yield* walk(c.spans);
          }
        }
      case PreformattedBlock() || HorizontalRuleBlock() || TextImageBlock():
        break;
    }
  }
}

/// Every block in the model, nested ones included, depth first.
Iterable<TextBlock> modelBlocks(List<TextBlock> blocks) sync* {
  for (final b in blocks) {
    yield b;
    switch (b) {
      case BlockQuoteBlock(:final blocks):
        yield* modelBlocks(blocks);
      case ListBlock(:final items):
        for (final i in items) {
          yield* modelBlocks(i.blocks);
        }
      default:
        break;
    }
  }
}
