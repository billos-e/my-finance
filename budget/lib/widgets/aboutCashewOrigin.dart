// The About page's mention of the project's origin, which must stay visible
// (Cashew's GPL-3.0 license).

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

CashewOriginStrings cashewOriginStrings(String languageCode) =>
    _originStrings[languageCode] ?? _originStrings["en"]!;
