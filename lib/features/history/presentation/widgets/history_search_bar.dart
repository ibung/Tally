import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/features/history/presentation/widgets/history_filter_sheet.dart';

/// Kolom pencarian dan tombol filter.
class HistorySearchBar extends ConsumerStatefulWidget {
  const HistorySearchBar({super.key});

  @override
  ConsumerState<HistorySearchBar> createState() => _HistorySearchBarState();
}

class _HistorySearchBarState extends ConsumerState<HistorySearchBar> {
  late final TextEditingController _controller;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: ref.read(historyFilterProvider).searchQuery ?? '');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(text));
  }

  void _search(String text) {
    _debounce?.cancel();
    final query = text.trim();
    final filter = ref.read(historyFilterProvider);
    if (query == (filter.searchQuery ?? '')) return;
    ref.read(historyFilterProvider.notifier).state =
        filter.copyWith(searchQuery: query, clearSearch: query.isEmpty);
  }

  void _clear() {
    _controller.clear();
    _search('');
  }

  @override
  Widget build(BuildContext context) {
    // Pencarian juga bisa diganti dari luar: tombol reset, atau "Lihat semua" di Kategori.
    ref.listen(historyFilterProvider.select((f) => f.searchQuery ?? ''), (_, query) {
      if (_controller.text.trim() == query) return;
      _debounce?.cancel();
      _controller.text = query;
    });
    final soft = AppTheme.textSecondary(context);

    return Row(
      children: [
        Expanded(
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => TextField(
              controller: _controller,
              onChanged: _onChanged,
              onSubmitted: _search,
              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              textInputAction: TextInputAction.search,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary(context),
              ),
              decoration: InputDecoration(
                hintText: 'Cari catatan, kategori, dompet...',
                hintStyle: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: soft),
                fillColor: AppTheme.cardBg(context),
                prefixIcon: Icon(Icons.search_rounded, size: 22, color: AppTheme.accent(context)),
                suffixIcon: _controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Hapus pencarian',
                        onPressed: _clear,
                        icon: Icon(Icons.close_rounded, size: 20, color: soft),
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        const _FilterButton(),
      ],
    );
  }
}

/// Membuka lembar filter. Terisi warna aksen dan menyebut jumlahnya selama ada filter aktif.
class _FilterButton extends ConsumerWidget {
  const _FilterButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(historyFilterProvider.select((f) => f.sheetFilterCount));
    final active = count > 0;
    final color = active ? AppTheme.onAccent(context) : AppTheme.accent(context);

    return Tooltip(
      message: active ? 'Filter, $count aktif' : 'Filter',
      child: Material(
        color: active ? AppTheme.accent(context) : AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showHistoryFilterSheet(context),
          child: Container(
            constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.tune_rounded, size: 22, color: color),
                if (active) ...[
                  const SizedBox(width: 6),
                  Text(
                    '$count',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: color),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
