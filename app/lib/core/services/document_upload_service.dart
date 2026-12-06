import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/enums.dart';
import '../supabase/supabase_providers.dart';

/// Uploads driver verification documents to the private `driver-documents`
/// bucket. The path is prefixed with the driver id so Storage policies can
/// scope access to the owner and administrators.
class DocumentUploadService {
  DocumentUploadService(this._client);

  final SupabaseClient _client;
  final ImagePicker _picker = ImagePicker();

  static const String bucket = 'driver-documents';

  Future<XFile?> pickImage({ImageSource source = ImageSource.camera}) {
    return _picker.pickImage(source: source, imageQuality: 80);
  }

  Future<String> upload({
    required String driverId,
    required DocumentType type,
    required XFile file,
  }) async {
    final bytes = await file.readAsBytes();
    final extension = _extension(file.name);
    final path = '$driverId/${type.wire}$extension';
    await _client.storage.from(bucket).uploadBinary(
          path,
          Uint8List.fromList(bytes),
          fileOptions:
              const FileOptions(upsert: true, contentType: 'image/jpeg'),
        );
    return path;
  }

  Future<String?> signedUrl(String path) async {
    try {
      return await _client.storage.from(bucket).createSignedUrl(path, 300);
    } catch (_) {
      return null;
    }
  }

  String _extension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot == -1) return '.jpg';
    final ext = name.substring(dot).toLowerCase();
    return ext.length > 5 ? '.jpg' : ext;
  }
}

final documentUploadProvider = Provider<DocumentUploadService>((ref) {
  return DocumentUploadService(ref.watch(supabaseProvider));
});
