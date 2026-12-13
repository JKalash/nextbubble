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
