import 'package:meta/meta.dart';

import '../models.dart';

/// What a grownup who is with the player needs to open the challenge on their own phone.
class ParentCode {
  const ParentCode({required this.code, required this.url, required this.website, this.expiresAt});

  /// The challenge's parent code, or null unless it carries both the code and the link.
  @internal
  static ParentCode? of(Challenge challenge) {
    final code = challenge.oneTimePassword;
    final url = challenge.url;
    if (code == null || code.isEmpty || url == null) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return null;
    return ParentCode(
      code: code,
      url: url,
      website: uri.hasPort ? '${uri.host}:${uri.port}' : uri.host,
      expiresAt: challenge.otpExpiresAt,
    );
  }

  /// The code the grownup types at [website].
  final String code;

  /// The link to show as a QR code, exactly as received.
  final String url;

  /// The host of [url], where the grownup types the code.
  final String website;

  /// When the code stops working; call `refreshParentCode()` once it has passed.
  final String? expiresAt;

  @override
  bool operator ==(Object other) =>
      other is ParentCode &&
      other.code == code &&
      other.url == url &&
      other.website == website &&
      other.expiresAt == expiresAt;

  @override
  int get hashCode => Object.hash(code, url, website, expiresAt);
}
