import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/driver.dart';
import '../../../core/models/enums.dart';
import '../../../core/services/document_upload_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../../../core/widgets/slide_text_field.dart';
import '../../../core/widgets/status_pill.dart';
import '../../rider/state/rider_home_controller.dart';
import '../state/driver_state.dart';
import 'driver_shell.dart';

class DriverGate extends ConsumerWidget {
  const DriverGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(driverOnboardingStatusProvider);
    switch (status) {
      case DriverOnboardingStatus.loading:
        return const Scaffold(
          body: LoadingView(message: 'Loading driver profile…'),
        );
      case DriverOnboardingStatus.approved:
        return const DriverShell();
      default:
        return DriverOnboardingScreen(status: status);
    }
  }
}

class DriverOnboardingScreen extends ConsumerStatefulWidget {
  const DriverOnboardingScreen({super.key, required this.status});

  final DriverOnboardingStatus status;

  @override
  ConsumerState<DriverOnboardingScreen> createState() =>
      _DriverOnboardingScreenState();
}

class _DriverOnboardingScreenState
    extends ConsumerState<DriverOnboardingScreen> {
  final _profileForm = GlobalKey<FormState>();
  final _vehicleForm = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _licence = TextEditingController();
  final _make = TextEditingController();
  final _model = TextEditingController();
  final _colour = TextEditingController();
  final _registration = TextEditingController();
  final _seats = TextEditingController(text: '4');
  final _year = TextEditingController();
  bool _busy = false;
  String? _areaId;
  String? _error;
  String? _uploadingType;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(myDriverProvider).valueOrNull;
    if (profile != null) {
      _name.text = profile.fullName;
      _phone.text = profile.phone ?? '';
      _licence.text = profile.licenceNumber ?? '';
    }
    final vehicle = ref.read(primaryVehicleProvider);
    if (vehicle != null) {
      _make.text = vehicle.make;
      _model.text = vehicle.model;
      _colour.text = vehicle.colour;
      _registration.text = vehicle.registration;
      _seats.text = '${vehicle.seats}';
      _year.text = vehicle.year?.toString() ?? '';
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _phone,
      _licence,
      _make,
      _model,
      _colour,
      _registration,
      _seats,
      _year,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _createProfile() async {
    if (!(_profileForm.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final existing = ref.read(myDriverProvider).valueOrNull;
      if (existing == null) {
        final areas = await ref.read(serviceAreasProvider.future);
        final area = areas.firstWhereOrNull((area) => area.id == _areaId) ??
            (areas.length == 1 ? areas.single : null);
        if (area == null) {
          throw const AppFailure('Choose an active service area to drive in.');
        }
        await ref.read(driverRepositoryProvider).createProfile(
              fullName: _name.text,
              phone: _phone.text,
              serviceAreaId: area.id,
              licenceNumber: _licence.text,
            );
      } else {
        await ref.read(driverRepositoryProvider).updateProfile(
              fullName: _name.text,
              phone: _phone.text,
              licenceNumber: _licence.text,
            );
      }
      ref.invalidate(myDriverProvider);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Driver profile saved')));
      }
    } on AppFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = AppFailure.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveVehicle() async {
    if (!(_vehicleForm.currentState?.validate() ?? false)) return;
    final driver = ref.read(myDriverProvider).valueOrNull;
    if (driver == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(driverRepositoryProvider).saveVehicle(
            driverId: driver.id,
            id: ref.read(primaryVehicleProvider)?.id,
            make: _make.text,
            model: _model.text,
            colour: _colour.text,
            registration: _registration.text,
            seats: int.tryParse(_seats.text) ?? 4,
            year: int.tryParse(_year.text),
          );
      ref.invalidate(driverVehiclesProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Vehicle saved. An admin must verify it.'),
          ),
        );
      }
    } on AppFailure catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = AppFailure.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload(DocumentType type) async {
    final driver = ref.read(myDriverProvider).valueOrNull;
    if (driver == null) return;

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    setState(() {
      _uploadingType = type.wire;
      _error = null;
    });
    try {
      final uploader = ref.read(documentUploadProvider);
      final file = await uploader.pickImage(source: source);
      if (file == null) return;
      final path = await uploader.upload(
        driverId: driver.id,
        type: type,
        file: file,
      );
      await ref
          .read(driverRepositoryProvider)
          .replaceDocument(driverId: driver.id, type: type, storagePath: path);
      ref.invalidate(driverDocumentsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${type.label} uploaded for review')),
        );
      }
    } on AppFailure catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = AppFailure.from(e).message);
    } finally {
      if (mounted) setState(() => _uploadingType = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final driverAsync = ref.watch(myDriverProvider);
    final areasAsync = ref.watch(serviceAreasProvider);
    final driver = driverAsync.valueOrNull;
    final vehicle = ref.watch(primaryVehicleProvider);
    final docs = ref.watch(driverDocumentsProvider).valueOrNull ?? const [];
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Drive with SLIDE'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/home'),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh status',
            onPressed: () {
              ref.invalidate(myDriverProvider);
              ref.invalidate(driverDocumentsProvider);
              ref.invalidate(driverVehiclesProvider);
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          _StatusBanner(status: widget.status, driver: driver),
          const SizedBox(height: 18),
          if (_error != null) ...[
            InlineError(_error!),
            const SizedBox(height: 14),
          ],
          if (driver == null) ...[
            Text('Driver details', style: text.headlineMedium),
            const SizedBox(height: 4),
            Text(
              'This is what riders see. Use your legal name.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 18),
            Form(
              key: _profileForm,
              child: Column(
                children: [
                  SlideTextField(
                    label: 'Full name',
                    controller: _name,
                    validator: Validators.name,
                  ),
                  const SizedBox(height: 16),
                  SlideTextField(
                    label: 'Phone',
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    validator: Validators.phone,
                  ),
                  const SizedBox(height: 16),
                  SlideTextField(
                    label: 'Driving licence number',
                    controller: _licence,
                    validator: (v) => Validators.required(v, 'Licence number'),
                  ),
                  const SizedBox(height: 16),
                  areasAsync.when(
                    loading: () => const LinearProgressIndicator(),
                    error: (error, _) => ErrorView(
                      message: AppFailure.from(error).message,
                      onRetry: () => ref.invalidate(serviceAreasProvider),
                    ),
                    data: (areas) => DropdownButtonFormField<String>(
                      initialValue: areas.any((a) => a.id == _areaId)
                          ? _areaId
                          : (areas.length == 1 ? areas.single.id : null),
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Service area',
                      ),
                      items: [
                        for (final area in areas)
                          DropdownMenuItem(
                            value: area.id,
                            child: Text(area.name),
                          ),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) => setState(() => _areaId = value),
                      validator: (value) =>
                          value == null ? 'Select your operating area' : null,
                    ),
                  ),
                  const SizedBox(height: 20),
                  SlideButton(
                    label: 'Continue',
                    loading: _busy,
                    onPressed: areasAsync.hasValue ? _createProfile : null,
                  ),
                ],
              ),
            ),
          ] else ...[
            const SectionLabel('Vehicle'),
            SlideCard(
              child: vehicle == null
                  ? Form(
                      key: _vehicleForm,
                      child: Column(
                        children: [
                          SlideTextField(
                            label: 'Make',
                            controller: _make,
                            hint: 'Toyota',
                            validator: (v) => Validators.required(v, 'Make'),
                          ),
                          const SizedBox(height: 14),
                          SlideTextField(
                            label: 'Model',
                            controller: _model,
                            hint: 'Aqua',
                            validator: (v) => Validators.required(v, 'Model'),
                          ),
                          const SizedBox(height: 14),
                          SlideTextField(
                            label: 'Colour',
                            controller: _colour,
                            hint: 'White',
                            validator: (v) => Validators.required(v, 'Colour'),
                          ),
                          const SizedBox(height: 14),
                          SlideTextField(
                            label: 'Registration',
                            controller: _registration,
                            hint: 'ABC 1234',
                            validator: Validators.vehicleRegistration,
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: SlideTextField(
                                  label: 'Seats',
                                  controller: _seats,
                                  keyboardType: TextInputType.number,
                                  validator: (v) =>
                                      Validators.positiveInt(v, 'seat count'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: SlideTextField(
                                  label: 'Year',
                                  controller: _year,
                                  keyboardType: TextInputType.number,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          SlideButton(
                            label: 'Save vehicle',
                            loading: _busy,
                            onPressed: _saveVehicle,
                          ),
                        ],
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(vehicle.label, style: text.titleMedium),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${vehicle.colour} · ${vehicle.registration} · ${vehicle.seats} seats',
                                    style: text.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            StatusPill(
                              label: vehicle.isVerified
                                  ? 'Verified'
                                  : 'Awaiting review',
                              tone: vehicle.isVerified
                                  ? StatusTone.positive
                                  : StatusTone.warning,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          vehicle.isVerified
                              ? 'Vehicle verified. You can receive trips once your documents are approved.'
                              : 'An administrator must verify this vehicle before you can be approved.',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 20),
            const SectionLabel('Documents'),
            SlideCard(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Column(
                children: [
                  for (final type in [
                    ...DocumentType.required,
                    DocumentType.vehiclePhoto,
                    DocumentType.profilePhoto,
                  ])
                    _DocumentRow(
                      type: type,
                      document:
                          docs.where((d) => d.docType == type).firstOrNull,
                      uploading: _uploadingType == type.wire,
                      onUpload: () => _upload(type),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Documents are stored in a private bucket. Only you and SLIDE '
              'administrators can view them.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 20),
            SlideCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('What happens next?', style: text.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    'An administrator reviews your identity, licence and vehicle. '
                    'You will be notified when your account is approved. Until '
                    'then you cannot go online or receive trips.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  SlideButton(
                    label: 'Refresh status',
                    variant: SlideButtonVariant.secondary,
                    onPressed: () {
                      ref.invalidate(myDriverProvider);
                      ref.invalidate(driverDocumentsProvider);
                      ref.invalidate(driverVehiclesProvider);
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.status, required this.driver});

  final DriverOnboardingStatus status;
  final DriverProfile? driver;

  @override
  Widget build(BuildContext context) {
    final (title, body, tone, icon) = switch (status) {
      DriverOnboardingStatus.needsProfile => (
          'Become a SLIDE driver',
          'Add your details, vehicle and documents. Approval usually takes one working day.',
          StatusTone.live,
          Icons.badge_outlined,
        ),
      DriverOnboardingStatus.needsVehicle => (
          'Add your vehicle',
          'Riders need to know what to look for. Add the vehicle you will drive.',
          StatusTone.warning,
          Icons.directions_car_outlined,
        ),
      DriverOnboardingStatus.needsDocuments => (
          'Upload your documents',
          'National ID, driving licence and vehicle registration are required.',
          StatusTone.warning,
          Icons.upload_file_outlined,
        ),
      DriverOnboardingStatus.awaitingReview => (
          'Documents under review',
          'SLIDE is checking your documents. You will be notified once approved.',
          StatusTone.info,
          Icons.hourglass_top,
        ),
      DriverOnboardingStatus.needsVehicleReview => (
          'Vehicle awaiting verification',
          'An administrator needs to verify your vehicle before you can drive.',
          StatusTone.info,
          Icons.fact_check_outlined,
        ),
      DriverOnboardingStatus.rejected => (
          'Application needs attention',
          driver?.rejectedReason ??
              'Your application was rejected. Update your details and try again.',
          StatusTone.danger,
          Icons.report_gmailerrorred_outlined,
        ),
      DriverOnboardingStatus.suspended => (
          'Account suspended',
          driver?.suspendedReason ?? 'Contact SLIDE support to resolve this.',
          StatusTone.danger,
          Icons.block,
        ),
      _ => (
          'Approved',
          'You are ready to drive.',
          StatusTone.positive,
          Icons.verified_outlined,
        ),
    };

    final color = switch (tone) {
      StatusTone.live => AppColors.lime,
      StatusTone.warning => AppColors.warning,
      StatusTone.info => AppColors.info,
      StatusTone.danger => AppColors.danger,
      _ => AppColors.success,
    };

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 26),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(body, style: Theme.of(context).textTheme.bodyMedium),
                if (driver != null) ...[
                  const SizedBox(height: 8),
                  StatusPill.driver(driver!.status),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DocumentRow extends StatelessWidget {
  const _DocumentRow({
    required this.type,
    required this.document,
    required this.uploading,
    required this.onUpload,
  });

  final DocumentType type;
  final DriverDocument? document;
  final bool uploading;
  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) {
    final doc = document;
    final required = DocumentType.required.contains(type);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      leading: Icon(
        doc == null ? Icons.description_outlined : Icons.description,
        color: doc == null ? AppColors.textMuted : AppColors.lime,
      ),
      title: Text(
        type.label,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      subtitle: doc == null
          ? Text(
              required ? 'Required' : 'Optional',
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
            )
          : Text(
              doc.status == DocumentStatus.rejected
                  ? (doc.rejectionReason ?? 'Rejected — re-upload')
                  : doc.status.label,
              style: TextStyle(
                fontSize: 11,
                color: doc.status == DocumentStatus.approved
                    ? AppColors.success
                    : (doc.status == DocumentStatus.rejected
                        ? AppColors.danger
                        : AppColors.warning),
              ),
            ),
      trailing: uploading
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : TextButton(
              onPressed:
                  doc?.status == DocumentStatus.approved ? null : onUpload,
              child: Text(doc == null ? 'Upload' : 'Replace'),
            ),
    );
  }
}
