// License texts of the native code that Flutter does not list by itself.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Adds the licenses of the SMB library (libsmb2) and of the OpenSSL code
/// inside it to the license page of the app.
void registerLicenses() {
  LicenseRegistry.addLicense(() async* {
    final notice = await rootBundle.loadString('assets/licenses/libsmb2-NOTICE.txt');
    final lgpl = await rootBundle.loadString('assets/licenses/libsmb2-LGPL-2.1.txt');
    final apache = await rootBundle.loadString('assets/licenses/openssl-Apache-2.0.txt');
    yield LicenseEntryWithLineBreaks(const ['libsmb2'], '$notice\n\n$lgpl');
    yield LicenseEntryWithLineBreaks(const ['OpenSSL'], apache);
  });
}
