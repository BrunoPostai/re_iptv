import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class SearchField extends StatefulWidget {
  const SearchField({
    super.key,
    required this.onChanged,
    this.hint = 'Search...',
    this.width = 280,
    this.initialValue = '',
    this.onSubmitted,
    this.controller,
  });

  final ValueChanged<String> onChanged;
  final String hint;

  /// Fixed width, or null to fill the width it is given — which is what a
  /// stacked header on a phone asks for.
  final double? width;
  final String initialValue;
  final ValueChanged<String>? onSubmitted;

  /// An externally owned controller, for a caller that needs to set the text
  /// (the search screen's recent queries). When null the field owns one.
  final TextEditingController? controller;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  late final TextEditingController _controller =
      widget.controller ?? TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // A null width fills whatever it is given, which is only meaningful inside a
    // bounded parent — a stacked header, never a Row.
    final field = TextField(
      controller: _controller,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      style: const TextStyle(fontSize: 14, color: Colors.white),
      decoration: InputDecoration(
        hintText: widget.hint,
        fillColor: palette.surface,
        border: _edge(Colors.transparent),
        enabledBorder: _edge(Colors.transparent),
        focusedBorder: _edge(Colors.white),
        hintStyle: TextStyle(color: palette.muted, fontSize: 14),
        prefixIcon: Icon(Icons.search, size: 19, color: palette.muted),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Clear',
                  onPressed: () {
                    _controller.clear();
                    widget.onChanged('');
                  },
                  icon: Icon(Icons.close, size: 18, color: palette.muted),
                ),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
    );
    return SizedBox(width: widget.width, height: 40, child: field);
  }

  static OutlineInputBorder _edge(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: color, width: 1.5),
      );
}

/// Sort selector shown next to the search box on content screens.
class SortDropdown extends StatelessWidget {
  const SortDropdown({super.key, required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  static const options = <String, String>{
    'default': 'Default',
    'a-z': 'Name (A-Z)',
    'z-a': 'Name (Z-A)',
    'added': 'Recently added',
    'rating': 'Rating',
  };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 16, right: 8),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: options.containsKey(value) ? value : 'default',
          dropdownColor: palette.surfaceRaised,
          borderRadius: BorderRadius.circular(12),
          iconEnabledColor: palette.muted,
          isDense: true,
          // A dropdown takes this style as it is, without the theme's under it.
          style: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          items: [
            for (final entry in options.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: (value) {
            if (value != null) onChanged(value);
          },
        ),
      ),
    );
  }
}
