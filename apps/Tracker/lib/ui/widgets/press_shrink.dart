import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Makes a button slightly smaller while it is pressed. [builder] must give
/// the controller to its button.
class PressShrink extends StatefulWidget {
  const PressShrink({super.key, required this.builder});

  final Widget Function(WidgetStatesController states) builder;

  @override
  State<PressShrink> createState() => _PressShrinkState();
}

class _PressShrinkState extends State<PressShrink> {
  final _states = WidgetStatesController();
  bool _pressed = false;

  /// What is drawn. It stays small until the shrink has been seen, because a
  /// quick tap is over before the first frame of it.
  bool _small = false;
  bool _shrinking = false;

  @override
  void initState() {
    super.initState();
    _states.addListener(_onStates);
  }

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  void _onStates() {
    if (_states.value.contains(WidgetState.pressed) == _pressed) return;
    // A button that gets disabled lets go while it is being built, when
    // nothing may ask for another build.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onStates();
      });
      return;
    }
    setState(() {
      _pressed = !_pressed;
      if (_pressed && !_small) {
        _small = true;
        _shrinking = true;
      } else if (!_shrinking) {
        _small = _pressed;
      }
    });
  }

  void _onShrunk() {
    if (!_shrinking) return;
    setState(() {
      _shrinking = false;
      _small = _pressed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      scale: (still ? _pressed : _small) ? 0.96 : 1,
      duration: still ? Duration.zero : const Duration(milliseconds: 100),
      curve: Curves.easeOut,
      onEnd: _onShrunk,
      child: widget.builder(_states),
    );
  }
}
