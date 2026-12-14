import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/l10n/l10n.dart';
import 'package:termote/terminal/bloc/terminal_bloc.dart';
import 'package:termote/terminal/cubit/terminal_settings_cubit.dart';
import 'package:termote/terminal/models/option_key_mode.dart';
import 'package:termote/terminal/tiling/tiling.dart';
import 'package:termote/terminal/widgets/terminal_screen.dart';
import 'package:termote/terminal/widgets/tile_shortcuts.dart';

/// One terminal of the tiled layout, with its own shell: the [TerminalBloc]
/// above it.
///
/// It closes itself in the [TileLayoutCubit] when its shell exits. A shell
/// that could not be opened, or whose connection dropped, stays with a Retry
/// banner instead.
class TerminalTile extends StatelessWidget {
  const new({
    required this.id,
    required this.focusNode,
    this.focused = false,
    this.showFocus = false,
    super.key,
  });

  /// The id of the tile in the [TileLayoutCubit].
  final int id;

  /// The keyboard focus of the terminal.
  final FocusNode focusNode;

  /// Whether this is the focused tile of the [TileLayoutCubit].
  final bool focused;

  /// Whether to highlight the tile when [focused], and dim it otherwise. Off
  /// when it is the only tile.
  final bool showFocus;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<TerminalBloc>();
    final status = context.select<TerminalBloc, TerminalStatus>(
      (bloc) => bloc.state.status,
    );
    final output = context.select<TerminalBloc, Stream<String>?>(
      (bloc) => bloc.state.output,
    );
    final optionKeyMode = context.select<TerminalSettingsCubit, OptionKeyMode>(
      (cubit) => cubit.state.optionKeyMode,
    );
    final colorScheme = Theme.of(context).colorScheme;

    return MultiBlocListener(
      listeners: [
        BlocListener<TerminalBloc, TerminalState>(
          listenWhen: (previous, current) =>
              previous.status != current.status &&
              current.status == TerminalStatus.disconnected &&
              current.closeReason != TerminalCloseReason.connectionLost,
          listener: (context, state) =>
              context.read<TileLayoutCubit>().closeTile(id),
        ),
        BlocListener<TerminalBloc, TerminalState>(
          listenWhen: (previous, current) =>
              previous.status != current.status &&
              current.status == TerminalStatus.connected,
          // A reconnect leaves the focus on the button that started it.
          listener: (context, state) {
            if (focused) focusNode.requestFocus();
          },
        ),
      ],
      child: Listener(
        // A pointer listener, so selecting text still works.
        onPointerDown: (_) => context.read<TileLayoutCubit>().focus(id),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: switch ((showFocus, focused)) {
            (false, _) => const BoxDecoration(),
            (true, true) => BoxDecoration(
              border: Border.all(color: colorScheme.primary, width: 2),
            ),
            (true, false) => BoxDecoration(
              color: colorScheme.scrim.withValues(alpha: 0.3),
            ),
          },
          child: Column(
            children: [
              if (status == TerminalStatus.connecting)
                LinearProgressIndicator(
                  semanticsLabel: context.l10n.terminalConnectingLabel,
                ),
              const TerminalTileBanner(),
              Expanded(
                child: TerminalScreen(
                  // A new shell replaces the stream, dropping what is left
                  // of the old one.
                  output: output ?? const Stream.empty(),
                  onInput: (data) => bloc.add(TerminalInputSent(data)),
                  onResize: (cols, rows) =>
                      bloc.add(TerminalResized(cols: cols, rows: rows)),
                  optionKeyMode: optionKeyMode,
                  shortcuts: tileShortcuts(defaultTargetPlatform),
                  focusNode: focusNode,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tells the user why a tile has no shell, with a way to open a new one.
class TerminalTileBanner extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = context.watch<TerminalBloc>().state;
    final message = switch (state) {
      TerminalState(status: TerminalStatus.error) =>
        l10n.terminalConnectionErrorMessage,
      TerminalState(
        status: TerminalStatus.disconnected,
        closeReason: TerminalCloseReason.connectionLost,
      ) =>
        l10n.terminalConnectionLostMessage,
      _ => null,
    };
    if (message == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onErrorContainer,
                ),
              ),
            ),
            TextButton(
              key: const Key('terminalTileBanner_retry_button'),
              onPressed: () => context.read<TerminalBloc>().add(
                const TerminalConnectRequested(),
              ),
              child: Text(l10n.terminalRetryButton),
            ),
          ],
        ),
      ),
    );
  }
}
