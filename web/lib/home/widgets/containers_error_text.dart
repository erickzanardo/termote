import 'package:material_ui/material_ui.dart';
import 'package:termote/home/bloc/containers_bloc.dart';
import 'package:termote/l10n/l10n.dart';

/// Describes a [ContainersError] to the user.
class ContainersErrorText extends StatelessWidget {
  const new(this.error, {super.key, this.style, this.textAlign});

  final ContainersError error;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Text(
      switch (error) {
        ContainersError.network => l10n.containersNetworkError,
        ContainersError.unauthorized => l10n.containersUnauthorizedError,
        ContainersError.notFound => l10n.containersNotFoundError,
        ContainersError.unknown => l10n.containersUnknownError,
      },
      style: style,
      textAlign: textAlign,
    );
  }
}
