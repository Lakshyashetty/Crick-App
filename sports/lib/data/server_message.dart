/// Turns an error reply from the server into text for the user. Server faults
/// and empty replies never expose a status code or an internal message.
String serverMessage(int status, Object? raw) {
  if (status == 500 || status == 502 || status == 504) {
    return 'Something went wrong on our side. Please try again.';
  }
  final text = (raw is Map ? raw['message'] : raw)?.toString().trim() ?? '';
  if (text.isEmpty) return 'Something went wrong. Please try again.';
  return '${text[0].toUpperCase()}${text.substring(1)}';
}
