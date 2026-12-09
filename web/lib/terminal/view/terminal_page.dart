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
import 'package:termote/terminal/widgets/terminal_screen.dart';

class TerminalPage extends StatelessWidget {
  const new({required this.containerId, this.containerName, super.key});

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

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) => TerminalBloc(
            terminalRepository: context.read<TerminalRepository>(),
            containerId: containerId,
          )..add(const TerminalConnectRequested()),
        ),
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
      child: TerminalPageView(title: containerName ?? containerId),
    );
  }
}

class TerminalPageView extends StatefulWidget {
  const new({required this.title, super.key});

  /// The container name shown in the app bar.
  final String title;

  @override
  State<TerminalPageView> createState() => _TerminalPageViewState();
}

class _TerminalPageViewState extends State<TerminalPageView> {
  final _focusNode = FocusNode(debugLabel: 'terminal');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bloc = context.read<TerminalBloc>();
    final status = context.select<TerminalBloc, TerminalStatus>(
      (bloc) => bloc.state.status,
    );
    final output = context.select<TerminalBloc, Stream<String>?>(
      (bloc) => bloc.state.output,
    );
    final optionAsMeta = context.select<TerminalSettingsCubit, bool>(
      (cubit) => cubit.state.optionAsMeta,
    );

    return BlocListener<TerminalBloc, TerminalState>(
      listenWhen: (previous, current) =>
          previous.status != current.status &&
          current.status == TerminalStatus.connected,
      // A reconnect leaves the focus on the button that started it.
      listener: (context, state) => _focusNode.requestFocus(),
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const Key('terminalPageView_back_iconButton'),
            tooltip: l10n.terminalBackTooltip,
            icon: const Icon(Icons.arrow_back),
            onPressed: () => context.go(HomePage.path),
          ),
          title: Text(l10n.terminalPageTitle(widget.title)),
          actions: [
            IconButton(
              key: const Key('terminalPageView_reconnect_iconButton'),
              tooltip: l10n.terminalReconnectTooltip,
              icon: const Icon(Icons.refresh),
              onPressed: status == TerminalStatus.connecting
                  ? null
                  : () => bloc.add(const TerminalConnectRequested()),
            ),
            // Alt is always Meta elsewhere; only Option has a choice.
            if (defaultTargetPlatform == TargetPlatform.macOS)
              TerminalMenuButton(onClosed: _focusNode.requestFocus),
          ],
          bottom: status == TerminalStatus.connecting
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(4),
                  child: LinearProgressIndicator(
                    semanticsLabel: l10n.terminalConnectingLabel,
                  ),
                )
              : null,
        ),
        body: Column(
          children: [
            const TerminalStatusBanner(),
            Expanded(
              child: TerminalScreen(
                // A new shell replaces the stream, dropping what is left of
                // the old one.
                output: output ?? const Stream.empty(),
                onInput: (data) => bloc.add(TerminalInputSent(data)),
                onResize: (cols, rows) =>
                    bloc.add(TerminalResized(cols: cols, rows: rows)),
                optionAsMeta: optionAsMeta,
                focusNode: _focusNode,
                autofocus: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the user why there is no shell, with a way to open a new one.
class TerminalStatusBanner extends StatelessWidget {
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
      TerminalState(status: TerminalStatus.disconnected) =>
        l10n.terminalSessionEndedMessage,
      _ => null,
    };
    if (message == null) return const SizedBox.shrink();

    return MaterialBanner(
      content: Text(message),
      actions: [
        TextButton(
          key: const Key('terminalStatusBanner_reconnect_button'),
          onPressed: () => context.read<TerminalBloc>().add(
            const TerminalConnectRequested(),
          ),
          child: Text(l10n.terminalReconnectButton),
        ),
      ],
    );
  }
}

/// Overflow menu with the terminal settings.
class TerminalMenuButton extends StatelessWidget {
  const new({this.onClosed, super.key});

  /// Called once the menu closes, whether an item was picked or not.
  final VoidCallback? onClosed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.watch<TerminalSettingsCubit>();
    final optionAsMeta = cubit.state.optionAsMeta;
    return PopupMenuButton<bool>(
      key: const Key('terminalMenuButton_popupMenuButton'),
      tooltip: l10n.terminalMenuTooltip,
      onSelected: (enabled) {
        unawaited(cubit.setOptionAsMeta(enabled: enabled));
        onClosed?.call();
      },
      onCanceled: onClosed,
      itemBuilder: (context) => [
        CheckedPopupMenuItem(
          key: const Key('terminalMenuButton_optionAsMeta_menuItem'),
          value: !optionAsMeta,
          checked: optionAsMeta,
          child: Text(l10n.terminalOptionAsMetaLabel),
        ),
      ],
    );
  }
}
