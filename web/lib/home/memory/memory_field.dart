import 'package:containers_repository/containers_repository.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:termote/home/memory/memory_input.dart';
import 'package:termote/l10n/l10n.dart';

/// A text field for a memory limit, with presets to pick from.
///
/// The field shows [value], and reports edits through [onChanged]: picking a
/// preset reports it formatted, e.g. `2 GB`.
class MemoryField extends StatefulWidget {
  const new({
    required this.value,
    required this.limits,
    required this.onChanged,
    required this.helperText,
    this.error,
    this.enabled = true,
    this.onSubmitted,
    this.autofocus = false,
    super.key,
  });

  final String value;
  final MemoryLimits limits;
  final ValueChanged<String> onChanged;
  final String helperText;

  /// Why [value] is not accepted, shown under the field.
  final MemoryInputError? error;
  final bool enabled;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  @override
  State<MemoryField> createState() => _MemoryFieldState();
}

class _MemoryFieldState extends State<MemoryField> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(MemoryField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follows values set from outside the field, e.g. a picked preset or a
    // default loaded from the server.
    if (widget.value != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final limits = widget.limits;
    final selected = MemorySize.parse(widget.value);
    final presets = memoryPresets.where(limits.accepts);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('memoryField_textField'),
          controller: _controller,
          enabled: widget.enabled,
          autofocus: widget.autofocus,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: l10n.memoryFieldLabel,
            helperText: widget.helperText,
            helperMaxLines: 2,
            errorText: switch (widget.error) {
              null => null,
              MemoryInputError.invalid => l10n.memoryFieldInvalid,
              MemoryInputError.tooSmall => l10n.memoryFieldTooSmall(
                MemorySize.format(limits.min),
              ),
              MemoryInputError.tooLarge => l10n.memoryFieldTooLarge(
                MemorySize.format(limits.max),
              ),
            },
            errorMaxLines: 2,
          ),
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in presets)
              ChoiceChip(
                key: Key('memoryField_preset_$preset'),
                label: Text(MemorySize.format(preset)),
                selected: preset == selected,
                onSelected: widget.enabled
                    ? (_) => widget.onChanged(MemorySize.format(preset))
                    : null,
              ),
          ],
        ),
      ],
    );
  }
}
