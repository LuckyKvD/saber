import 'package:material_ui/material_ui.dart';
import 'package:saber/data/phone.dart';
import 'package:saber/data/phone_number.dart';

/// Wählt eine Nummer; bei mehreren erst auswählen lassen.
Future<void> callNumbers(BuildContext context, List<String> numbers) async {
  if (numbers.isEmpty) return;
  if (numbers.length == 1) {
    await Phone.call(numbers.first);
    return;
  }
  final pick = await showModalBottomSheet<String>(useRootNavigator: false, 
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final n in numbers)
            ListTile(key: Key('phone-pick-$n'), leading: const Icon(Icons.call), title: Text(n), onTap: () => Navigator.of(c).pop(n)),
        ],
      ),
    ),
  );
  if (pick != null) await Phone.call(pick);
}

/// Anruf-Symbol hinter einem Eingabefeld: erscheint nur, solange der Text eine
/// Telefonnummer enthält; sonst belegt es keinen Platz.
class PhoneCallSuffix extends StatelessWidget {
  const PhoneCallSuffix({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: controller,
    builder: (context, v, _) {
      final nums = PhoneNumber.findAll(v.text);
      if (nums.isEmpty) return const SizedBox.shrink();
      return IconButton(
        key: const Key('phone-call'),
        tooltip: nums.length == 1 ? 'Anrufen: ${nums.first}' : 'Anrufen',
        icon: const Icon(Icons.call),
        onPressed: () => callNumbers(context, nums),
      );
    },
  );
}

/// Ergänzt eine Eingabe-Dekoration um das Anruf-Symbol.
InputDecoration withPhoneCall(InputDecoration d, TextEditingController c) => d.copyWith(
  suffixIcon: PhoneCallSuffix(controller: c),
  suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
);
