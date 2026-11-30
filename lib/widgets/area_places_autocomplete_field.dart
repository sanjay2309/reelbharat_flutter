import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../core/theme/theme_ext.dart';
import '../utils/google_places_geo_utils.dart';

/// Area search with Google Places (via our backend) — suggestions only after
/// [minChars] typed.
class AreaPlacesAutocompleteField extends StatefulWidget {
  const AreaPlacesAutocompleteField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.decoration,
    required this.city,
    required this.state,
    this.bias,
    this.minChars = 2,
    this.debounceMs = 300,
    this.onSelected,
    this.onRejected,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final InputDecoration decoration;
  final String city;
  final String state;
  final AreaGeoBias? bias;
  final int minChars;
  final int debounceMs;
  final ValueChanged<String>? onSelected;
  final VoidCallback? onRejected;

  @override
  State<AreaPlacesAutocompleteField> createState() =>
      _AreaPlacesAutocompleteFieldState();
}

class _AreaPlacesAutocompleteFieldState
    extends State<AreaPlacesAutocompleteField> {
  Timer? _debounce;
  int _requestGen = 0;
  bool _loading = false;
  List<PlaceSuggestion> _suggestions = const [];
  bool _showList = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    widget.focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant AreaPlacesAutocompleteField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.city != widget.city ||
        oldWidget.state != widget.state ||
        oldWidget.bias != widget.bias) {
      _clearSuggestions();
      _scheduleFetch(immediate: true);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.controller.removeListener(_onTextChanged);
    widget.focusNode.removeListener(_onFocusChanged);
    super.dispose();
  }

  void _onFocusChanged() {
    if (!widget.focusNode.hasFocus) {
      setState(() => _showList = false);
    } else if (_suggestions.isNotEmpty) {
      setState(() => _showList = true);
    }
  }

  void _onTextChanged() {
    _scheduleFetch();
  }

  void _clearSuggestions() {
    _debounce?.cancel();
    if (!mounted) return;
    setState(() {
      _suggestions = const [];
      _loading = false;
      _showList = false;
    });
  }

  void _scheduleFetch({bool immediate = false}) {
    _debounce?.cancel();
    final text = widget.controller.text.trim();
    if (text.length < widget.minChars) {
      _clearSuggestions();
      return;
    }
    if (immediate) {
      unawaited(_fetch(text));
      return;
    }
    _debounce = Timer(
      Duration(milliseconds: widget.debounceMs),
      () => unawaited(_fetch(text)),
    );
  }

  Future<void> _fetch(String text) async {
    final gen = ++_requestGen;
    if (!mounted) return;
    setState(() => _loading = true);

    final raw = await fetchPlacesAutocomplete(
      input: text,
      bias: widget.bias,
      minChars: widget.minChars,
    );

    final filtered = raw
        .where(
          (s) => placePredictionMatchesCityState(
            description: s.description,
            city: widget.city,
            state: widget.state,
            bias: widget.bias,
          ),
        )
        .toList(growable: false);

    if (!mounted || gen != _requestGen) return;
    setState(() {
      _loading = false;
      _suggestions = filtered;
      _showList = widget.focusNode.hasFocus && filtered.isNotEmpty;
    });
  }

  void _pick(PlaceSuggestion s) {
    if (!placePredictionMatchesCityState(
      description: s.description,
      city: widget.city,
      state: widget.state,
      bias: widget.bias,
    )) {
      widget.onRejected?.call();
      return;
    }
    final d = s.description.trim();
    widget.controller.text = d;
    widget.controller.selection = TextSelection.fromPosition(
      TextPosition(offset: d.length),
    );
    setState(() {
      _suggestions = const [];
      _showList = false;
    });
    widget.focusNode.unfocus();
    widget.onSelected?.call(d);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.controller,
          focusNode: widget.focusNode,
          decoration: widget.decoration,
          style: TextStyle(fontSize: 14.sp, color: context.themeFg),
        ),
        if (_loading) ...[
          SizedBox(height: 6.h),
          SizedBox(
            width: 16.w,
            height: 16.w,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
        if (_showList && _suggestions.isNotEmpty) ...[
          SizedBox(height: 4.h),
          Material(
            elevation: 2,
            color: context.themeSurface,
            borderRadius: BorderRadius.circular(12.r),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 220.h),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _suggestions.length,
                separatorBuilder: (context, _) => Divider(
                  height: 1,
                  color: context.themeOutline.withValues(alpha: 0.5),
                ),
                itemBuilder: (context, index) {
                  final s = _suggestions[index];
                  return InkWell(
                    onTap: () => _pick(s),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12.w,
                        vertical: 10.h,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 18.sp,
                            color: context.themeMutedFg,
                          ),
                          SizedBox(width: 8.w),
                          Expanded(
                            child: Text(
                              s.description,
                              style: TextStyle(
                                fontSize: 13.sp,
                                color: context.themeFg,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}
