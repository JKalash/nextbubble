import unittest
from scan_image import review


class ImageReview(unittest.TestCase):
    def setUp(self):
        self.lock = {"packages": {"": {}, "node_modules/example": {"version": "1.0"}}}
        self.node = {"Type": "node-pkg", "Packages": [
            {"FilePath": "app/node_modules/example/package.json", "Version": "1.0"}]}
        self.os = {"Type": "alpine", "Packages": [
            {"Name": name} for name in ("musl", "libstdc++", "libcrypto3", "zlib")]}
        self.report = {"Metadata": {"DiffIDs": ["layer"], "OS": {"Family": "alpine", "Name": "3.25"}},
                       "Results": [self.node, self.os]}

    def check(self):
        review(self.report, ["layer"], self.lock)

    def test_complete(self):
        self.check()

    def test_wrong_image(self):
        self.report["Metadata"]["DiffIDs"].append("other")
        self.assertRaisesRegex(ValueError, "layers", self.check)

    def test_missing_inventory(self):
        for result in (self.node, self.os):
            packages = result.pop("Packages")
            self.assertRaisesRegex(ValueError, "package", self.check)
            result["Packages"] = packages

    def test_changed_dependency(self):
        self.node["Packages"][0]["Version"] = "0.9"
        self.assertRaisesRegex(ValueError, "lock", self.check)

    def test_exclude_optional_billing_tree(self):
        self.lock["packages"]["node_modules/billing"] = {"version": "2.0", "optional": True}
        self.check()
        self.node["Packages"].append({"FilePath": "app/node_modules/billing/package.json", "Version": "2.0"})
        self.assertRaisesRegex(ValueError, "lock", self.check)

    def test_findings_in_either_layer(self):
        for result, severity in [(self.os, "CRITICAL"), (self.node, "HIGH")]:
            result["Vulnerabilities"] = [{"Severity": severity}]
            self.assertRaisesRegex(ValueError, "findings", self.check)
            del result["Vulnerabilities"]


if __name__ == "__main__":
    unittest.main()
