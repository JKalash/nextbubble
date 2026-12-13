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


def catalogue(project, secret, connect=http.client.HTTPSConnection):
    if not re.fullmatch(r"proj[A-Za-z0-9]{4,80}", project):
        raise CheckError("Enter the project ID beginning with proj.")
    if not re.fullmatch(r"sk_[A-Za-z0-9_-]{20,250}", secret):
        raise CheckError("Use a project secret V2 key beginning with sk_.")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.load_default_certs()
    conn = connect("api.revenuecat.com", timeout=12, context=context)
    try:
        # Explicit TLS roots and no redirects, proxy configuration or response logging.
        conn.request("GET", "/v2/projects/" + project + "/products?limit=100",
                     headers={"Authorization": "Bearer " + secret, "Accept": "application/json"})
        response = conn.getresponse()
        if response.status != 200:
            reason = {401: "Check that the secret is an active V2 key.",
                      403: "Check the project and Products read permission.",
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


def main():
    if len(sys.argv) != 1 or not sys.stdin.isatty() or not sys.stdout.isatty():
        raise CheckError("Run in a private Terminal with no arguments.")
    print("Read-only check of RevenueCat products. No key is saved. No customers are queried.")
    project = input("QA project ID (proj…): ").strip()
    if not re.fullmatch(r"proj[A-Za-z0-9]{4,80}", project):
        raise CheckError("Enter the project ID beginning with proj.")
    with warnings.catch_warnings():
        warnings.simplefilter("error", getpass.GetPassWarning)
        key = getpass.getpass("QA V2 project secret (hidden): ").strip()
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
