import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the chip row.
const searchChipRowKey = ValueKey('search-chip-row');

/// Key of the chip of [sourceId]; `null` is the "All" chip.
ValueKey<String> searchChipKey(String? sourceId) =>
    ValueKey('search-chip:${sourceId ?? '__all__'}');

/// Whether a section in [status] is a problem the chip marks (anything that
/// is not loading, results or a plain empty answer).
bool isSourceProblem(SourceStatus status) => switch (status) {
  SourceStatus.idle ||
  SourceStatus.searching ||
  SourceStatus.results ||
  SourceStatus.empty => false,
  _ => true,
};

/// The filter chips above the results: "All" and one per queried source
/// (the library first), exactly one selected ([selected] is a source id, or
/// null for "All"). Every source is still queried; the chip only narrows
/// what is shown. The row scrolls sideways, so nothing clips at large text.
class SearchFilterChips extends StatelessWidget {
  const SearchFilterChips({
    required this.sections,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final List<SearchSection> sections;
  final String? selected;
  final void Function(String? sourceId) onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: searchChipRowKey,
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        _chip(SearchScreenText.allChip, null, problem: false),
        for (final s in sections)
          _chip(
            s.source.displayName,
            s.source.id,
            problem: isSourceProblem(s.state.status),
          ),
      ],
    ),
  );

  Widget _chip(String label, String? id, {required bool problem}) {
    final isSelected = selected == id;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        key: searchChipKey(id),
        button: true,
        selected: isSelected,
        label: problem ? SearchScreenText.chipProblem(label) : label,
        excludeSemantics: true,
        onTap: () => onSelected(id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: ChoiceChip(
            selected: isSelected,
            showCheckmark: false,
            avatar: problem ? const Icon(Icons.warning_amber, size: 18) : null,
            label: Text(label),
            onSelected: (_) => onSelected(id),
          ),
        ),
      ),
    );
  }
}
