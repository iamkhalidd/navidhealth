import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navid_ui/navid_ui.dart' show showDemoNote;

import '../app/tokens.dart';
import '../data/demo_data.dart';

export 'package:navid_ui/navid_ui.dart'
    show NavidMark, PulseDot, SectionTitle, Tag, TagTone, showDemoNote;

class DoctorAvatar extends StatelessWidget {
  const DoctorAvatar({
    super.key,
    required this.doctor,
    this.size = 52,
    this.online,
  });
  final Doctor doctor;
  final double size;

  /// Shows the green "online" dot. Defaults to the doctor's availability.
  final bool? online;

  @override
  Widget build(BuildContext context) {
    final showDot = online ?? doctor.availableNow;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: NavidColors.mintStrong,
              borderRadius: BorderRadius.circular(size * 0.32),
            ),
            child: Text(
              doctor.initials,
              style: jakarta(
                size * 0.34,
                FontWeight.w600,
                color: NavidColors.forest,
              ),
            ),
          ),
          if (showDot)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: size * 0.3,
                height: size * 0.3,
                decoration: BoxDecoration(
                  color: NavidColors.lime,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class RatingText extends StatelessWidget {
  const RatingText({super.key, required this.doctor});
  final Doctor doctor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Symbols.star_rounded,
          fill: 1,
          size: 16,
          color: Color(0xFFE0A100),
        ),
        const SizedBox(width: 4),
        Text(
          '${doctor.rating} · ${doctor.reviews} reviews',
          style: jakarta(13, FontWeight.w600, color: NavidColors.muted),
        ),
      ],
    );
  }
}

Future<void> showEmergencySheet(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(
        Symbols.emergency_rounded,
        color: NavidColors.danger,
        size: 32,
      ),
      title: const Text('Is this an emergency?'),
      content: const Text(
        'Navid is not for emergencies. If you have severe chest pain, trouble '
        'breathing or heavy bleeding, call emergency services now.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Not now'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: NavidColors.danger),
          onPressed: () {
            Navigator.pop(context);
            showDemoNote(
              context,
              'Calling is not connected in the demo. Dial 112.',
            );
          },
          icon: const Icon(Symbols.call_rounded),
          label: const Text('Call 112'),
        ),
      ],
    ),
  );
}
