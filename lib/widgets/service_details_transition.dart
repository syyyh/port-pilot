import 'package:fluent_ui/fluent_ui.dart';

class ServiceDetailsTransition extends StatefulWidget {
  const ServiceDetailsTransition({
    super.key,
    required this.list,
    required this.details,
    required this.wide,
    required this.panelWidth,
  });
  final Widget list;
  final Widget? details;
  final bool wide;
  final double panelWidth;

  @override
  State<ServiceDetailsTransition> createState() =>
      _ServiceDetailsTransitionState();
}

class _ServiceDetailsTransitionState extends State<ServiceDetailsTransition>
    with SingleTickerProviderStateMixin {
  late final animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 180),
  )..addStatusListener(onStatus);
  late final progress = CurvedAnimation(
    parent: animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  Widget? retainedDetails;
  bool? reducedMotion;

  @override
  void initState() {
    super.initState();
    retainedDetails = widget.details;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion != reduced) {
      reducedMotion = reduced;
      animate();
    }
  }

  @override
  void didUpdateWidget(covariant ServiceDetailsTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.details != null) retainedDetails = widget.details;
    if ((oldWidget.details == null) != (widget.details == null)) animate();
  }

  void animate() {
    final opening = widget.details != null;
    if (reducedMotion == true) {
      animation.value = opening ? 1 : 0;
      if (!opening) retainedDetails = null;
    } else if (opening) {
      animation.forward();
    } else {
      animation.reverse();
    }
  }

  void onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        widget.details == null &&
        mounted) {
      setState(() => retainedDetails = null);
    }
  }

  @override
  void dispose() {
    progress.dispose();
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (context, child) {
      final details = retainedDetails;
      if (details == null) return widget.list;
      final sheet = IgnorePointer(
        ignoring: widget.details == null,
        child: ExcludeSemantics(
          excluding: widget.details == null,
          child: FadeTransition(
            key: const ValueKey('details-fade'),
            opacity: progress,
            child: SlideTransition(
              key: const ValueKey('details-slide'),
              position: Tween<Offset>(
                begin: const Offset(0.08, 0),
                end: Offset.zero,
              ).animate(progress),
              child: details,
            ),
          ),
        ),
      );
      if (widget.wide) {
        return Row(
          key: const ValueKey('details-layout-split'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: widget.list),
            SizedBox(
              key: const ValueKey('details-reveal'),
              width: (widget.panelWidth + 16) * progress.value,
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.centerRight,
                  minWidth: widget.panelWidth + 16,
                  maxWidth: widget.panelWidth + 16,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: sheet,
                  ),
                ),
              ),
            ),
          ],
        );
      }
      return Stack(
        key: const ValueKey('details-layout-single'),
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: widget.details != null && animation.isCompleted,
            child: IgnorePointer(
              ignoring: true,
              child: ExcludeSemantics(child: widget.list),
            ),
          ),
          ClipRect(child: sheet),
        ],
      );
    },
  );
}
