"""Simulate local exports, Apple upload, GitHub releases and Render writes. No vendor access."""
import json
import runpy
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import Mock, patch

import deploy
import ship

SHA = "a"*40
OLD = "b"*40
REAL_SYNC = ship.sync_server


class Shipping(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.stub(ship, "ROOT", self.root)
        self.stub(deploy, "ROOT", self.root)
        self.stub(ship, "sync_server")

    def stub(self, obj, name, *args, **kw):
        p = patch.object(obj, name, *args, **kw)
        self.addCleanup(p.stop)
        return p.start()

    def test_version_bumps_both_or_stops_on_drift(self):
        spec = self.root / "project.yml"
        project = self.root / "NextBubble.xcodeproj/project.pbxproj"
        project.parent.mkdir()
        spec.write_text("    MARKETING_VERSION: 1.0\n")
        project.write_text("MARKETING_VERSION = 1.0;\n"*2)
        self.stub(ship, "read", return_value="")
        ship.bump("1.0.1")
        self.assertEqual(ship.versions()[2], "1.0.1")
        for bad in ["1.0", "1.0.1", "2.0-beta", "2.00"]:
            with self.assertRaises(SystemExit):
                ship.bump(bad)
        spec.write_text("    MARKETING_VERSION: 1.1\n")
        with self.assertRaises(SystemExit):
            ship.bump("2.0")

    def test_number_shared_across_exports_and_tags(self):
        self.stub(ship, "read", side_effect=lambda *cmd: "ios/v1.0-beta.296\niphone-build-291" if cmd[1]=="tag" else "")
        ship.folder("qa", "300").mkdir(parents=True)
        self.assertEqual(ship.inventory(), {291,296,300})
        for n in ("299", "300", "../301", "0", "10000"):
            with self.assertRaises(SystemExit):
                ship.build("beta", n)

    def test_status_keeps_readme_and_separates_channels(self):
        status = runpy.run_path(str(Path(__file__).with_name("build-status.py")))
        def tag(name):
            return dict(name="ios/v"+name, commit=dict(sha=SHA))
        tags = [tag(x) for x in ("1.0-beta.99", "1.0-qa.300", "1.0-beta.297", "1.0.0")]
        live = {env: OLD for env in status["SERVICES"].values()}
        published = [dict(tag_name="ios/v1.0-beta.297", draft=False, prerelease=True)]
        table = status["table"](tags, published, live)
        self.assertIn("releases/tag/ios/v1.0-beta.297", table)
        self.assertIn("tree/ios/v1.0-qa.300", table)
        self.assertIn("No stable release yet", table)
        self.assertNotIn("beta.99", table)
        published.append(dict(tag_name="ios/v1.0.0", draft=False, prerelease=False))
        self.assertIn("releases/tag/ios/v1.0.0", status["table"](tags, published, live))
        body = "guide"+status["START"]+"old"+status["END"]+"privacy"
        result = status["update"](body, table)
        self.assertTrue(result.startswith("guide") and result.endswith("privacy"))
        self.assertEqual(status["update"](result, table), result)
        with self.assertRaises(ValueError):
            status["update"](body+body, table)

    def test_readme_dispatch_still_requires_exact_ci(self):
        row = dict(databaseId=42, headSha=SHA, status="completed", conclusion="success")
        jobs = [dict(name=name, conclusion="success") for name in ("verify","service")]
        prefix = ["[]", "Refresh NextBubble build status"]
        with patch.object(ship, "read", side_effect=prefix+["README.md", json.dumps([row]), json.dumps(dict(jobs=jobs))]):
            ship.green(SHA)
        with patch.object(ship, "read", side_effect=prefix+["README.md\nService/server.mjs"]):
            with self.assertRaises(SystemExit):
                ship.green(SHA)

    def test_exact_push_ci_requires_both_jobs(self):
        base = dict(databaseId=42, headSha=SHA, status="completed", conclusion="success")
        jobs = [dict(name=name, conclusion="success") for name in ("verify","service")]
        for row, steps in [(dict(base,headSha=OLD),jobs),(dict(base,status="in_progress"),jobs),
                            (dict(base,conclusion="failure"),jobs),(base,jobs[:1])]:
            with patch.object(ship, "read", side_effect=[json.dumps([row]),json.dumps(dict(jobs=steps))]):
                with self.assertRaises(SystemExit):
                    ship.green(SHA)

    def test_wrong_channel_changed_ipa_or_internal_export_cannot_ship(self):
        base = ship.folder("beta","297")
        (base/"Export").mkdir(parents=True)
        ipa = base / "Export/NextBubble.ipa"
        ipa.write_bytes(b"fixture")
        meta = dict(channel="external-beta", build="297", team=ship.TEAM, bundle_id=ship.APP,
                    service_host=ship.CHANNELS["beta"][3], privacy_url="https://nextbubble.app/privacy",
                    ipa="Export/NextBubble.ipa", sha256=ship.digest(ipa), revision=SHA)
        self.stub(ship, "revision", return_value=SHA)
        invoke = self.stub(ship, "run")
        for changes, internal in [({"channel":"internal-purchase-qa"},False),({"sha256":"bad"},False),
                                  ({"service_host":ship.CHANNELS["qa"][3]},False),({},True)]:
            (base/"verified.json").write_text(json.dumps(dict(meta,**changes)))
            (ipa.parent/"ExportOptions.plist").write_bytes(plistlib.dumps(
                dict(teamID=ship.TEAM, testFlightInternalTestingOnly=internal, method="app-store-connect")))
            with self.assertRaises(SystemExit):
                ship.deliver("upload","beta","297")
        invoke.assert_not_called()

    def test_external_practice_only_by_explicit_build_flag(self):
        self.stub(ship,"read",return_value="")
        self.stub(ship,"revision",return_value=SHA)
        self.stub(ship,"versions",return_value=(None,None,"1.0"))
        run = self.stub(ship,"run")
        with patch.dict(ship.os.environ, NEXTBUBBLE_SPONSORED_PRACTICE="YES"):
            ship.build("beta","301")
            self.assertNotIn("NEXTBUBBLE_SPONSORED_PRACTICE", run.call_args.kwargs["env"])
            self.assertNotIn("--sponsored-practice",run.call_args.args)
            ship.build("beta","301",sponsored_practice=True)
            self.assertEqual(run.call_args.args[-3:],("external-beta","301","--sponsored-practice"))
        for action in (ship.build,ship.submit):
            with self.assertRaises(SystemExit):
                action("qa","302",sponsored_practice=True)
        self.assertEqual(run.call_count,2)

    def test_sponsorship_receipt_matches_signed_inspection_and_retry(self):
        base = ship.folder("beta","301")
        (base/"Export").mkdir(parents=True)
        ipa = base / "Export/NextBubble.ipa"
        ipa.write_bytes(b"fixture")
        meta = dict(channel="external-beta", build="301", team=ship.TEAM, bundle_id=ship.APP,
                    service_host=ship.CHANNELS["beta"][3], privacy_url="https://nextbubble.app/privacy",
                    ipa="Export/NextBubble.ipa", sha256=ship.digest(ipa), revision=SHA)
        (ipa.parent/"ExportOptions.plist").write_bytes(plistlib.dumps(
            dict(teamID=ship.TEAM, testFlightInternalTestingOnly=False, method="app-store-connect")))
        self.stub(ship,"revision",return_value=SHA)
        self.stub(ship,"read",side_effect=lambda *cmd: "" if cmd[1]=="status" else "    MARKETING_VERSION: 1.0")
        def unpack(*cmd):
            if cmd[0]=="ditto":
                app=Path(cmd[-1])/"Payload/NextBubble.app"
                app.mkdir(parents=True)
                (app/"Info.plist").write_bytes(plistlib.dumps(dict(CFBundleShortVersionString="1.0")))
        invoke = self.stub(ship,"run",side_effect=unpack)
        receipt = base/"verified.json"
        receipt.write_text(json.dumps(meta))
        ship.verify("beta","301")
        self.assertNotIn("--sponsored-practice",invoke.call_args.args)
        for action in ("upload","check"):
            with self.assertRaisesRegex(SystemExit,"sponsorship differs"):
                ship.deliver(action,"beta","301")
        with self.assertRaisesRegex(SystemExit,"sponsorship differs"):
            ship.submit("beta","301",sponsored_practice=True)
        for bad in ["YES",1,None]:
            receipt.write_text(json.dumps(dict(meta,sponsored_practice=bad)))
            with self.assertRaisesRegex(SystemExit,"Invalid sponsorship"):
                ship.verify("beta","301")
        receipt.write_text(json.dumps(dict(meta,sponsored_practice=True)))
        deliver=self.stub(ship,"deliver")
        with self.assertRaisesRegex(SystemExit,"--sponsored-practice"):
            ship.submit("beta","301")
        deliver.assert_not_called()
        ship.submit("beta","301",sponsored_practice=True)
        self.assertIn("--sponsored-practice",invoke.call_args.args)
        deliver.assert_called_once_with("upload","beta","301")

    def test_beta_preflight_refuses_old_or_incompatible_servers_before_fastlane(self):
        verify = self.stub(ship, "verify", return_value=(None, SHA, "ios/v1.0-beta.305", "hash"))
        self.stub(ship, "green")
        invoke = self.stub(ship, "run")
        connect = self.stub(ship.http.client, "HTTPSConnection")
        client = connect.return_value
        response = client.getresponse.return_value
        for status, body, expected in [
                (404, b"{}", "returned 404"),
                (200, b"<html>not an API</html>", "Cannot verify"),
                (200, b" " * 4097, "Oversized"),
                (200, b'{"ok":true}', "voiceStudy"),
                (200, b'{"voiceStudy":true,"sponsoredPractice":true}', "voiceStudy"),
                (200, b'{"voiceStudy":2,"sponsoredPractice":true}', "voiceStudy"),
                (200, b'{"voiceStudy":1,"sponsoredPractice":1}', "PRACTICE_BUILDS"),
                (200, b'{"voiceStudy":1,"sponsoredPractice":false}', "PRACTICE_BUILDS")]:
            with self.subTest(body=body[:65]):
                response.status = status
                response.read.return_value = body
                with self.assertRaisesRegex(SystemExit,expected):
                    ship.deliver("upload","beta","305")
                verify.assert_called_with("beta","305",expected_sponsorship=True)
                connect.assert_called_with(ship.CHANNELS["beta"][3],timeout=15)
                client.request.assert_called_with("GET","/v1/capabilities?build=305")
        invoke.assert_not_called()
        connect.reset_mock()
        with self.assertRaisesRegex(SystemExit,"Build must"):
            ship.probe_beta("305&build=306")
        connect.assert_not_called()

    def test_successful_build_probe_and_base_monitor_are_distinct(self):
        client = self.stub(ship.http.client, "HTTPSConnection").return_value
        response = client.getresponse.return_value
        response.status = 200
        response.read.return_value = b'{"voiceStudy":1,"sponsoredPractice":true}'
        ship.probe_maya("305")
        client.request.assert_called_once_with("GET", "/v1/capabilities?build=305")
        client.close.assert_called_once()
        with patch.object(ship, "probe_maya") as probe:
            response.status = 502
            with self.assertRaisesRegex(SystemExit,"/ready returned 502"):
                ship.probe_beta()
            probe.assert_not_called()

    def test_beta_upload_waits_for_the_automatic_api_deploy(self):
        client = self.stub(ship.http.client, "HTTPSConnection").return_value
        response = client.getresponse.return_value
        response.status = 200
        promote = self.stub(deploy, "service")
        self.stub(ship, "revision", side_effect=lambda ref: ref)
        ancestry = self.stub(ship, "is_ancestor", side_effect=lambda a, b: (a, b) == (OLD, SHA))
        diff = self.stub(ship, "read", return_value="")

        # Older server without a deployed commit on /health is blocked.
        response.read.return_value = b'{"ok":true}'
        with self.assertRaisesRegex(SystemExit, "does not report a deployed commit"):
            REAL_SYNC(SHA)
        response.read.return_value = b'{"ok":true,"commit":null}'
        with self.assertRaisesRegex(SystemExit, "does not report a deployed commit"):
            REAL_SYNC(SHA)

        # Older server with unchanged Service/ and render.yaml passes.
        response.read.return_value = json.dumps({"ok": True, "commit": OLD}).encode()
        REAL_SYNC(SHA)

        # Older server behind a Service/ change is blocked without triggering deploy.
        diff.side_effect = lambda *cmd: "40" if "rev-list" in cmd else "Service/http.mjs"
        with self.assertRaisesRegex(SystemExit, r"40 commits behind.*deploys it automatically"):
            REAL_SYNC(SHA)
        diff.side_effect = None
        diff.return_value = ""

        # Diverged branch is blocked.
        ancestry.side_effect = lambda a, b: False
        with self.assertRaisesRegex(SystemExit, "not in this build's history"):
            REAL_SYNC(SHA)

        # Newer server already containing this build's commit passes.
        ancestry.side_effect = lambda a, b: (a, b) == (SHA, OLD)
        REAL_SYNC(SHA)

        # Exact commit match passes immediately.
        response.read.return_value = json.dumps({"ok": True, "commit": SHA}).encode()
        REAL_SYNC(SHA)
        promote.assert_not_called()

    def test_check_server_verifies_health_capabilities_and_readiness(self):
        client = self.stub(ship.http.client, "HTTPSConnection").return_value
        self.stub(ship, "sync_server", side_effect=REAL_SYNC)
        self.stub(ship, "revision", side_effect=lambda ref: ref)

        def result(status, **body):
            r = Mock(status=status)
            r.read.return_value = json.dumps(body).encode()
            return r

        with self.assertRaisesRegex(SystemExit, "valid server hostname"):
            ship.check_server(SHA, host="bad host/path")
        with self.assertRaisesRegex(SystemExit, "1 to 9999"):
            ship.check_server(SHA, build="0")

        client.getresponse.side_effect = [
            result(200, ok=True, commit=SHA),
            result(404, error="unknown_route"),
        ]
        with self.assertRaisesRegex(SystemExit, "returned 404"):
            ship.check_server(SHA)

        client.getresponse.side_effect = [
            result(200, ok=True, commit=SHA),
            result(200, voiceStudy=1, sponsoredPractice=False),
            result(503, ok=False),
        ]
        with self.assertRaisesRegex(SystemExit, "returned 503"):
            ship.check_server(SHA)

        client.getresponse.side_effect = [
            result(200, ok=True, commit=SHA),
            result(200, voiceStudy=1, sponsoredPractice=False),
            result(200, ok=True),
        ]
        with self.assertRaisesRegex(SystemExit, "Live Maya \\(build 305\\): off"):
            ship.check_server(SHA, build="305", require_maya=True)

        client.getresponse.side_effect = [
            result(200, ok=True, commit=SHA),
            result(200, voiceStudy=1, sponsoredPractice=True),
            result(200, ok=True),
        ]
        ship.check_server(SHA, build="305", require_maya=True)
        self.assertEqual([call.args[:2] for call in client.request.call_args_list[-3:]],
                         [("GET", "/health"), ("GET", "/v1/capabilities?build=305"), ("GET", "/ready")])

    def test_submit_rechecks_live_build_after_signing(self):
        self.stub(ship,"read",return_value="")
        self.stub(ship,"revision",return_value=SHA)
        self.stub(ship,"green")
        ipa = self.root / "Export/test.ipa"
        ipa.parent.mkdir()
        ipa.write_bytes(b"fixture")
        self.stub(ship,"verify",return_value=(ipa,SHA,"ios/v1.0-beta.305",ship.digest(ipa)))
        build = self.stub(ship,"build")
        run = self.stub(ship,"run")
        client = self.stub(ship.http.client, "HTTPSConnection").return_value

        def result(status, **body):
            response = Mock(status=status)
            response.read.return_value = json.dumps(body).encode()
            return response
        ready = result(200, voiceStudy=1, sponsoredPractice=True)
        client.getresponse.side_effect = [ready, result(200,voiceStudy=1,sponsoredPractice=False)]
        with self.assertRaisesRegex(SystemExit,"PRACTICE_BUILDS"):
            ship.submit("beta","305",sponsored_practice=True)
        build.assert_called_once_with("beta","305",sponsored_practice=True)
        run.assert_not_called()
        client.getresponse.side_effect = [ready,result(200,ok=True),result(200,nonce="n"*43),
                                          result(401,error="sign_in")]
        ship.deliver("upload","beta","305")
        self.assertIn("pilot",run.call_args.args)
        self.assertEqual([call.args[:2] for call in client.request.call_args_list],
                         [("GET","/v1/capabilities?build=305")]*3 + [("GET","/ready"),
                          ("POST","/v1/challenge"),("POST","/v1/assist")])

    def test_public_beta_gateway_outage_blocks_upload(self):
        ipa = self.root / "Export/test.ipa"
        self.stub(ship, "verify", return_value=(ipa, SHA, "ios/v1.0-beta.297", "hash"))
        self.stub(ship, "green")
        practice = self.stub(ship,"probe_maya")
        invoke = self.stub(ship, "run")
        client = self.stub(ship.http.client, "HTTPSConnection").return_value
        client.getresponse.return_value.status = 502
        with self.assertRaisesRegex(SystemExit, "/ready returned 502"):
            ship.deliver("upload", "beta", "297")
        practice.assert_called_once_with("297")
        invoke.assert_not_called()
        client.close.assert_called_once()

    def test_upload_does_not_distribute_or_repeat(self):
        ipa = self.root/"Export/test.ipa"
        ipa.parent.mkdir()
        ipa.write_bytes(b"example")
        self.stub(ship, "verify", return_value=(ipa,SHA,"ios/v1.0-qa.300",ship.digest(ipa)))
        self.stub(ship, "green")
        invoke = self.stub(ship, "run")
        ship.deliver("upload","qa","300")
        args = invoke.call_args.args
        self.assertIn("--skip_submission",args)
        self.assertEqual(args[args.index("--distribute_external")+1],"false")
        with self.assertRaises(SystemExit):
            ship.deliver("upload","qa","300")
        with self.assertRaises(SystemExit):
            ship.deliver("draft","qa","300")
        self.assertEqual(invoke.call_count,2)
        self.assertEqual(invoke.call_args_list[0].args[-2:], ("scripts/check-encryption.py", ipa))

    def test_encryption_declaration_in_main_app_only(self):
        import zipfile
        check = runpy.run_path(str(Path(__file__).with_name("check-encryption.py")))["check"]
        check(Path(__file__).resolve().parents[1]/"Config/App.plist")
        ipa = self.root/"app.ipa"
        key = "ITSAppUsesNonExemptEncryption"
        for value in (None, True, "NO", 0, False):
            with zipfile.ZipFile(ipa, "w") as archive:
                archive.writestr("Payload/App.app/PlugIns/Keys.appex/Info.plist", plistlib.dumps({key:False}))
                archive.writestr("Payload/App.app/Info.plist", plistlib.dumps({} if value is None else {key:value}))
            if value is False:
                check(ipa)
            else:
                with self.assertRaisesRegex(SystemExit, key):
                    check(ipa)

    def test_annotated_tag_uses_verified_commit_and_pushes_one_ref(self):
        tag = "ios/v1.0-beta.297"
        self.stub(ship,"verify",return_value=(None,SHA,tag,"example"))
        self.stub(ship,"green")
        self.stub(ship,"read",side_effect=["","","existing"])
        invoke = self.stub(ship,"run")
        ship.deliver("tag","beta","297")
        self.assertEqual(invoke.call_args_list[0].args[0:5],("git","tag","-a",tag,SHA))
        self.assertEqual(invoke.call_args.args[-1],"refs/tags/"+tag+":refs/tags/"+tag)
        with self.assertRaises(SystemExit):
            ship.deliver("tag","beta","297")
        self.assertEqual(invoke.call_count,2)

    def test_draft_only_for_correct_published_tag(self):
        tag = "ios/v1.0-beta.297"
        self.stub(ship,"verify",return_value=(None,SHA,tag,"example"))
        self.stub(ship,"green")
        self.stub(ship,"read",side_effect=[OLD+" ref",SHA+" ref"])
        invoke = self.stub(ship,"run")
        with self.assertRaises(SystemExit):
            ship.deliver("draft","beta","297")
        invoke.assert_not_called()
        ship.deliver("draft","beta","297")
        args = invoke.call_args.args
        for flag in ["--verify-tag","--draft","--prerelease"]:
            self.assertIn(flag,args)
        self.assertFalse(any(".ipa" in arg for arg in args))

    def test_submit_checks_ci_before_build_and_does_not_resign_retry(self):
        self.stub(ship,"read",return_value="")
        self.stub(ship,"revision",return_value=SHA)
        self.stub(ship,"verify",return_value=(None,SHA,"tag","sum"))
        green=self.stub(ship,"green",side_effect=SystemExit("pending"))
        build=self.stub(ship,"build")
        deliver=self.stub(ship,"deliver")
        probe=self.stub(ship,"probe_maya",side_effect=SystemExit("incompatible service"))
        with self.assertRaisesRegex(SystemExit,"--sponsored-practice"):
            ship.submit("beta","301")
        green.assert_not_called()
        with self.assertRaisesRegex(SystemExit,"pending"):
            ship.submit("beta","301",sponsored_practice=True)
        probe.assert_not_called()
        build.assert_not_called()
        green.side_effect=None
        with self.assertRaisesRegex(SystemExit,"incompatible service"):
            ship.submit("beta","301",sponsored_practice=True)
        build.assert_not_called()
        deliver.assert_not_called()
        probe.side_effect=None
        ship.submit("beta","301",sponsored_practice=True)
        ship.folder("beta","301").mkdir(parents=True)
        ship.submit("beta","301",sponsored_practice=True)
        build.assert_called_once_with("beta","301",sponsored_practice=True)
        deliver.assert_called_with("upload","beta","301")

    def test_finish_resumes_draft_without_retagging_or_publishing_qa(self):
        tag="ios/v1.0-beta.297"
        self.stub(ship,"verify",return_value=(None,SHA,tag,"sum"))
        self.stub(ship,"green")
        deliver=self.stub(ship,"deliver")
        reads=self.stub(ship,"read",side_effect=["tag",SHA+" ref",
            json.dumps(dict(object=dict(type="tag",sha=OLD))),
            json.dumps(dict(object=dict(sha=SHA),message=f"NextBubble {tag}\n\nIPA SHA-256 sum")), "[]"])
        ship.finish("beta","297")
        deliver.assert_called_once_with("draft","beta","297")
        deliver.reset_mock()
        reads.side_effect=[""]
        ship.finish("qa","300")
        deliver.assert_called_once_with("tag","qa","300")

    def test_record_existing_never_creates_a_render_job(self):
        current=dict(id="existing",status="live",commit=dict(id=SHA))
        self.stub(deploy,"target",return_value=("id","app","main","https://example.org"))
        self.stub(deploy,"deployments",return_value=[current])
        self.stub(deploy,"ready")
        record=dict(id=4,environment="app",sha=SHA)
        link="https://dashboard.render.com/web/id/deploys/existing"
        reads=self.stub(deploy,"read",side_effect=["[]",json.dumps(record),json.dumps([record]),
            json.dumps([dict(state="success",log_url=link)])])
        report=self.stub(deploy,"report")
        for _ in range(2):
            deploy.service("record","qa",None,None)
        self.assertTrue(all(c.args[0]=="gh" for c in reads.call_args_list))
        report.assert_called_once_with("4","success","https://example.org",link)

    def test_wrong_service_or_automatic_deployment_rejected(self):
        sid, app, branch, root, health = deploy.TARGETS["qa"]
        service = dict(id=sid,name=app,branch=branch,rootDir=root,autoDeploy="no",
                       suspended="not_suspended",repo="https://github.com/"+ship.REPO,
                       serviceDetails=dict(url="https://"+app+".onrender.com", healthCheckPath=health,
                                           region="frankfurt",plan="free",numInstances=1))
        with patch.object(deploy,"read",return_value=json.dumps([dict(service=service)])):
            self.assertEqual(deploy.target("qa")[0],sid)
        for changes in [dict(autoDeploy="yes"),dict(branch="other"),dict(name="nextbubble-api")]:
            with patch.object(deploy,"read",return_value=json.dumps([dict(service=dict(service,**changes))])):
                with self.assertRaises(SystemExit):
                    deploy.target("qa")

    def test_beta_requires_one_always_on_instance(self):
        sid, app, branch, root, health = deploy.TARGETS["beta"]
        for plan, count in [("0.5c-512mb",1), ("free",1), ("0.5c-512mb",2)]:
            service = dict(id=sid,name=app,branch=branch,rootDir=root,autoDeploy="yes",
                           suspended="not_suspended",repo="https://github.com/"+ship.REPO,
                           serviceDetails=dict(url="https://"+app+".onrender.com", healthCheckPath=health,
                                               region="frankfurt",plan=plan,numInstances=count))
            with patch.object(deploy,"read",return_value=json.dumps([dict(service=service)])):
                if plan == "free" or count != 1:
                    with self.assertRaises(SystemExit):
                        deploy.target("beta")
                else:
                    self.assertEqual(deploy.target("beta")[0],sid)

    def test_deploy_pins_both_revisions_and_checks_health_before_success(self):
        current = dict(id="old",status="live",commit=dict(id=OLD))
        job = dict(id="new",status="live",commit=dict(id=SHA))
        self.stub(deploy,"target",return_value=("id","app","main","https://example.org"))
        self.stub(deploy,"revision",return_value=SHA)
        rows = self.stub(deploy,"deployments",return_value=[current])
        self.stub(deploy,"run")
        self.stub(deploy,"green")
        def respond(*cmd):
            if cmd[:2]==("git","ls-remote"):
                return SHA+" refs/heads/main"
            if cmd[0]=="gh":
                self.assertIn("auto_merge=false",cmd)
                return json.dumps(dict(sha=SHA,id=77,environment="app"))
            if cmd[0]=="render":
                self.assertEqual(cmd[cmd.index("--commit")+1],SHA)
                rows.return_value=[job]
                return json.dumps(job)
            return ""
        calls=self.stub(deploy,"read",side_effect=respond)
        report=self.stub(deploy,"report")
        ready=self.stub(deploy,"ready",side_effect=[SystemExit("503"),None])
        deploy.service("plan","qa",SHA,None)
        with self.assertRaises(SystemExit):
            deploy.service("apply","qa",SHA,"wrong")
        self.assertFalse(any(c.args[0] in ("gh","render") for c in calls.call_args_list))
        with self.assertRaises(SystemExit):
            deploy.service("apply","qa",SHA,OLD)
        self.assertEqual(report.call_args.args[1],"error")
        rows.return_value=[current]
        deploy.service("apply","qa",SHA,OLD)
        self.assertEqual(report.call_args.args[1],"success")
        self.assertEqual(ready.call_count,2)


if __name__ == "__main__":
    unittest.main()
