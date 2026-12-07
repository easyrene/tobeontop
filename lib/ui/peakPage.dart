import 'package:be_on_top/businesslayer/peakProvider.dart';
import 'package:be_on_top/domainlayer/peakEntry.dart';
import 'package:be_on_top/state/peak/peakBloc.dart';
import 'package:be_on_top/state/peak/peakEvent.dart';
import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class PeakPage extends StatelessWidget {
  const PeakPage({super.key});

  static const int screenIndex = 6;
  static const String route = '/peak';

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PeakBloc, PeakState>(
      builder: (context, state) => Scaffold(
        appBar: AppBar(
          title: const Text('Gipfelbuch'),
          actions: [
            IconButton(
              tooltip: 'Aktualisieren',
              onPressed: state.isLoading
                  ? null
                  : () => context.read<PeakBloc>().add(
                      const PeakRefreshRequested(),
                    ),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              _PeakTabSelector(selectedTab: state.selectedTab),
              Expanded(child: _PeakEntriesBody(state: state)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PeakTabSelector extends StatelessWidget {
  const _PeakTabSelector({required this.selectedTab});

  final PeakEntryTab selectedTab;

  static const _tabs = [
    (PeakEntryTab.current, 'Aktuelle', Icons.today_outlined),
    (PeakEntryTab.own, 'Eigene', Icons.person_outline),
    (PeakEntryTab.browse, 'Schmökern', Icons.auto_stories_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (tab, label, icon) in _tabs)
            ChoiceChip(
              avatar: Icon(icon, size: 18),
              label: Text(label),
              selected: selectedTab == tab,
              onSelected: (_) =>
                  context.read<PeakBloc>().add(PeakTabSelected(tab)),
            ),
        ],
      ),
    );
  }
}

class _PeakEntriesBody extends StatelessWidget {
  const _PeakEntriesBody({required this.state});

  final PeakState state;

  @override
  Widget build(BuildContext context) {
    if (state.isLoading && state.entries.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    final error = state.errorMessage;
    if (error != null && state.entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.red, size: 40),
              const SizedBox(height: 12),
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () =>
                    context.read<PeakBloc>().add(const PeakRefreshRequested()),
                icon: const Icon(Icons.refresh),
                label: const Text('Erneut versuchen'),
              ),
            ],
          ),
        ),
      );
    }

    if (state.entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _emptyIcon(state.selectedTab),
                color: MapUiStyles.accent,
                size: 48,
              ),
              const SizedBox(height: 12),
              Text(
                _emptyMessage(state.selectedTab),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              if (state.selectedTab == PeakEntryTab.own)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Melde dich an, um deine Einträge zu laden.',
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: [
        ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
          itemCount: state.entries.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) =>
              _PeakEntryCard(entry: state.entries[index]),
        ),
        if (state.isLoading)
          const Positioned(
            top: 8,
            right: 20,
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        if (state.errorMessage != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: MaterialBanner(
              content: Text(state.errorMessage!),
              actions: [
                TextButton(
                  onPressed: () => context.read<PeakBloc>().add(
                    const PeakRefreshRequested(),
                  ),
                  child: const Text('Erneut laden'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  IconData _emptyIcon(PeakEntryTab tab) => switch (tab) {
    PeakEntryTab.own => Icons.person_search_outlined,
    PeakEntryTab.current => Icons.event_busy_outlined,
    PeakEntryTab.browse => Icons.menu_book_outlined,
  };

  String _emptyMessage(PeakEntryTab tab) => switch (tab) {
    PeakEntryTab.own => 'Du hast noch keine Gipfelbucheinträge.',
    PeakEntryTab.current => 'Heute gibt es noch keine Einträge.',
    PeakEntryTab.browse => 'Es sind keine Gipfelbucheinträge vorhanden.',
  };
}

class _PeakEntryCard extends StatelessWidget {
  const _PeakEntryCard({required this.entry});

  final PeakEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entry.image.isNotEmpty)
            Image.memory(
              entry.image,
              height: 190,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.name,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  DateFormat.yMMMd().add_Hm().format(entry.date.toLocal()),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.grey.shade700,
                  ),
                ),
                if (entry.textEntry.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(entry.textEntry),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
