"""One-time Mac terminal check of a QA project's product catalogue. No customer data."""
import getpass
import http.client
import json
import re
import ssl
import sys
import warnings


class CheckError(Exception):
    pass


def get_items(project, secret, resource, connect):
    if not re.fullmatch(r"proj[A-Za-z0-9]{4,80}", project):
        raise CheckError("Enter the project ID beginning with proj.")
    if not re.fullmatch(r"sk_[A-Za-z0-9_-]{20,250}", secret):
        raise CheckError("Use a project secret V2 key beginning with sk_.")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.load_default_certs()
    conn = connect("api.revenuecat.com", timeout=12, context=context)
    try:
        # Explicit TLS roots and no redirects, proxy configuration or response logging.
        conn.request("GET", "/v2/projects/" + project + "/" + resource + "?limit=100",
                     headers={"Authorization": "Bearer " + secret, "Accept": "application/json"})
        response = conn.getresponse()
        if response.status != 200:
            reason = {401: "Check that the secret is an active V2 key.",
                      403: "Check the project and read permission for " + resource.split("/")[-1] + ".",
                      404: "Check the project ID and key.",
                      429: "Wait a minute and try again."}.get(response.status, "Try again later.")
            raise CheckError("RevenueCat returned HTTP " + str(response.status) + ". " + reason)
        raw = response.read(1048577)
    finally:
        conn.close()
    if len(raw) > 1048576:
        raise CheckError("Catalogue too large for this QA check.")
    page = json.loads(raw)
    if not isinstance(page, dict) or page.get("object") != "list" or not isinstance(page.get("items"), list):
        raise CheckError("Unexpected product catalogue.")
    return page


def catalogue(project, secret, connect=http.client.HTTPSConnection):
    page = get_items(project, secret, "products", connect)
    rows = []
    for item in page["items"]:
        if not isinstance(item, dict) or item.get("object") != "product":
            raise CheckError("Unexpected product record.")
        if item.get("type") != "subscription" or item.get("state", "active") != "active":
            continue
        app, product, sku = (item.get(k) for k in ("app_id", "id", "store_identifier"))
        if not (isinstance(app, str) and re.fullmatch(r"app[A-Za-z0-9]{4,80}", app)
                and isinstance(product, str) and re.fullmatch(r"prod[A-Za-z0-9]{4,80}", product)
                and isinstance(sku, str) and re.fullmatch(r"[a-zA-Z0-9_.-]{1,100}", sku)
                and secret not in sku and "sk_" not in sku):
            raise CheckError("Unexpected product identifiers. Check the QA project.")
        period = (item.get("subscription") or {}).get("duration")
        label = {"P1M": "monthly", "P1Y": "annual", "P12M": "annual"}.get(period, "verify duration")
        rows.append(f"{label}  {app}  {product}  {sku}")
    if page.get("next_page"):
        rows.append("More than 100 products. Only the first page was checked.")
    return rows


def verify_apple(project, secret, connect=http.client.HTTPSConnection):
    """Match the dashboard configuration without ever reading a customer."""
    def items(path):
        page = get_items(project, secret, path, connect)
        if page.get("next_page"):
            raise CheckError("Catalogue has additional pages. Verify the complete mapping separately.")
        if not all(isinstance(item, dict) for item in page["items"]):
            raise CheckError("Malformed catalogue entry.")
        return page["items"]

    def one(records, kind, condition, message):
        matches = [r for r in records if r.get("object") == kind and
                   r.get("state", "active") == "active" and condition(r)]
        if len(matches) != 1:
            raise CheckError(message)
        key = matches[0].get("id")
        if not isinstance(key, str) or not re.fullmatch(r"[a-zA-Z0-9_-]{1,255}", key) or secret in key:
            raise CheckError("Unexpected configuration identifier.")
        return matches[0]

    bundle = "com.jkalash.nextbubble"
    app = one(items("apps"), "app", lambda a: a.get("project_id") == project and
              a.get("type") == "app_store" and a.get("app_store", {}).get("bundle_id") == bundle,
              "Expected a single NextBubble App Store app with bundle ID " + bundle)
    config = app["app_store"]
    if config.get("app_store_connect_api_key_configured") is not True:
        raise CheckError("App Store Connect API key configuration is unconfirmed.")
    if config.get("subscription_key_configured") is not True:
        raise CheckError("Apple In-App Purchase key configuration is unconfirmed.")
    entitlement = one(items("entitlements"), "entitlement", lambda r: r.get("lookup_key") == "nextbubble_pro",
                      "Check the active nextbubble_pro entitlement.")
    grants = items("entitlements/" + entitlement["id"] + "/products")
    offering = one(items("offerings"), "offering", lambda r: r.get("lookup_key") == "default"
                   and r.get("is_current") is True, "Check that default is the current offering.")
    packages = items("offerings/" + offering["id"] + "/packages")
    issues = []
    # Only emit non-secret deployment settings after validating the whole mapping.
    mapping = {"PROJECT_ID": project, "APP_ID": app["id"], "ENTITLEMENT_ID": entitlement["id"]}
    ids = set()
    for package, suffix, periods in [("$rc_monthly", "monthly", ("P1M",)),
                                     ("$rc_annual", "yearly", ("P1Y", "P12M"))]:
        sku = bundle + ".pro." + suffix
        product = one(grants, "product", lambda r: r.get("app_id") == app["id"]
                      and r.get("type") == "subscription" and r.get("store_identifier") == sku,
                      "Check the Apple product attached to nextbubble_pro for " + sku)
        duration = (product.get("subscription") or {}).get("duration")
        if duration is None:
            issues.append(sku + ": RevenueCat has no duration. Verify the period in Apple and StoreKit.")
        elif duration not in periods:
            issues.append(sku + ": unexpected subscription period.")
        if product["id"] in ids:
            raise CheckError("Duplicate Apple product identity for " + sku)
        ids.add(product["id"])
        plan = "MONTHLY" if suffix == "monthly" else "ANNUAL"
        mapping[plan + "_PRODUCT_ID"] = product["id"]
        mapping[plan + "_SKU"] = sku
        slot = one(packages, "package", lambda r: r.get("lookup_key") == package,
                   "Missing or ambiguous package in default offering " + package)
        links = items("packages/" + slot["id"] + "/products")
        if any(not isinstance(link.get("product"), dict) for link in links):
            raise CheckError("Malformed package product in " + package)
        apple = [link for link in links if link["product"].get("app_id") == app["id"]]
        if not apple:
            issues.append(package + ": attach " + sku + " in the default offering.")
            continue
        if len(apple) != 1 or apple[0].get("eligibility_criteria") != "all":
            issues.append("Check the Apple product in " + package)
            continue
        linked = apple[0]["product"]
        if linked.get("id") != product["id"] or linked.get("store_identifier") != sku or linked.get("state", "active") != "active":
            issues.append("Package and entitlement products differ for " + package)
    for field, identifier in mapping.items():
        if field.endswith("_SKU"):
            continue
        prefix = {"PROJECT_ID": "proj", "APP_ID": "app", "ENTITLEMENT_ID": "entl"}.get(field, "prod")
        if not re.fullmatch(prefix + r"[A-Za-z0-9]{4,80}", identifier):
            issues.append("Unexpected identifier for " + field)
    if issues:
        raise CheckError("\n".join(issues))
    return {"REVENUECAT_" + field: value for field, value in mapping.items()}


def main():
    if sys.argv[1:] not in ([], ["--apple"]) or not sys.stdin.isatty() or not sys.stdout.isatty():
        raise CheckError("Run in a private Terminal with no arguments.")
    print("Read-only check of RevenueCat products. No key is saved. No customers are queried.")
    project = input("QA project ID (proj…): ").strip()
    if not re.fullmatch(r"proj[A-Za-z0-9]{4,80}", project):
        raise CheckError("Enter the project ID beginning with proj.")
    with warnings.catch_warnings():
        warnings.simplefilter("error", getpass.GetPassWarning)
        key = getpass.getpass("QA V2 project secret (hidden): ").strip()
    if sys.argv[1:] == ["--apple"]:
        settings = verify_apple(project, key)
        print("Both Apple products match nextbubble_pro and default. Key flags are set.")
        print("\n".join(f"{name}={value}" for name, value in settings.items()))
        print("Apple metadata, key validity, targeting, trial eligibility and purchases remain unverified.")
        return
    rows = catalogue(project, key)
    print("Products read succeeded. Subscription permissions and purchases are still unverified.")
    print("\n".join(rows) if rows else "No active subscriptions configured yet.")


if __name__ == "__main__":
    try:
        main()
    except CheckError as error:
        sys.exit(str(error))
    except (KeyboardInterrupt, EOFError):
        sys.exit("Cancelled.")
    except Exception:
        sys.exit("Could not read the catalogue. Check the network and dashboard. No details logged.")
