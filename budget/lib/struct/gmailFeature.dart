import 'package:budget/struct/settings.dart';

/// My Finance never reads Gmail: its Google consent screen only grants
/// drive.appdata. Cashew's email scanning code stays in place for upstream
/// merges, but this switch keeps its screens hidden and its scope unrequested.
const bool gmailFeatureAvailable = false;

bool get emailScanningEnabled =>
    gmailFeatureAvailable && appStateSettings["emailScanning"] == true;
