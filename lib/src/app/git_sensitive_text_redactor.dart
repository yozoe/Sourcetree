/// Redacts credential-shaped text before it reaches user-visible errors,
/// operation records or technical diagnostics.
///
/// This is a defensive last line of protection. AskPass answers are never
/// passed to this function because application code must not log or retain
/// them in the first place.
/// 中文：脱敏敏感内容。
/// English: Redacts sensitive content.
String redactGitSensitiveText(String text) {
  final credentialUserInfo = RegExp(
    r'([a-z][a-z0-9+.-]*://)([^/\s@]+)@',
    caseSensitive: false,
  );
  final tokenQueryParameter = RegExp(
    r'([?&](?:access_token|refresh_token|oauth_token|token|password|auth|secret|client_secret|api[_-]?key|x-amz-(?:credential|signature|security-token))=)[^&#\s]+',
    caseSensitive: false,
  );
  final urlFragment = RegExp(
    r'([a-z][a-z0-9+.-]*://[^\s#]*)(#[^\s]*)',
    caseSensitive: false,
  );
  final scpCredential = RegExp(r'\b([^/@\s:]+:)[^/@\s]+(@[^/:\s]+:)');
  final sensitiveHeader = RegExp(
    r'^([ \t]*(?:authorization|proxy-authorization|private-token|x-auth-token|x-access-token|x-api-key|cookie|set-cookie)[ \t]*:[ \t]*)[^\r\n]*$',
    caseSensitive: false,
    multiLine: true,
  );
  return text
      .replaceAllMapped(credentialUserInfo, (match) => '${match[1]}***@')
      .replaceAllMapped(scpCredential, (match) => '${match[1]}***${match[2]}')
      .replaceAllMapped(tokenQueryParameter, (match) => '${match[1]}***')
      .replaceAllMapped(urlFragment, (match) => '${match[1]}#***')
      .replaceAllMapped(sensitiveHeader, (match) => '${match[1]}***');
}

/// 中文：去除远端地址中的凭据，使结果既可显示也可复制使用。HTTP 地址移除整个用户
/// 信息，因为令牌常作为用户名；其他地址保留 `git@` 这类用户名，只移除密码。
/// 无法可靠分辨密码边界时返回 null，调用方不应显示原地址。
///
/// English: Removes credentials from a remote URL so it can be shown and
/// copied. HTTP URLs lose the whole user info because tokens are often used as
/// the user name; other URLs keep names such as `git@` and drop only passwords.
/// Returns null when the password boundary is ambiguous, in which case callers
/// must not show the original URL.
String? credentialFreeGitRemoteUrl(String url) {
  final address = url.trim();
  final helper = RegExp(r'^([a-z0-9]+::)(.*)$', caseSensitive: false);
  final helperMatch = helper.firstMatch(address);
  if (helperMatch != null) {
    final inner = credentialFreeGitRemoteUrl(helperMatch[2]!);
    return inner == null ? null : '${helperMatch[1]}$inner';
  }
  final match = RegExp(
    r'^([a-z][a-z0-9+.-]*)://(?:([^/\s]*)@)?(.*)$',
    caseSensitive: false,
  ).firstMatch(address);
  if (match == null) {
    // Only "user:password@host:path" holds a password. In "host:dir@v2/a.git"
    // the text after the first colon is already the path.
    return address.replaceFirstMapped(
      RegExp(r'^([^/@\s:]+):[^/\s]*@(?=(?:\[[^\]\s]+\]|[^/@\s:]+):)'),
      (scp) => '${scp[1]}@',
    );
  }
  final scheme = match[1]!;
  final location = match[3]!;
  // An unescaped "/", "?" or "#" in a password ends the authority early and
  // leaves the password where the port belongs.
  final authority = location.split(RegExp('[/?#]')).first;
  final isHostAndPort = RegExp(
    r'^(?:\[[^\]]*\]|[^:@\s]*)(?::\d*)?$',
  ).hasMatch(authority);
  if (!isHostAndPort && location.contains('@')) return null;
  if (const {'http', 'https'}.contains(scheme.toLowerCase())) {
    return redactGitSensitiveText('$scheme://$location');
  }
  // Paths outside HTTP may contain "#" or "?", so they stay untouched.
  final user = (match[2] ?? '').split(':').first;
  return user.isEmpty ? '$scheme://$location' : '$scheme://$user@$location';
}
