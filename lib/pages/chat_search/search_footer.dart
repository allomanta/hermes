// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/date_time_extension.dart';
import 'package:material_ui/material_ui.dart';

class SearchFooter extends StatelessWidget {
  final DateTime? searchedUntil;
  final bool endReached, isLoading;
  final bool hasError;
  final void Function() onStartSearch;
  final void Function()? onCancel;
  final Object? autoLoadKey;
  final bool localExhausted;

  const SearchFooter({
    super.key,
    required this.searchedUntil,
    required this.endReached,
    required this.isLoading,
    required this.onStartSearch,
    this.hasError = false,
    this.onCancel,
    this.autoLoadKey,
    this.localExhausted = false,
  });

  @override
  Widget build(BuildContext context) {
    if (endReached && !hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Text(L10n.of(context).noMoreResultsFound),
        ),
      );
    }
    final autoLoadKey = this.autoLoadKey;
    if (autoLoadKey != null && !hasError) {
      return LoadMoreTrigger(
        key: ValueKey(autoLoadKey),
        onLoadMore: isLoading ? null : onStartSearch,
      );
    }
    final theme = Theme.of(context);
    final searchedUntil = this.searchedUntil;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisSize: .min,
          children: [
            if (hasError) Text(L10n.of(context).oopsSomethingWentWrong),
            if (localExhausted && !hasError)
              Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Text(L10n.of(context).noMoreDownloadedResults),
              ),
            if (searchedUntil != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Text(
                  L10n.of(
                    context,
                  ).chatSearchedUntil(searchedUntil.localizedTime(context)),
                  style: TextStyle(fontSize: 10.5),
                ),
              ),
            TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: theme.colorScheme.secondaryContainer,
                foregroundColor: theme.colorScheme.onSecondaryContainer,
              ),
              onPressed: isLoading ? null : onStartSearch,
              icon: isLoading
                  ? SizedBox.square(
                      dimension: 18,
                      child: const CircularProgressIndicator.adaptive(
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.arrow_downward_outlined),
              label: Text(
                hasError
                    ? L10n.of(context).tryAgain
                    : localExhausted
                    ? L10n.of(context).searchOlderMessages
                    : L10n.of(context).searchMore,
              ),
            ),
            if (isLoading && onCancel != null)
              TextButton(
                onPressed: onCancel,
                child: Text(L10n.of(context).cancel),
              ),
          ],
        ),
      ),
    );
  }
}

class LoadMoreTrigger extends StatefulWidget {
  final void Function()? onLoadMore;

  const LoadMoreTrigger({required this.onLoadMore, super.key});

  @override
  State<LoadMoreTrigger> createState() => _LoadMoreTriggerState();
}

class _LoadMoreTriggerState extends State<LoadMoreTrigger> {
  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(covariant LoadMoreTrigger oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onLoadMore == null) _schedule();
  }

  void _schedule() {
    if (widget.onLoadMore == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onLoadMore?.call();
    });
  }

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(16.0),
    child: Center(
      child: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator.adaptive(strokeWidth: 2),
      ),
    ),
  );
}
