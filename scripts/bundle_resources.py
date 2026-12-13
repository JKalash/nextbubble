"""Shared archive exclusions. Diagnostics never quote file contents or names."""
import json
import plistlib
import re
from xml.parsers.expat import ExpatError

# RevenueCat server and developer keys, OpenAI and Apple private keys.
# SDK keys are public, but belong only in the purchase companion.
SECRET = re.compile(rb"(?<![A-Za-z0-9])(?:(?:sk_|dk_|sk-)[A-Za-z0-9_-]{20,}|"
                    rb"(?:REVENUECAT_(?:SECRET_KEY|WEBHOOK_SECRET)|OPENAI_API_KEY|APPLE_PRIVATE_KEY)\b|"
                    rb"-----BEGIN (?:EC |RSA |ENCRYPTED )?PRIVATE KEY-----)")
SDK = re.compile(rb"(?<![A-Za-z0-9])appl_[a-zA-Z0-9_-]{8,}"
                 rb"|api\.revenuecat\.com|RevenueCatSandbox")
# Literal StoreKit event names in the pinned Purchases SDK, verified in
# its sources. Never allow a longer token sharing one of these prefixes.
RECEIPT_EVENTS = {b"sk_receipt_request_started", b"sk_receipt_request_finished"}
PRIVATE = "Unexpected private resource"
CONFIG = "Unexpected purchase SDK configuration"
UNREADABLE = "Could not safely inspect a bundled resource"


def strings(value):
    if isinstance(value, dict):
        for key, child in value.items():
            yield from strings(key)
            yield from strings(child)
    elif isinstance(value, list):
        for child in value:
            yield from strings(child)
    elif isinstance(value, str):
        yield value.encode()
    elif isinstance(value, bytes):
        yield value


def inspect_resources(app, *, purchase=False):
    issues = set()
    for path in app.rglob("*"):
        if path.is_symlink():
            issues.add(UNREADABLE)
            continue
        name, suffix = path.name.lower(), path.suffix.lower()
        if name in {"voicebank.json", "privatedata", ".env"} or name.startswith(".env.") or \
                suffix in {".p8", ".key", ".pem", ".jsonl", ".p12", ".xcconfig", ".env"}:
            issues.add(PRIVATE)
        if not path.is_file():
            continue
        allow_sdk = purchase and "PlugIns" not in path.relative_to(app).parts

        def check(data):
            if any(m.group() not in RECEIPT_EVENTS or not allow_sdk for m in SECRET.finditer(data)):
                issues.add(PRIVATE)
            if not allow_sdk and SDK.search(data):
                issues.add(CONFIG)

        try:
            raw = path.read_bytes()
            check(raw)
            # Inspect decoded strings too. Binary plists encode some strings
            # as UTF-16, and JSON may contain escaped character sequences.
            if suffix in (".plist", ".xcprivacy", ".json"):
                obj = json.loads(raw) if suffix == ".json" else plistlib.loads(raw)
                for data in strings(obj):
                    check(data)
        except (OSError, ValueError, TypeError, RecursionError, ExpatError, plistlib.InvalidFileException):
            issues.add(UNREADABLE)
    return issues
