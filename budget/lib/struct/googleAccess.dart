import 'package:budget/struct/settings.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis/gmail/v1.dart' as gMail;

// My Finance's Google consent screen only grants drive.appdata (plus the
// sign-in basics). Cashew's features needing more stay in the code for
// upstream merges, but these switches hide them and never request their scope.

/// Reading bank emails needs Gmail scopes.
const bool gmailFeatureAvailable = false;

/// Uploading transaction attachments to Drive needs the drive.file scope.
const bool attachmentUploadAvailable = false;

bool get emailScanningEnabled =>
    gmailFeatureAvailable && appStateSettings["emailScanning"] == true;

List<String> googleSignInScopes({
  required bool gmail,
  required bool attachments,
}) =>
    [
      // See https://github.com/flutter/flutter/issues/155490 and https://github.com/flutter/flutter/issues/155429
      // Once an account is logged in with these scopes, they are not needed
      // So we will keep these to apply for all users to prevent errors, especially on silent sign in
      "https://www.googleapis.com/auth/userinfo.profile",
      "https://www.googleapis.com/auth/userinfo.email",
      drive.DriveApi.driveAppdataScope,
      if (attachments && attachmentUploadAvailable)
        drive.DriveApi.driveFileScope,
      if (gmail && gmailFeatureAvailable) ...[
        gMail.GmailApi.gmailReadonlyScope,
        //We do this so the emails can be marked read
        gMail.GmailApi.gmailModifyScope,
      ],
    ];
