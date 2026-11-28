import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../styles/app_styles.dart';
import '../../styles/tablet_layout.dart';

class AuthScreenLayout extends StatelessWidget {
  const AuthScreenLayout({super.key, required this.formBuilder});

  final Widget Function(bool tablet, bool showBrand) formBuilder;

  @override
  Widget build(BuildContext context) {
    final tablet = TabletLayout.fits(MediaQuery.sizeOf(context));
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showBrandAside = tablet && constraints.maxWidth >= 920;
          final radius = BorderRadius.circular(context.xaneoRadius(28));
          return CustomScrollView(
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: tablet ? 40 : 32,
                    vertical: tablet ? 24 : 0,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: showBrandAside ? 896 : double.infinity,
                      ),
                      child: Row(
                        children: [
                          if (showBrandAside)
                            const Expanded(
                              child: Padding(
                                padding: EdgeInsetsDirectional.only(end: 40),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AuthBrandMark(size: 88),
                                    SizedBox(height: 18),
                                    Text('Xaneo', style: AppStyles.titleGiant),
                                  ],
                                ),
                              ),
                            ),
                          Expanded(
                            key: const ValueKey('auth-form-column'),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: tablet ? 488 : double.infinity,
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: tablet ? context.xaneoSurface : null,
                                    borderRadius: radius,
                                    border: tablet
                                        ? Border.all(
                                            color: context.xaneoDivider)
                                        : null,
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.all(tablet ? 32 : 0),
                                    child: formBuilder(tablet, !showBrandAside),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class AuthBrandMark extends StatelessWidget {
  const AuthBrandMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/images/logo.png',
        height: size,
        width: size,
        color: context.xaneoTextPrimary,
        colorBlendMode: BlendMode.srcIn,
        errorBuilder: (_, __, ___) => FaIcon(
          FontAwesomeIcons.comments,
          color: context.xaneoTextPrimary,
          size: size * .83,
        ),
      );
}
