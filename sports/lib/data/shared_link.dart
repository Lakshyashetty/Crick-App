/// Finds the ActiScore link inside [text], which may be a whole WhatsApp
/// message, and returns the place in the app it opens (`/t/…` or `/invite/…`).
/// Null when there is no link, or when several different links were pasted.
String? routeFromSharedText(String text) {
  final routes = RegExp(
    r'https?://[^\s/]+(/(?:t|invite(?:/(?:team|tournament))?)/[A-Za-z0-9_-]+)',
  ).allMatches(text).map((match) => match.group(1)!).toSet();
  return routes.length == 1 ? routes.first : null;
}
