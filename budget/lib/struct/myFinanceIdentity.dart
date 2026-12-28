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

// Kept here rather than in Cashew's generated translation files.
typedef CashewOriginStrings = ({String basedOnCashew, String cashewTeam});
const Map<String, CashewOriginStrings> _originStrings = {
  "en": (
    basedOnCashew: "Based on Cashew, under the GPL-3.0 license",
    cashewTeam: "Cashew's development team",
  ),
  "fr": (
    basedOnCashew: "Basé sur Cashew, sous licence GPL-3.0",
    cashewTeam: "Équipe de développement de Cashew",
  ),
};

/// The About page's mention of the project's origin, which must stay visible.
CashewOriginStrings cashewOriginStrings(String languageCode) =>
    _originStrings[languageCode] ?? _originStrings["en"]!;
