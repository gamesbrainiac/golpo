import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The widest the reading column gets (add-companion-texts task 2.17): the
// reader's text and its chrome share it, so on a wide pane (a tablet, a
// landscape tablet) the title row sits over the text instead of at the far
// edges, and no line is ever longer than about 70 characters.

/// The widest text column for [styles] under [scaler]: [readerMaxColumnEms]
/// of the body size, so it follows the reader's font size and the system text
/// scale.
double readerMaxColumn(ReaderTextStyles styles, TextScaler scaler) =>
    readerMaxColumnEms * scaler.scale(styles.body.fontSize ?? 18);

/// Limits [child] to the reading column of [appearance]; a narrower pane is
/// filled, a wider one gets [child] centred.
class ReaderColumnFrame extends StatelessWidget {
  const ReaderColumnFrame({
    super.key,
    required this.appearance,
    required this.child,
  });

  final ReaderAppearance appearance;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final styles = ReaderTextStyles.of(context, appearance);
    final max = readerMaxColumn(styles, MediaQuery.textScalerOf(context));
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: max),
        child: child,
      ),
    );
  }
}
