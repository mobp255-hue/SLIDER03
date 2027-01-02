import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/failures.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../../rider/state/rider_home_controller.dart';
import '../state/admin_state.dart';

class CoverageForm extends ConsumerStatefulWidget {
  const CoverageForm({super.key});
  @override
  ConsumerState<CoverageForm> createState() => _CoverageFormState();
}

class _CoverageFormState extends ConsumerState<CoverageForm> {
  final _form = GlobalKey<FormState>();
  final _values = <String, String>{};
  bool _saving = false;
  String _currency = 'USD';
  String? _notice;

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    _form.currentState!.save();
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      await ref.read(adminRepositoryProvider).createMarket(
          city: _values['city']!,
          code: _values['code']!,
          currency: _currency,
          lat: double.parse(_values['lat']!),
          lng: double.parse(_values['lng']!),
          radius: double.parse(_values['radius']!));
      if (!mounted) return;
      ref.invalidate(activeAreasProvider);
      _notice =
          '${_values['city']} added. Set up a priced service in the web admin before taking bookings.';
      _form.currentState!.reset();
      _currency = 'USD';
    } catch (e) {
      _notice = AppFailure.from(e).message;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String key, String label, {double? min, double? max}) =>
      TextFormField(
        decoration: InputDecoration(labelText: label),
        enabled: !_saving,
        keyboardType: min == null
            ? TextInputType.text
            : const TextInputType.numberWithOptions(
                signed: true, decimal: true),
        validator: (raw) {
          final value = raw?.trim() ?? '';
          if (key == 'code' &&
              !RegExp(r'^[a-z][a-z0-9_]{1,39}$').hasMatch(value)) {
            return 'Use 2–40 lowercase letters, digits or underscores. Start with a letter.';
          }
          if (key == 'city' && (value.length < 2 || value.length > 80)) {
            return 'Enter a town or city.';
          }
          if (min != null) {
            final n = double.tryParse(value);
            if (n == null || !n.isFinite || n < min || n > max!) {
              return 'Enter a value between $min and $max.';
            }
          }
          return null;
        },
        onSaved: (v) => _values[key] = v!.trim(),
      );

  @override
  Widget build(BuildContext context) => SlideCard(
      child: Material(
          type: MaterialType.transparency,
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Add service coverage'),
            subtitle: const Text('Create a Zimbabwe market and its first zone'),
            children: [
              Form(
                  key: _form,
                  child: Column(children: [
                    _field('city', 'Town or city'),
                    _field('code', 'Unique code, e.g. masvingo'),
                    DropdownButtonFormField<String>(
                        initialValue: 'USD',
                        decoration:
                            const InputDecoration(labelText: 'Base currency'),
                        items: const [
                          DropdownMenuItem(value: 'USD', child: Text('USD')),
                          DropdownMenuItem(value: 'ZAR', child: Text('ZAR'))
                        ],
                        onChanged:
                            _saving ? null : (v) => _currency = v ?? 'USD'),
                    _field('lat', 'Centre latitude', min: -90, max: 90),
                    _field('lng', 'Centre longitude', min: -180, max: 180),
                    _field('radius', 'Initial radius (km)', min: 0.1, max: 500),
                    const SizedBox(height: 16),
                    SlideButton(
                        label: 'Add service area',
                        loading: _saving,
                        onPressed: _save),
                    if (_notice != null)
                      Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(_notice!)),
                  ]))
            ],
          )));
}
