import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/playlist_bloc.dart';
import 'common.dart';

/// Tells the viewer when refreshing the active playlist fails, on whichever
/// screen they are by then.
///
/// It sits above the screens because the refresh at launch outlives the splash:
/// the home screen is already up when the provider's answer arrives.
class RefreshFailureNotice extends StatelessWidget {
  const RefreshFailureNotice({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => BlocListener<PlaylistBloc, PlaylistState>(
        listenWhen: (previous, current) =>
            previous.error != current.error && current.error != null,
        listener: (context, _) => showRefreshFailed(context),
        child: child,
      );
}
