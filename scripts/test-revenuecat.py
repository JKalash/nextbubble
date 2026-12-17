"""No network or real credentials required."""
import http.client
import io
import json
import runpy
import ssl
import unittest
from pathlib import Path
from unittest.mock import patch

module = runpy.run_path(str(Path(__file__).with_name("check-revenuecat.py")))
catalogue, CheckError = module["catalogue"], module["CheckError"]
secret = "sk_" + "synthetic" * 4
project = "projtest1"


class CatalogueChecks(unittest.TestCase):
    def read(self, body, status=200):
        class Connection:
            def __init__(self, host, timeout, context):
                self.context = context
                self.host = host
                self.closed = False

            def request(self, method, path, headers):
                self.args = (method, path, headers)

            def getresponse(self):
                response = io.BytesIO(body)
                response.status = status
                return response

            def close(self):
                self.closed = True

        created = []

        def connect(*args, **kwargs):
            created.append(Connection(*args, **kwargs))
            return created[-1]

        try:
            return catalogue(project, secret, connect)
        finally:
            self.assertEqual(len(created), 1)
            conn = created[0]
            self.assertTrue(conn.closed and conn.context.check_hostname)
            self.assertEqual(conn.context.verify_mode, ssl.CERT_REQUIRED)
            self.assertEqual(conn.host, "api.revenuecat.com")
            self.assertEqual(conn.args, ("GET", "/v2/projects/projtest1/products?limit=100",
                                         {"Authorization": "Bearer " + secret, "Accept": "application/json"}))

    def test_only_public_catalogue_fields(self):
        item = dict(object="product", type="subscription", app_id="apptest1", id="prodtest1",
                    store_identifier="test.year", subscription={"duration":"P1Y"}, display_name=secret)
        page = dict(object="list", items=[item,dict(item,state="deleted")])
        self.assertEqual(self.read(json.dumps(page).encode()), ["annual  apptest1  prodtest1  test.year"])
        item["store_identifier"] = secret
        with self.assertRaises(CheckError):
            self.read(json.dumps(page).encode())

    def test_error_bodies_and_redirects_never_displayed(self):
        for status in (301, 401, 403, 404, 429, 503):
            with self.assertRaises(CheckError) as err:
                self.read(secret.encode(), status)
            self.assertNotIn(secret, str(err.exception))

    def test_apple_mappings(self):
        bundle = "com.jkalash.nextbubble"
        app = dict(object="app", id="appios1", project_id=project, type="app_store",
                   app_store=dict(bundle_id=bundle, app_store_connect_api_key_configured=True,
                                  subscription_key_configured=True))
        def item(period, suffix):
            return dict(object="product", id="prod"+suffix, app_id=app["id"], type="subscription",
                        store_identifier=bundle+".pro."+suffix, subscription={"duration": period})
        month, year = item("P1M", "monthly"), item("P1Y", "yearly")
        def link(product):
            return dict(product=product, eligibility_criteria="all")
        test_store = link(dict(month, app_id="apptest"))
        data = {"apps": [app], "entitlements": [dict(object="entitlement", id="entl1234", lookup_key="nextbubble_pro")],
                "entitlements/entl1234/products": [month, year],
                "offerings": [dict(object="offering", id="ofrng1", lookup_key="default", is_current=True)],
                "offerings/ofrng1/packages": [dict(object="package", id="pkg"+k, lookup_key="$rc_"+k)
                                             for k in ("monthly", "annual")],
                "packages/pkgmonthly/products": [test_store, link(month)],
                "packages/pkgannual/products": [link(year)]}

        def verify(**overrides):
            def get(p, key, path, connection):
                self.assertEqual((p, key), (project, secret))
                return dict(object="list", items=overrides.get(path, data[path]))
            with patch.dict(module["verify_apple"].__globals__, get_items=get):
                return module["verify_apple"](project, secret)

        self.assertEqual(verify(), {
            "REVENUECAT_PROJECT_ID": project, "REVENUECAT_APP_ID": "appios1",
            "REVENUECAT_ENTITLEMENT_ID": "entl1234",
            "REVENUECAT_MONTHLY_PRODUCT_ID": "prodmonthly", "REVENUECAT_ANNUAL_PRODUCT_ID": "prodyearly",
            "REVENUECAT_MONTHLY_SKU": bundle + ".pro.monthly", "REVENUECAT_ANNUAL_SKU": bundle + ".pro.yearly"
        })
        # Missing Apple duration metadata must not mask missing package links.
        with self.assertRaises(CheckError) as error:
            verify(**{"entitlements/entl1234/products": [dict(m, subscription={"duration": None}) for m in (month, year)],
                      "packages/pkgmonthly/products": [test_store], "packages/pkgannual/products": []})
        self.assertEqual(str(error.exception).count("no duration"), 2)
        for package in ("$rc_monthly", "$rc_annual"):
            self.assertIn(package + ": attach", str(error.exception))
        with self.assertRaisesRegex(CheckError, "unexpected subscription period"):
            verify(**{"entitlements/entl1234/products": [dict(month, subscription={"duration": "P1Y"}), year]})
        for change in [{"apps": [dict(app, type="test_store")]},
                       {"apps": [dict(app, app_store=dict(app["app_store"], subscription_key_configured=False))]},
                       {"entitlements/entl1234/products": [month]},
                       {"offerings": [dict(data["offerings"][0], is_current=False)]},
                       {"offerings/ofrng1/packages": [dict(object="package", id="../customers", lookup_key="$rc_monthly")]},
                       {"packages/pkgmonthly/products": [test_store]},
                       {"packages/pkgannual/products": [link(month)]},
                       {"packages/pkgannual/products": [link(year), link(month)]}]:
            with self.assertRaises(CheckError):
                verify(**change)

    def test_bad_input_never_connects(self):
        for identifier, key in [(project+"?",secret), (project,"appl_public"), (project,"dk_other")]:
            with self.assertRaises(CheckError):
                catalogue(identifier, key, self.fail)

    def test_non_interactive_input_refused(self):
        with patch("sys.stdin",io.StringIO(secret)), patch("sys.argv",["check-revenuecat.py"]):
            with self.assertRaises(CheckError):
                module["main"]()


if __name__ == "__main__":
    unittest.main()
