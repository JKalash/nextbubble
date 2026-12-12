# Reporting a security issue

Use [private vulnerability reporting](https://github.com/JKalash/nextbubble/security/advisories/new) if available. If unavailable, open an issue asking for a private contact channel without disclosing the vulnerability.

Include the affected commit, iOS version, permission settings, and steps using invented messages. Never attach real chats, clipboard contents, keys, or device logs containing personal data.

## Development builds

- Start with the offline demo. Choose **Only when I tap** for manual control over live requests.
- Use your own API key. Revoke a leaked key immediately at the provider. Removing it from the app or Git history cannot invalidate it.
- Treat screenshots, OCR text, saved conversations and style examples as sensitive. Review the [data flow](README.md#what-stays-on-the-phone-and-what-gets-sent) before enabling automatic suggestions.
