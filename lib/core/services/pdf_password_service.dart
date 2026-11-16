import 'dart:io';

import 'package:pdf_manipulator/pdf_manipulator.dart';
import 'package:pdf_manipulator/io.dart';

class PdfPasswordService {
  String _uniquePath(File file, String suffix) {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    return '${file.parent.path}/.${file.uri.pathSegments.last}.$timestamp.$suffix.pdf';
  }

  Future<void> setPassword({
    required File file,
    required String newPassword,
    String? currentPassword,
  }) async {
    await _replacePdf(
      file: file,
      currentPassword: currentPassword,
      encryption: PdfEncryption.password(
        ownerPassword: newPassword,
        userPassword: newPassword,
        algorithm: PdfEncryptionAlgorithm.aesKey256,
      ),
      expectedPassword: newPassword,
      shouldBeEncrypted: true,
    );
  }

  Future<void> removePassword({
    required File file,
    required String currentPassword,
  }) async {
    await _replacePdf(
      file: file,
      currentPassword: currentPassword,
      encryption: const PdfEncryption.remove(),
      shouldBeEncrypted: false,
    );
  }

  Future<void> _replacePdf({
    required File file,
    required String? currentPassword,
    required PdfEncryption encryption,
    required bool shouldBeEncrypted,
    String? expectedPassword,
  }) async {
    final pdf = Pdf();

    final tempFile = File(_uniquePath(file, 'temp'));
    final backupFile = File(_uniquePath(file, 'backup'));

    FileSink? sink;
    var originalMoved = false;
    var replacementCompleted = false;

    try {
      if (!await file.exists()) {
        throw Exception('PDF file not found.');
      }

      final input = PdfFile(file, password: currentPassword);

      // Validate the original PDF and current password.
      await pdf.info(input);

      sink = await FileSink.open(tempFile);

      await pdf.resave(
        input,
        sink,
        save: PdfSave.full(encryption: encryption),
      );

      await sink.close();
      sink = null;

      if (!await tempFile.exists() || await tempFile.length() == 0) {
        throw Exception('PDF processing produced an empty file.');
      }

     // Verify the generated PDF before touching the original.
if (shouldBeEncrypted) {
  // The new password must successfully open the PDF.
  await pdf.info(
    PdfFile(tempFile, password: expectedPassword),
  );

  // Opening without a password must be rejected.
  var passwordRequired = false;

  try {
    await pdf.info(PdfFile(tempFile));
  } on PdfPasswordRequired {
    passwordRequired = true;
  }

  if (!passwordRequired) {
    throw Exception('PDF does not require a password.');
  }
} else {
  // Verify that the PDF opens without a password.
  final verification = await pdf.info(PdfFile(tempFile));

  if (verification.encryption != null &&
      verification.encryption!.requiresPassword) {
    throw Exception('Password removal verification failed.');
  }
}
      // Move original to a unique backup.
      await file.rename(backupFile.path);
      originalMoved = true;

      try {
        await tempFile.rename(file.path);
        replacementCompleted = true;
      } catch (_) {
        // Restore original if replacement fails.
        await backupFile.rename(file.path);
        originalMoved = false;
        rethrow;
      }

      // Replacement succeeded. Remove the backup.
      await backupFile.delete();
      originalMoved = false;
    } finally {
      await sink?.close();
      await pdf.dispose();

      if (await tempFile.exists()) {
        await tempFile.delete();
      }

      // Never delete the backup if the original was not restored.
      if (!replacementCompleted &&
          originalMoved &&
          await backupFile.exists() &&
          !await file.exists()) {
        await backupFile.rename(file.path);
      }
    }
  }
  Future<bool> isPasswordProtected(File file) async {
  final pdf = Pdf();

  try {
    final info = await pdf.info(PdfFile(file));
    return info.encryption?.requiresPassword ?? false;
  } on PdfPasswordRequired {
    return true;
  } finally {
    await pdf.dispose();
  }
}
Future<void> debugPasswordStatus(File file) async {
  final pdf = Pdf();

  try {
    final info = await pdf.info(PdfFile(file));

    print('PDF ENCRYPTION: ${info.encryption}');
    print(
      'PASSWORD REQUIRED: '
      '${info.encryption?.requiresPassword ?? false}',
    );
  } on PdfPasswordRequired {
    print('PDF ENCRYPTION: PASSWORD REQUIRED');
  } catch (e) {
    print('PDF CHECK ERROR: $e');
  } finally {
    await pdf.dispose();
  }
}
}
