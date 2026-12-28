// My Finance is a fork of Cashew under GPL-3.0. It has no website, no store
// listing and no developer support address. Cashew's features tied to those
// stay in the code for upstream merges, but these switches hide them (as
// gmailFeatureAvailable does in googleAccess.dart).

const String myFinanceAppName = "My Finance";
const String myFinanceRepoUrl = "https://github.com/billos-e/my-finance";
const String cashewRepoUrl = "https://github.com/jameskokoska/Cashew";

/// Cashew Pro: Play and App Store subscriptions, the upgrade popups and the
/// Ko-fi donation link. Their product IDs belong to Cashew's store listing.
const bool purchasesAvailable = false;

/// Store rating prompts and the feedback form. The form writes to a Firestore
/// `feedback` collection that only Cashew's developer ever read.
const bool ratingAvailable = false;

/// Cashew's website (FAQ, privacy policy, app links docs) and its developer's
/// email address.
const bool cashewHelpLinksAvailable = false;
