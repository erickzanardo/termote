import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/home/home.dart';
import 'package:termote/l10n/l10n.dart';
import 'package:termote/terminal/bloc/terminal_bloc.dart';
import 'package:termote/terminal/cubit/terminal_settings_cubit.dart';
import 'package:termote/terminal/leave_guard/leave_guard.dart';
import 'package:termote/terminal/models/option_key_mode.dart';
import 'package:termote/terminal/tiling/tiling.dart';
import 'package:termote/terminal/widgets/terminal_screen.dart';
import 'package:termote/terminal/widgets/terminal_tile.dart';
import 'package:termote/terminal/widgets/tile_shortcuts.dart';

class TerminalPage extends StatelessWidget {
  const new({
    required this.containerId,
    required this.leaveGuard,
    this.containerName,
    super.key,
  });

  /// Path relative to the home route: `/containers/:id/terminal`.
  static const path = 'containers/:id/terminal';

  /// Query parameter with the container name, shown in the app bar.
  static const nameParameter = 'name';

  /// Location of the terminal page for the container with [containerId].
  ///
  /// The [name] is only shown, so it travels in the URL to survive a reload.
  static String location(String containerId, {String? name}) => Uri(
    path: '/containers/${Uri.encodeComponent(containerId)}/terminal',
    queryParameters: name == null ? null : {nameParameter: name},
  ).toString();

  final String containerId;

  /// The name of the container; its id is shown when unknown.
  final String? containerName;

  /// Told whether a shell is connected, so leaving asks first.
  final TerminalLeaveGuard leaveGuard;

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => TileLayoutCubit()),
        BlocProvider(
          create: (context) {
            final cubit = TerminalSettingsCubit(
              preferences: context.read<SharedPreferencesAsync>(),
            );
            unawaited(cubit.load());
            return cubit;
          },
        ),
      ],
      child: TerminalPageView(
        containerId: containerId,
        leaveGuard: leaveGuard,
        title: containerName ?? containerId,
      ),
    );
  }
}

/// The smallest tile a split may leave, in columns and rows.
const minTileColumns = 20;
const minTileRows = 5;

/// The terminals of the [TileLayoutCubit] layout, each with its own shell.
///
/// The page owns each tile's [TerminalBloc] and keyboard focus, so the app
/// bar can act on the focused tile, and keeps the keyboard focus on the
/// tile the cubit says is focused.
class TerminalPageView extends StatefulWidget {
  const new({
    required this.containerId,
    required this.title,
    required this.leaveGuard,
    super.key,
  });

  /// The container the shells run in.
  final String containerId;

  /// The container name shown in the app bar.
  final String title;

  /// Told whether a shell is connected, so leaving asks first.
  final TerminalLeaveGuard leaveGuard;

  @override
  State<TerminalPageView> createState() => _TerminalPageViewState();
}

/// What a tile owns for its whole life.
class _Tile {
  new({
    required this.bloc,
    required this.focusNode,
    required VoidCallback onStateChanged,
  }) : _subscription = bloc.stream.listen((_) => onStateChanged());

  final TerminalBloc bloc;
  final FocusNode focusNode;
  final StreamSubscription<TerminalState> _subscription;

  /// Whether its shell is connected, so leaving would end it.
  bool get connected => bloc.state.status == TerminalStatus.connected;

  /// Closes its shell; its [focusNode] is left to the caller.
  void close() {
    unawaited(_subscription.cancel());
    unawaited(bloc.close());
  }

  void dispose() {
    close();
    focusNode.dispose();
  }
}

class _TerminalPageViewState extends State<TerminalPageView> {
  final _tiles = <int, _Tile>{};
  late TileLayoutState _layout;

  @override
  void initState() {
    super.initState();
    _syncTiles(context.read<TileLayoutCubit>().state);
  }

  /// Opens a shell for each new tile and closes those of the removed ones,
  /// then gives the keyboard focus to the focused tile.
  void _syncTiles(TileLayoutState layout) {
    _layout = layout;
    final ids = layout.layout?.rects().keys.toSet() ?? const <int>{};
    final removed = [
      for (final MapEntry(:key, :value) in _tiles.entries)
        if (!ids.contains(key)) value,
    ];
    _tiles.removeWhere((id, _) => !ids.contains(id));
    for (final tile in removed) {
      tile.close();
      // Its terminal still holds the focus node until the next frame.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => tile.focusNode.dispose(),
      );
    }
    for (final id in ids) {
      _tiles.putIfAbsent(
        id,
        () => _Tile(
          bloc: TerminalBloc(
            terminalRepository: context.read<TerminalRepository>(),
            containerId: widget.containerId,
          )..add(const TerminalConnectRequested()),
          focusNode: FocusNode(debugLabel: 'terminal $id'),
          onStateChanged: _reportConnected,
        ),
      );
    }
    _reportConnected();
    _focusTerminal();
  }

  /// Tells the leave guard whether leaving would end a connected shell.
  void _reportConnected() => widget.leaveGuard.setConnected(
    this,
    connected: _tiles.values.any((tile) => tile.connected),
  );

  /// Gives the keyboard focus to the focused tile, once it is on screen.
  void _focusTerminal() => _tiles[_layout.focusedId]?.focusNode.requestFocus();

  /// Splits the focused tile along [axis], unless that leaves a tile smaller
  /// than [minTileColumns] × [minTileRows] in an area of [size].
  void _split(TileAxis axis, Size size) {
    final TileLayoutState(:layout, :focusedId) = _layout;
    if (layout == null || focusedId == null) return;
    final cell = terminalCellSize(MediaQuery.textScalerOf(context));
    // Any id not in the layout will do to try the split.
    final rects = layout.split(focusedId, axis, newId: -1).rects().values;
    final fits = rects.every(
      (rect) =>
          rect.width * size.width >= minTileColumns * cell.width &&
          rect.height * size.height >= minTileRows * cell.height,
    );
    if (fits) {
      context.read<TileLayoutCubit>().split(axis);
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(context.l10n.terminalSplitTooSmallMessage)),
      );
  }

  @override
  void dispose() {
    for (final tile in _tiles.values) {
      tile.dispose();
    }
    widget.leaveGuard.setConnected(this, connected: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final focusedBloc = _tiles[_layout.focusedId]?.bloc;

    return BlocListener<TileLayoutCubit, TileLayoutState>(
      listener: (context, state) => setState(() => _syncTiles(state)),
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const Key('terminalPageView_back_iconButton'),
            tooltip: l10n.terminalBackTooltip,
            icon: const Icon(Icons.arrow_back),
            onPressed: () => widget.leaveGuard.leave(
              context,
              () => context.go(HomePage.path),
            ),
          ),
          title: Text(l10n.terminalPageTitle(widget.title)),
          actions: [
            if (focusedBloc == null)
              IconButton(
                key: const Key('terminalPageView_reconnect_iconButton'),
                tooltip: l10n.terminalReconnectTooltip,
                icon: const Icon(Icons.refresh),
                onPressed: context.read<TileLayoutCubit>().reset,
              )
            else
              BlocBuilder<TerminalBloc, TerminalState>(
                bloc: focusedBloc,
                buildWhen: (previous, current) =>
                    previous.status != current.status,
                builder: (context, state) => IconButton(
                  key: const Key('terminalPageView_reconnect_iconButton'),
                  tooltip: l10n.terminalReconnectTooltip,
                  icon: const Icon(Icons.refresh),
                  onPressed: state.status == TerminalStatus.connecting
                      ? null
                      : () => focusedBloc.add(const TerminalConnectRequested()),
                ),
              ),
            TerminalMenuButton(onClosed: _focusTerminal),
          ],
        ),
        body: switch (_layout) {
          TileLayoutState(:final layout?, :final focusedId) => LayoutBuilder(
            builder: (context, constraints) => Actions(
              actions: {
                SplitTileIntent: CallbackAction<SplitTileIntent>(
                  onInvoke: (intent) =>
                      _split(intent.axis, constraints.biggest),
                ),
                FocusTileIntent: CallbackAction<FocusTileIntent>(
                  onInvoke: (intent) => context
                      .read<TileLayoutCubit>()
                      .focusDirection(intent.direction),
                ),
              },
              child: _TileStack(
                rects: layout.rects(),
                size: constraints.biggest,
                tiles: {
                  for (final MapEntry(key: id, value: tile) in _tiles.entries)
                    id: BlocProvider.value(
                      value: tile.bloc,
                      child: TerminalTile(
                        id: id,
                        focusNode: tile.focusNode,
                        focused: id == focusedId,
                        showFocus: _tiles.length > 1,
                      ),
                    ),
                },
              ),
            ),
          ),
          _ => const Align(
            alignment: Alignment.topCenter,
            child: TerminalSessionEndedBanner(),
          ),
        },
      ),
    );
  }
}

/// Draws the tiles at their [rects] in an area of [size], with a thin
/// divider on the edges they share.
///
/// The tiles are a flat [Stack] keyed by tile id: a tile never changes parent
/// when the layout changes, so its terminal and scrollback survive splits
/// and closes.
class _TileStack extends StatelessWidget {
  const new({required this.rects, required this.size, required this.tiles});

  final Map<int, TileRect> rects;
  final Size size;

  /// The widget of each tile, by id.
  final Map<int, Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final divider = Theme.of(context).colorScheme.outlineVariant;
    return Stack(
      children: [
        for (final MapEntry(key: id, value: rect) in rects.entries)
          if (tiles[id] case final tile?)
            Positioned(
              key: ValueKey(id),
              left: rect.left * size.width,
              top: rect.top * size.height,
              width: rect.width * size.width,
              height: rect.height * size.height,
              child: tile,
            ),
        // Every shared edge is the left or top edge of a tile.
        for (final rect in rects.values) ...[
          if (rect.left > 0)
            Positioned(
              left: rect.left * size.width - 0.5,
              top: rect.top * size.height,
              width: 1,
              height: rect.height * size.height,
              child: ColoredBox(color: divider),
            ),
          if (rect.top > 0)
            Positioned(
              left: rect.left * size.width,
              top: rect.top * size.height - 0.5,
              width: rect.width * size.width,
              height: 1,
              child: ColoredBox(color: divider),
            ),
        ],
      ],
    );
  }
}

/// Shown once the last tile's shell has ended, with a way to start over.
class TerminalSessionEndedBanner extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return MaterialBanner(
      content: Text(l10n.terminalSessionEndedMessage),
      actions: [
        TextButton(
          key: const Key('terminalSessionEndedBanner_reconnect_button'),
          onPressed: context.read<TileLayoutCubit>().reset,
          child: Text(l10n.terminalReconnectButton),
        ),
      ],
    );
  }
}

enum _TerminalMenuItem { keyboardShortcuts }

/// Overflow menu with the terminal settings and keyboard shortcuts.
class TerminalMenuButton extends StatelessWidget {
  const new({this.onClosed, super.key});

  /// Called once the menu closes, whether an item was picked or not, and
  /// once a dialog it opened closes.
  final VoidCallback? onClosed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.watch<TerminalSettingsCubit>();
    final optionKeyMode = cubit.state.optionKeyMode;
    String optionKeyModeLabel(OptionKeyMode mode) => switch (mode) {
      OptionKeyMode.compose => l10n.terminalOptionComposeLabel,
      OptionKeyMode.leftMeta => l10n.terminalLeftOptionMetaLabel,
      OptionKeyMode.bothMeta => l10n.terminalBothOptionsMetaLabel,
    };
    // Picks an OptionKeyMode or a _TerminalMenuItem.
    return PopupMenuButton<Object>(
      key: const Key('terminalMenuButton_popupMenuButton'),
      tooltip: l10n.terminalMenuTooltip,
      onSelected: (item) async {
        if (item is OptionKeyMode) {
          unawaited(cubit.setOptionKeyMode(item));
        } else {
          await showDialog<void>(
            context: context,
            builder: (_) => const KeyboardShortcutsDialog(),
          );
        }
        onClosed?.call();
      },
      onCanceled: onClosed,
      itemBuilder: (context) => [
        // Alt is always Meta elsewhere; only Option has a choice.
        if (defaultTargetPlatform == TargetPlatform.macOS) ...[
          PopupMenuItem(
            key: const Key('terminalMenuButton_optionKey_header'),
            enabled: false,
            child: Text(l10n.terminalOptionKeyHeader),
          ),
          for (final mode in OptionKeyMode.values)
            CheckedPopupMenuItem(
              key: Key('terminalMenuButton_optionKey_${mode.name}_menuItem'),
              value: mode,
              checked: mode == optionKeyMode,
              child: Text(optionKeyModeLabel(mode)),
            ),
          const PopupMenuDivider(),
        ],
        PopupMenuItem(
          key: const Key('terminalMenuButton_keyboardShortcuts_menuItem'),
          value: _TerminalMenuItem.keyboardShortcuts,
          child: Text(l10n.terminalKeyboardShortcutsLabel),
        ),
      ],
    );
  }
}

/// Lists the tiling shortcuts of this platform.
class KeyboardShortcutsDialog extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    String label(TileIntent intent) => switch (intent) {
      SplitTileIntent(axis: TileAxis.row) => l10n.terminalSplitRowShortcutLabel,
      SplitTileIntent(axis: TileAxis.column) =>
        l10n.terminalSplitColumnShortcutLabel,
      FocusTileIntent(direction: TileDirection.left) =>
        l10n.terminalFocusLeftShortcutLabel,
      FocusTileIntent(direction: TileDirection.down) =>
        l10n.terminalFocusDownShortcutLabel,
      FocusTileIntent(direction: TileDirection.up) =>
        l10n.terminalFocusUpShortcutLabel,
      FocusTileIntent(direction: TileDirection.right) =>
        l10n.terminalFocusRightShortcutLabel,
    };

    return AlertDialog(
      title: Text(l10n.terminalKeyboardShortcutsLabel),
      content: Table(
        columnWidths: const {
          0: IntrinsicColumnWidth(),
          1: IntrinsicColumnWidth(),
        },
        children: [
          for (final MapEntry(key: activator, value: intent) in tileShortcuts(
            defaultTargetPlatform,
          ).entries)
            TableRow(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 24, bottom: 8),
                  child: Text(label(intent)),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    describeShortcut(activator),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFamily: terminalFontFamily,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('keyboardShortcutsDialog_close_button'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
}
