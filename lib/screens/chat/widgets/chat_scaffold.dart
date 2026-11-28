import 'package:flutter/material.dart';

/// Keeps the chat list under the toolbar and composer while reporting their
/// measured heights in the body's MediaQuery padding.
class ChatScaffold extends StatelessWidget {
  const ChatScaffold({
    super.key,
    required this.appBar,
    required this.composer,
    required this.body,
  });

  final PreferredSizeWidget appBar;
  final Widget composer;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Size the whole scaffold above the keyboard. This keeps extendBody
      // active and anchors the composer above the IME.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          extendBodyBehindAppBar: true,
          extendBody: true,
          appBar: appBar,
          body: body,
          bottomNavigationBar: composer,
        ),
      ),
    );
  }
}
