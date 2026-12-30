import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

enum Logo {
  dark('Dark Logo', 'assets/logo_dark.png', Color(0xFF0E0F13)),
  light('Light Logo', 'assets/logo_light.png', Color(0xFFF5F6FA));

  const Logo(this.label, this.asset, this.background);
  final String label, asset;
  final Color background;
}

const _key = 'startup_logo';

/// The logo always matches the selected theme.
final logoProvider =
    Provider<Logo>((ref) => ref.watch(themeProvider).light ? Logo.light : Logo.dark);

/// The choice saved by earlier versions.
Future<Logo> loadLogo() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_key) == Logo.light.name ? Logo.light : Logo.dark;
  } catch (e) {
    debugPrint('Could not read logo choice: $e');
    return Logo.dark;
  }
}

/// Shows the splash once, then replaces it with [child].
class Startup extends ConsumerStatefulWidget {
  const Startup({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<Startup> createState() => _StartupState();
}

class _StartupState extends ConsumerState<Startup> with SingleTickerProviderStateMixin {
  late final Logo logo = ref.read(logoProvider);
  late final AnimationController controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
      animationBehavior: AnimationBehavior.preserve);
  late final Animation<double> fade = TweenSequence<double>([
    TweenSequenceItem(
        tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Curves.easeOut)), weight: 3),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 4),
    TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.easeIn)), weight: 3),
  ]).animate(controller);
  bool started = false, done = false;

  @override
  void initState() {
    super.initState();
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) setState(() => done = true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (started) return;
    started = true;
    // Start once the image is ready, so the fade is not skipped.
    precacheImage(AssetImage(logo.asset), context, onError: (e, s) => debugPrint('$e'))
        .then((_) {
      if (mounted) controller.forward();
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (done) return widget.child;
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: logo.background,
      body: LayoutBuilder(builder: (_, box) {
        final side = (box.biggest.shortestSide * 0.4).clamp(128.0, 360.0);
        return Center(
          child: FadeTransition(
            opacity: still ? const AlwaysStoppedAnimation(1.0) : fade,
            child: Image.asset(logo.asset,
                width: side,
                height: side,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                semanticLabel: 'Harmonica',
                errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          ),
        );
      }),
    );
  }
}

/// The header logo.
class LogoSelector extends ConsumerWidget {
  const LogoSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Image.asset(ref.watch(logoProvider).asset,
      width: 44,
      height: 44,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Harmonica');
}
