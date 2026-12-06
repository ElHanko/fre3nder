#!/usr/bin/env python3
"""Host-side tests for the Fre3nder management API."""

import grp
import errno
import http.client
import importlib.machinery
import importlib.util
import json
import os
import pathlib
import socket
import tempfile
import threading
import time
import types
import unittest
from unittest.mock import patch


ROOT = pathlib.Path(__file__).resolve().parents[1]
DAEMON = (
    ROOT
    / "configs/x2000/rootfs-overlay/usr/libexec/fre3nder/managementd"
)


def load_daemon():
    loader = importlib.machinery.SourceFileLoader(
        "fre3nder_managementd_test",
        str(DAEMON),
    )
    spec = importlib.util.spec_from_loader(
        "fre3nder_managementd_test",
        loader,
    )
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


class UnixHTTPConnection(http.client.HTTPConnection):
    def __init__(self, socket_path):
        super().__init__("localhost", timeout=2)
        self.socket_path = str(socket_path)

    def connect(self):
        self.sock = socket.socket(
            socket.AF_UNIX,
            socket.SOCK_STREAM,
        )
        self.sock.settimeout(self.timeout)
        self.sock.connect(self.socket_path)


class ManagementApiTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.home = self.root / "home"
        self.home.mkdir(mode=0o700)
        self.runtime = self.root / "run-management"
        self.runtime.mkdir(mode=0o700)
        self.root_status = self.root / "root-status"
        self.root_status.write_text("active\n")
        self.version = self.root / "VERSION"
        self.version.write_text("2026.5.a\n")
        self.web_status = self.root / "web-status"
        self.web_status.write_text("stopped\n")
        self.web_service = self.root / "web-service"
        self.web_service.write_text(
            "#!/bin/sh\n"
            "printf 'active\\n' > \"$FRE3NDER_TEST_WEB_STATUS\"\n"
        )
        self.web_service.chmod(0o755)
        os.environ["FRE3NDER_TEST_WEB_STATUS"] = str(
            self.web_status
        )
        self.addCleanup(
            os.environ.pop,
            "FRE3NDER_TEST_WEB_STATUS",
            None,
        )

        self.daemon = load_daemon()
        self.daemon.SOCKET_PATH = self.runtime / "api.sock"
        self.daemon.MAINTENANCE_STATE = (
            self.home / ".fre3nder/maintenance/enabled"
        )
        self.daemon.VERSION_FILE = self.version
        self.daemon.ROOT_STATUS = self.root_status
        self.daemon.WEB_STATUS = self.web_status
        self.daemon.WEB_SERVICE = self.web_service
        self.daemon.MANAGEMENT_GROUP = grp.getgrgid(
            os.getegid()
        ).gr_name
        self.daemon.ADMIN_UID_OVERRIDE = str(os.getuid())
        self.daemon.WEB_UID_OVERRIDE = str(os.getuid())
        self.daemon.clear_web_auth()

        self.daemon.prepare_socket()
        self.server = self.daemon.Server(
            str(self.daemon.SOCKET_PATH),
            self.daemon.Handler,
        )
        group = grp.getgrgid(os.getegid())
        os.chown(self.daemon.SOCKET_PATH, os.geteuid(), group.gr_gid)
        os.chmod(self.daemon.SOCKET_PATH, 0o660)
        self.thread = threading.Thread(
            target=self.server.serve_forever,
            daemon=True,
        )
        self.thread.start()
        self.addCleanup(self.stop_server)

    def stop_server(self):
        self.server.shutdown()
        self.server.server_close()
        self.daemon.SOCKET_PATH.unlink(missing_ok=True)

    def request_full(self, method, path, body=None, headers=None):
        connection = UnixHTTPConnection(self.daemon.SOCKET_PATH)
        connection.request(
            method,
            path,
            body=body,
            headers=headers or {},
        )
        response = connection.getresponse()
        response_body = response.read().decode("utf-8")
        response_headers = dict(response.getheaders())
        connection.close()
        return response.status, response_body, response_headers

    def request(self, method, path):
        status, body, _headers = self.request_full(method, path)
        return status, body

    def browser_headers(self, extra=None):
        headers = {
            "Host": "printer.test:8081",
            "Origin": "http://printer.test:8081",
        }
        headers.update(extra or {})
        return headers

    def timezone_fixture(self):
        from test_system_timezone import fixture
        fixture(self.daemon.system_timezone, self.root)
        runtime = self.root / "time"
        runtime.mkdir()
        self.daemon.system_timezone.activate(runtime)
        return runtime

    def test_timezone_api_selection_activation_and_existing_utc_contract(self):
        runtime = self.timezone_fixture()
        route = "/fre3nder/api/v1/system/timezone"
        status, body = self.request("GET", route)
        state = json.loads(body)["timezone"]
        self.assertEqual(status, 200)
        self.assertEqual(state["configured"], "Etc/UTC")
        self.assertFalse(state["reboot_required"])
        self.assertIn("America/Indiana/Indianapolis", state["available"])
        with patch.object(self.daemon.Handler, "is_screen_peer", return_value=True), \
             patch.object(self.daemon.subprocess, "run", side_effect=AssertionError("No commands or reboots")):
            status, body, _ = self.request_full("POST", route, json.dumps({"timezone": "Europe/Berlin"}),
                                               {"Content-Type": "application/json"})
        self.assertEqual(status, 200, body)
        self.assertEqual(json.loads(body)["timezone"], {"active": "Etc/UTC", "configured": "Europe/Berlin", "reboot_required": True})
        (runtime / "timezone").unlink()
        self.daemon.system_timezone.activate(runtime)
        status, body = self.request("GET", route)
        self.assertFalse(json.loads(body)["timezone"]["reboot_required"])
        with patch.object(self.daemon.system_info, "snapshot", return_value={"runtime": self.daemon.system_info.runtime()}):
            status, body = self.request("GET", "/fre3nder/api/v1/system/details")
        self.assertEqual(status, 200)
        self.assertTrue(json.loads(body)["system"]["runtime"]["system_time"].endswith("+00:00"))
        status, body = self.request("GET", "/fre3nder/api/v1/system")
        self.assertEqual(set(json.loads(body)["system"]), {"version", "root_status"})

    def test_timezone_api_rejects_invalid_payloads_and_unsafe_storage(self):
        self.timezone_fixture()
        route = "/fre3nder/api/v1/system/timezone"
        with patch.object(self.daemon.Handler, "is_screen_peer", return_value=True):
            for payload in ({}, {"timezone": "Europe/Berlin", "extra": 1}, {"timezone": "../etc/passwd"},
                            {"timezone": "/etc/localtime"}, {"timezone": "Unknown/City"}, {"timezone": ["Etc/UTC"]}):
                status, body, _ = self.request_full("POST", route, json.dumps(payload), {"Content-Type": "application/json"})
                self.assertEqual(status, 400, body)
            selected = self.home / ".fre3nder/system/timezone"
            selected.parent.parent.mkdir(mode=0o700)
            selected.parent.mkdir(mode=0o700)
            protected = self.root / "protected"
            protected.write_text("preserved")
            selected.symlink_to(protected)
            status, body, _ = self.request_full("POST", route, '{"timezone":"Europe/Berlin"}', {"Content-Type": "application/json"})
            self.assertEqual(status, 409, body)
            self.assertEqual(protected.read_text(), "preserved")
        self.root_status.write_text("degraded\n")
        with patch.object(self.daemon.Handler, "is_screen_peer", return_value=True):
            status, body, _ = self.request_full("POST", route, '{"timezone":"Etc/UTC"}', {"Content-Type": "application/json"})
            self.assertEqual(status, 409)

    def test_timezone_api_uses_existing_browser_and_screen_authorization(self):
        self.timezone_fixture()
        self.daemon.set_maintenance(True)
        route = "/fre3nder/api/v1/system/timezone"
        payload = '{"timezone":"Europe/Berlin"}'
        headers = self.browser_headers({"Content-Type": "application/json"})
        self.daemon.ADMIN_UID_OVERRIDE = "99999"
        status, _ = self.request("GET", route)
        self.assertEqual(status, 401)
        status, _, _ = self.request_full("POST", route, payload, headers)
        self.assertEqual(status, 401)
        token = self.daemon.create_web_session()
        headers["Cookie"] = f"{self.daemon.SESSION_COOKIE_NAME}={token}"
        status, _, _ = self.request_full("POST", route, payload, headers)
        self.assertEqual(status, 403)
        headers["X-Fre3nder-CSRF"] = self.daemon._sessions[token]["csrf"]
        status, body, _ = self.request_full("POST", route, payload, headers)
        self.assertEqual(status, 200, body)
        headers["Origin"] = "http://untrusted.test"
        status, _, _ = self.request_full("POST", route, payload, headers)
        self.assertEqual(status, 403)
        self.daemon.WEB_UID_OVERRIDE = "99999"
        status, _ = self.request("GET", route)
        self.assertEqual(status, 403)
        with patch.object(self.daemon.Handler, "is_screen_peer", return_value=True):
            status, _ = self.request("GET", route)
            self.assertEqual(status, 200)

    def test_system_and_default_maintenance_status(self):
        status, body = self.request(
            "GET",
            "/fre3nder/api/v1/system",
        )
        self.assertEqual(status, 200)
        self.assertIn('"version":"2026.5.a"', body)
        self.assertIn('"root_status":"active"', body)

        status, body = self.request(
            "GET",
            "/fre3nder/api/v1/maintenance",
        )
        self.assertEqual(status, 200)
        self.assertIn('"enabled":false', body)

    def test_system_details_require_root_or_a_paired_web_peer(self):
        path = "/fre3nder/api/v1/system/details"
        private = {"platform": {"hostname": "printer.test"}, "network": {"interfaces": []}}
        with patch.object(self.daemon, "mutation_uids", return_value={0}), \
                patch.object(self.daemon, "web_uids", return_value={41000}), \
                patch.object(self.daemon.system_info, "snapshot", return_value=private) as snapshot:
            with patch.object(self.daemon.Handler, "peer_uid", return_value=41001):
                status, _ = self.request("GET", path)
                self.assertEqual(status, 403)
            with patch.object(self.daemon.Handler, "peer_uid", return_value=41000):
                status, _ = self.request("GET", path)
                self.assertEqual(status, 401)
            snapshot.assert_not_called()
            with patch.object(self.daemon.Handler, "peer_uid", return_value=0):
                status, body = self.request("GET", path)
                self.assertEqual(status, 200)
                self.assertEqual(json.loads(body)["system"], private)
            self.daemon.set_maintenance(True)
            token = self.daemon.create_web_session()
            headers = {"Cookie": f"fre3nder_admin={token}"}
            with patch.object(self.daemon.Handler, "peer_uid", return_value=41001):
                status, _, _ = self.request_full("GET", path, headers=headers)
                self.assertEqual(status, 403, "a session must not authorize another local UID")
            with patch.object(self.daemon.Handler, "peer_uid", return_value=41000):
                status, body, _ = self.request_full("GET", path, headers=headers)
                self.assertEqual(status, 200)
                self.assertEqual(json.loads(body)["operation"], "system-details")
                self.daemon._sessions[token]["last_seen"] -= self.daemon.SESSION_IDLE_SECONDS + 1
                status, _, _ = self.request_full("GET", path, headers=headers)
                self.assertEqual(status, 401)
                token = self.daemon.create_web_session()
                self.daemon.set_maintenance(False)
                status, _, _ = self.request_full("GET", path, headers={"Cookie": f"fre3nder_admin={token}"})
                self.assertEqual(status, 401)

    def test_system_details_do_not_expand_public_status_or_mutate(self):
        with patch.object(self.daemon.system_info, "snapshot", return_value={"platform": {}}), \
                patch.object(self.daemon, "refresh_web") as refresh, \
                patch.object(self.daemon, "set_maintenance") as set_maintenance, \
                patch.object(self.daemon.apps, "overview") as apps, \
                patch.object(self.daemon, "ota_status") as ota:
            status, body = self.request("GET", "/fre3nder/api/v1/system/details")
            self.assertEqual(status, 200, body)
            self.assertFalse(self.daemon.MAINTENANCE_STATE.exists())
            for action in (refresh, set_maintenance, apps, ota):
                action.assert_not_called()
            status, body = self.request("GET", "/fre3nder/api/v1/system")
            self.assertEqual(status, 200)
            self.assertEqual(json.loads(body)["system"], {"version": "2026.5.a", "root_status": "active"})
            status, _ = self.request("POST", "/fre3nder/api/v1/system/details")
            self.assertEqual(status, 404)

    def test_network_status_is_read_only_and_local(self):
        path = "/fre3nder/api/v1/network/status"
        network = {"lan": {"present": False, "connected": False},
                   "wlan": {"present": True, "connected": True, "signal_dbm": -65}}
        with patch.object(self.daemon, "mutation_uids", return_value={0}), \
                patch.object(self.daemon.system_info, "network_status", return_value=network) as snapshot:
            with patch.object(self.daemon.Handler, "peer_uid", return_value=41001), \
                    patch.object(self.daemon.Handler, "is_screen_peer", return_value=False):
                status, _ = self.request("GET", path)
                self.assertEqual(status, 403)
            snapshot.assert_not_called()
            for uid, screen in ((0, False), (41001, True)):
                with patch.object(self.daemon.Handler, "peer_uid", return_value=uid), \
                        patch.object(self.daemon.Handler, "is_screen_peer", return_value=screen):
                    status, body = self.request("GET", path)
                    self.assertEqual(status, 200, body)
                    self.assertEqual(json.loads(body), {
                        "api_version": 1, "ok": True, "operation": "network-status", "network": network,
                    })
                    status, _ = self.request("POST", path)
                    self.assertEqual(status, 404)
            self.assertEqual(snapshot.call_count, 2)

    def test_enable_disable_is_persistent_and_refreshes_web(self):
        status, body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/enable",
        )
        self.assertEqual(status, 200)
        self.assertIn('"enabled":true', body)
        self.assertEqual(
            self.daemon.MAINTENANCE_STATE.read_text(),
            "enabled\n",
        )
        self.assertEqual(self.web_status.read_text(), "active\n")

        status, body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/disable",
        )
        self.assertEqual(status, 200)
        self.assertIn('"enabled":false', body)
        self.assertFalse(self.daemon.MAINTENANCE_STATE.exists())

    def test_repeated_enable_does_not_refresh_active_web(self):
        status, _body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/enable",
        )
        self.assertEqual(status, 200)

        with patch.object(
            self.daemon, "refresh_web", wraps=self.daemon.refresh_web,
        ) as refresh:
            status, body = self.request(
                "POST",
                "/fre3nder/api/v1/maintenance/enable",
            )
            refresh.assert_not_called()

        self.assertEqual(status, 200)
        self.assertEqual(
            json.loads(body)["maintenance"],
            {"enabled": True, "web_status": "active"},
        )

    def test_enable_refreshes_web_unless_already_enabled_and_active(self):
        for enabled, web_status in (
            (False, "active"),
            (True, "stopped"),
            (True, "unknown"),
        ):
            with self.subTest(enabled=enabled, web_status=web_status):
                self.daemon.set_maintenance(enabled)
                self.web_status.write_text(web_status + "\n")
                with patch.object(
                    self.daemon, "refresh_web", wraps=self.daemon.refresh_web,
                ) as refresh:
                    status, _body = self.request(
                        "POST",
                        "/fre3nder/api/v1/maintenance/enable",
                    )
                    refresh.assert_called_once_with()
                self.assertEqual(status, 200)
                self.assertEqual(self.web_status.read_text(), "active\n")

    def test_invalid_state_fails_closed(self):
        self.daemon.MAINTENANCE_STATE.parent.mkdir(
            parents=True,
        )
        self.daemon.MAINTENANCE_STATE.write_text("maybe\n")
        self.daemon.MAINTENANCE_STATE.chmod(0o644)
        status, body = self.request(
            "GET",
            "/fre3nder/api/v1/maintenance",
        )
        self.assertEqual(status, 500)
        self.assertIn('"code":"internal-error"', body)
        self.assertNotIn(str(self.daemon.MAINTENANCE_STATE), body)

    def test_unsafe_state_mode_fails_closed(self):
        self.daemon.MAINTENANCE_STATE.parent.mkdir(
            parents=True,
        )
        self.daemon.MAINTENANCE_STATE.write_text("enabled\n")
        self.daemon.MAINTENANCE_STATE.chmod(0o666)
        status, body = self.request(
            "GET",
            "/fre3nder/api/v1/maintenance",
        )
        self.assertEqual(status, 500)
        self.assertIn('"code":"internal-error"', body)

    def test_mutation_rejects_non_admin_peer(self):
        handler = object.__new__(
            self.daemon.Handler
        )
        handler.peer_uid = lambda: os.getuid() + 10000
        with self.assertRaises(self.daemon.ManagementError) as raised:
            handler.require_admin()
        self.assertEqual(raised.exception.status, 403)
        self.assertEqual(raised.exception.code, "forbidden")

    def enable_maintenance_and_pair(self):
        status, _body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/enable",
        )
        self.assertEqual(status, 200)

        status, body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/unlock",
        )
        self.assertEqual(status, 200)
        code = json.loads(body)["auth"]["pairing_code"]
        self.assertRegex(code, r"^\d{6}$")

        payload = json.dumps({"code": code}).encode("utf-8")
        status, body, headers = self.request_full(
            "POST",
            "/fre3nder/api/v1/auth/unlock",
            body=payload,
            headers=self.browser_headers(
                {"Content-Type": "application/json"}
            ),
        )
        self.assertEqual(status, 200, body)
        auth = json.loads(body)["auth"]
        self.assertTrue(auth["authenticated"])
        csrf = auth["csrf_token"]
        self.assertIsInstance(csrf, str)
        self.assertTrue(csrf)
        cookie = headers["Set-Cookie"].split(";", 1)[0]
        return cookie, csrf

    def test_browser_pairing_session_and_browser_lock(self):
        status, body, _headers = self.request_full(
            "GET",
            "/fre3nder/api/v1/auth/session",
        )
        self.assertEqual(status, 200)
        self.assertIn('"authenticated":false', body)

        cookie, csrf = self.enable_maintenance_and_pair()

        status, body, _headers = self.request_full(
            "GET",
            "/fre3nder/api/v1/auth/session",
            headers={"Cookie": cookie},
        )
        self.assertEqual(status, 200)
        self.assertIn('"authenticated":true', body)

        status, body, headers = self.request_full(
            "POST",
            "/fre3nder/api/v1/auth/lock",
            headers=self.browser_headers({
                "Cookie": cookie,
                "X-Fre3nder-CSRF": csrf,
            }),
        )
        self.assertEqual(status, 200)
        self.assertIn('"authenticated":false', body)
        self.assertIn("Max-Age=0", headers["Set-Cookie"])

        status, body, _headers = self.request_full(
            "GET",
            "/fre3nder/api/v1/auth/session",
            headers={"Cookie": cookie},
        )
        self.assertEqual(status, 200)
        self.assertIn('"authenticated":false', body)

    def test_pairing_is_one_time_and_has_bounded_attempts(self):
        status, _body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/enable",
        )
        self.assertEqual(status, 200)

        status, body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/unlock",
        )
        self.assertEqual(status, 200)
        code = json.loads(body)["auth"]["pairing_code"]

        wrong = b'{"code":"000000"}'
        if code == "000000":
            wrong = b'{"code":"999999"}'

        for _ in range(self.daemon.PAIRING_MAX_ATTEMPTS):
            status, _body, _headers = self.request_full(
                "POST",
                "/fre3nder/api/v1/auth/unlock",
                body=wrong,
                headers=self.browser_headers({"Content-Type": "application/json"}),
            )
            self.assertEqual(status, 401)

        payload = json.dumps({"code": code}).encode("utf-8")
        status, _body, _headers = self.request_full(
            "POST",
            "/fre3nder/api/v1/auth/unlock",
            body=payload,
            headers=self.browser_headers({"Content-Type": "application/json"}),
        )
        self.assertEqual(status, 401)

    def test_root_lock_and_maintenance_disable_revoke_sessions(self):
        cookie, csrf = self.enable_maintenance_and_pair()

        status, _body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/lock",
        )
        self.assertEqual(status, 200)

        status, body, _headers = self.request_full(
            "GET",
            "/fre3nder/api/v1/auth/session",
            headers={"Cookie": cookie},
        )
        self.assertEqual(status, 200)
        self.assertIn('"authenticated":false', body)

        cookie, csrf = self.enable_maintenance_and_pair()
        status, _body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/disable",
        )
        self.assertEqual(status, 200)

        status, body, _headers = self.request_full(
            "GET",
            "/fre3nder/api/v1/auth/session",
            headers={"Cookie": cookie},
        )
        self.assertEqual(status, 200)
        self.assertIn('"authenticated":false', body)

    def test_unlock_requires_enabled_maintenance(self):
        status, body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/unlock",
        )
        self.assertEqual(status, 409)
        self.assertIn('"code":"maintenance-disabled"', body)

    def test_browser_unlock_rejects_port80_origin(self):
        status, _body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/enable",
        )
        self.assertEqual(status, 200)
        status, body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/unlock",
        )
        self.assertEqual(status, 200)
        code = json.loads(body)["auth"]["pairing_code"]
        payload = json.dumps({"code": code}).encode("utf-8")

        status, body, _headers = self.request_full(
            "POST",
            "/fre3nder/api/v1/auth/unlock",
            body=payload,
            headers={
                "Host": "printer.test:8081",
                "Origin": "http://printer.test",
                "Content-Type": "application/json",
            },
        )
        self.assertEqual(status, 403)
        self.assertIn('"code":"origin-invalid"', body)

    def test_browser_lock_requires_csrf(self):
        cookie, csrf = self.enable_maintenance_and_pair()

        status, body, _headers = self.request_full(
            "POST",
            "/fre3nder/api/v1/auth/lock",
            headers=self.browser_headers({"Cookie": cookie}),
        )
        self.assertEqual(status, 403)
        self.assertIn('"code":"csrf-invalid"', body)

        status, body, _headers = self.request_full(
            "POST",
            "/fre3nder/api/v1/auth/lock",
            headers=self.browser_headers({
                "Cookie": cookie,
                "X-Fre3nder-CSRF": csrf,
            }),
        )
        self.assertEqual(status, 200)
        self.assertIn('"authenticated":false', body)

    def test_pairing_and_sessions_expire(self):
        status, _body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/enable",
        )
        self.assertEqual(status, 200)
        status, body = self.request(
            "POST",
            "/fre3nder/api/v1/maintenance/unlock",
        )
        self.assertEqual(status, 200)
        code = json.loads(body)["auth"]["pairing_code"]
        self.daemon._pairing["expires"] = 0
        payload = json.dumps({"code": code}).encode("utf-8")
        status, _body, _headers = self.request_full(
            "POST",
            "/fre3nder/api/v1/auth/unlock",
            body=payload,
            headers=self.browser_headers({"Content-Type": "application/json"}),
        )
        self.assertEqual(status, 401)

        cookie, _csrf = self.enable_maintenance_and_pair()
        token = cookie.split("=", 1)[1]
        self.daemon._sessions[token]["last_seen"] -= (
            self.daemon.SESSION_IDLE_SECONDS + 1
        )
        status, body, _headers = self.request_full(
            "GET",
            "/fre3nder/api/v1/auth/session",
            headers={"Cookie": cookie},
        )
        self.assertEqual(status, 200)
        self.assertIn('"authenticated":false', body)

        cookie, _csrf = self.enable_maintenance_and_pair()
        token = cookie.split("=", 1)[1]
        self.daemon._sessions[token]["created"] -= (
            self.daemon.SESSION_MAX_SECONDS + 1
        )
        status, body, _headers = self.request_full(
            "GET",
            "/fre3nder/api/v1/auth/session",
            headers={"Cookie": cookie},
        )
        self.assertEqual(status, 200)
        self.assertIn('"authenticated":false', body)

    def test_unknown_endpoint_is_rejected(self):
        status, body = self.request(
            "GET",
            "/fre3nder/api/v1/nope",
        )
        self.assertEqual(status, 404)
        self.assertIn('"code":"not-found"', body)

    def setup_ota(self):
        self.daemon.OTA_PACKAGES = self.root / "ota/packages"
        self.daemon.OTA_PACKAGES.mkdir(parents=True, mode=0o755)
        self.daemon.OTA_EXECUTION = self.runtime / "ota-execution.json"
        self.daemon.OTA_UPLOAD_BUFFER = self.root / "home/.tmp/fre3nder/lighttpd"
        self.daemon.OTA_UPLOAD_BUFFER.mkdir(parents=True, mode=0o700)
        self.core_state = {"transaction": None, "activation": None, "known_good": None, "busy": False}
        self.core_calls = []
        self.block_core = None

        def core(operation, arguments=()):
            if operation == "status":
                return {"api_version": 1, "ok": True, "operation": operation, **self.core_state}
            self.core_calls.append((operation, arguments))
            if self.block_core:
                self.block_core.wait(5)
            return {"api_version": 1, "ok": True, "operation": operation, "package": {"version": "fixture"}}

        mocked = patch.object(self.daemon, "run_ota_core", side_effect=core)
        self.addCleanup(mocked.stop)
        mocked.start()
        cookie, csrf = self.enable_maintenance_and_pair()
        return self.browser_headers({"Cookie": cookie, "X-Fre3nder-CSRF": csrf})

    def ota_request(self, operation, payload=None, headers=None):
        return self.request_full(
            "POST", "/fre3nder/api/v1/ota/" + operation,
            body=json.dumps(payload or {}).encode(),
            headers={**(headers or {}), "Content-Type": "application/json"},
        )

    def upload(self, body, headers, extra=None):
        return self.request_full(
            "POST", "/fre3nder/api/v1/ota/upload", body=body,
            headers={**headers, "Content-Type": "application/octet-stream", "X-Fre3nder-Filename": "fixture.ota", **(extra or {})},
        )

    def wait_execution(self):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            with self.daemon._ota_lock:
                state = self.daemon._execution
            if state and state["state"] not in ("running", "uploading"):
                return state
            time.sleep(0.01)
        self.fail("Core operation did not complete")

    def test_streaming_upload_publishes_atomically_and_verifies(self):
        headers = self.setup_ota()
        self.block_core = threading.Event()
        self.addCleanup(self.block_core.set)
        body = b"package fixture" * 20000
        status, response, _ = self.upload(body, headers)
        self.assertEqual(status, 202, response)
        accepted = json.loads(response)["execution"]
        path = self.daemon.package_path(accepted["package_id"])
        self.assertEqual(path.read_bytes(), body)
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        self.assertFalse(list(path.parent.glob("*.part")))
        self.assertEqual(accepted["operation"], "verify")
        status, response, _ = self.request_full("GET", "/fre3nder/api/v1/ota/status", headers=headers)
        self.assertEqual(status, 200)
        state = json.loads(response)["ota"]
        self.assertEqual(state["execution"]["id"], accepted["id"])
        self.assertEqual(state["execution"]["state"], "running")
        self.assertEqual(state["packages"][0]["id"], accepted["package_id"])
        # A reload fetches the same session/CSRF and execution, without repeating it.
        status, auth, _ = self.request_full("GET", "/fre3nder/api/v1/auth/session", headers=headers)
        self.assertEqual(json.loads(auth)["auth"]["csrf_token"], headers["X-Fre3nder-CSRF"])
        self.block_core.set()
        self.assertEqual(self.wait_execution()["state"], "succeeded")
        self.assertEqual(self.core_calls, [("verify", [str(path)])])

    def test_upload_signed_package_runs_real_verifier(self):
        headers = self.setup_ota()
        loader = importlib.machinery.SourceFileLoader("ota_upload_fixture", str(ROOT / "tests/test-x2000-ota-verify"))
        spec = importlib.util.spec_from_loader(loader.name, loader)
        fixture = importlib.util.module_from_spec(spec)
        loader.exec_module(fixture)
        private_key, public_key = fixture.generate_keys(self.root)
        source = self.root / "signed.ota"
        fixture.make_package(source, private_key, public_key)
        fallback = self.daemon.run_ota_core

        def core(operation, arguments=()):
            if operation == "verify":
                return fixture.module.verify_response(arguments[0], public_key)
            return fallback(operation, arguments)

        with patch.object(self.daemon, "run_ota_core", side_effect=core):
            status, body, _ = self.upload(source.read_bytes(), headers)
            self.assertEqual(status, 202, body)
            completed = self.wait_execution()
            self.assertEqual(completed["state"], "succeeded")
            self.assertEqual(completed["result"]["package"]["status"], "valid")

    def test_failed_core_is_reported_without_automatic_retry(self):
        headers = self.setup_ota()
        package_id = "a" * 32
        path = self.daemon.OTA_PACKAGES / (package_id + ".ota")
        path.write_bytes(b"fixture")
        path.chmod(0o600)
        fallback = self.daemon.run_ota_core

        def core(operation, arguments=()):
            if operation == "preflight":
                raise self.daemon.ManagementError(409, "ota-operation-failed", "fixture preflight failure")
            return fallback(operation, arguments)

        with patch.object(self.daemon, "run_ota_core", side_effect=core) as mocked:
            status, _, _ = self.ota_request("preflight", {"package_id": package_id}, headers)
            self.assertEqual(status, 202)
            completed = self.wait_execution()
            self.assertEqual(completed["state"], "failed")
            self.assertEqual(completed["error"]["message"], "fixture preflight failure")
            for _ in range(2):
                status, body, _ = self.request_full("GET", "/fre3nder/api/v1/ota/status", headers=headers)
                self.assertEqual(json.loads(body)["ota"]["execution"]["state"], "failed")
            self.assertEqual(sum(call.args[0] == "preflight" for call in mocked.call_args_list), 1)

    def test_upload_limits_types_space_and_paths(self):
        headers = self.setup_ota()
        cases = [
            ({"Content-Length": str(96 * 1024 * 1024 + 1)}, 413),
            ({"Content-Length": "0"}, 413),
            ({"Content-Type": "multipart/form-data"}, 415),
            ({"X-Fre3nder-Filename": "file.fre3app"}, 400),
            ({"X-Fre3nder-Filename": "..%2Ffile.ota"}, 400),
            ({"Transfer-Encoding": "chunked"}, 400),
        ]
        for extra, expected in cases:
            with self.subTest(extra=extra):
                status, body, _ = self.upload(b"x", headers, extra)
                self.assertEqual(status, expected, body)
        with patch.object(self.daemon.os, "statvfs", return_value=types.SimpleNamespace(f_bavail=1, f_frsize=4096)):
            status, _, _ = self.upload(b"x", headers)
            self.assertEqual(status, 507)
        self.assertFalse(list(self.daemon.OTA_PACKAGES.iterdir()))
        self.assertFalse(self.core_calls)

    def test_upload_early_eof_cleans_staging(self):
        headers = self.setup_ota()
        connection = UnixHTTPConnection(self.daemon.SOCKET_PATH)
        connection.connect()
        connection.putrequest("POST", "/fre3nder/api/v1/ota/upload", skip_host=True)
        for key, value in {**headers, "Content-Type": "application/octet-stream", "X-Fre3nder-Filename": "fixture.ota", "Content-Length": "10000"}.items():
            connection.putheader(key, value)
        connection.endheaders(b"partial")
        connection.sock.shutdown(socket.SHUT_WR)
        response = connection.getresponse()
        self.assertEqual(response.status, 400, response.read())
        connection.close()
        self.assertFalse(list(self.daemon.OTA_PACKAGES.iterdir()))
        self.assertFalse(self.core_calls)

    def test_upload_enospc_collision_and_symlinks(self):
        headers = self.setup_ota()
        with patch.object(self.daemon.os, "fsync", side_effect=[None, OSError(errno.ENOSPC, "fixture full"), None]):
            status, body, _ = self.upload(b"body", headers)
            self.assertEqual(status, 507, body)
        self.assertFalse(list(self.daemon.OTA_PACKAGES.iterdir()))
        package_id = "a" * 32
        path = self.daemon.OTA_PACKAGES / (package_id + ".ota")
        path.write_bytes(b"original")
        with patch.object(self.daemon.secrets, "token_hex", return_value=package_id):
            status, body, _ = self.upload(b"replacement", headers)
            self.assertEqual(status, 400, body)
        self.assertEqual(path.read_bytes(), b"original")
        path.unlink()
        path.symlink_to(self.version)
        status, _, _ = self.ota_request("verify", {"package_id": package_id}, headers)
        self.assertNotEqual(status, 202)
        path.unlink()
        self.daemon.OTA_PACKAGES.rmdir()
        self.daemon.OTA_PACKAGES.symlink_to(self.home, target_is_directory=True)
        status, _, _ = self.upload(b"body", headers)
        self.assertEqual(status, 409)

    def test_ota_requires_paired_session_csrf_origin_and_web_peer(self):
        headers = self.setup_ota()
        for extra, expected in [
            ({"Cookie": ""}, 401), ({"X-Fre3nder-CSRF": "bad"}, 403),
            ({"Origin": "http://printer.test"}, 403),
            ({"Host": "other.test:8081"}, 403),
        ]:
            status, body, _ = self.upload(b"body", {**headers, **extra})
            self.assertEqual(status, expected, body)
        with patch.object(self.daemon, "web_uids", return_value=set()):
            status, _, _ = self.upload(b"body", headers)
            self.assertEqual(status, 403)
        status, _, _ = self.request_full("GET", "/fre3nder/api/v1/ota/status")
        self.assertEqual(status, 401)
        self.daemon.clear_web_auth()
        status, _, _ = self.upload(b"body", headers)
        self.assertEqual(status, 401)
        self.assertFalse(self.core_calls)

    def test_fixed_arguments_transaction_and_conflicts(self):
        headers = self.setup_ota()
        package_id = "a" * 32
        transaction_id = "b" * 32
        path = self.daemon.OTA_PACKAGES / (package_id + ".ota")
        path.write_bytes(b"fixture")
        path.chmod(0o600)
        self.block_core = threading.Event()
        self.addCleanup(self.block_core.set)
        status, body, _ = self.ota_request("write", {"package_id": package_id, "transaction_id": transaction_id}, headers)
        self.assertEqual(status, 202, body)
        status, _, _ = self.ota_request("write", {"package_id": package_id, "transaction_id": transaction_id}, headers)
        self.assertEqual(status, 409)
        status, _, _ = self.upload(b"body", headers)
        self.assertEqual(status, 409)
        self.block_core.set()
        self.wait_execution()
        self.assertEqual(self.core_calls, [("write", [str(path), transaction_id])])
        status, _, _ = self.ota_request("backup-plan", {"package_id": package_id, "home": "home", "sys": "usb"}, headers)
        self.assertEqual(status, 400)
        status, _, _ = self.ota_request("verify", {"package_id": package_id, "path": "/dev/fixture"}, headers)
        self.assertEqual(status, 400)
        self.core_state["busy"] = True
        status, _, _ = self.ota_request("verify", {"package_id": package_id}, headers)
        self.assertEqual(status, 409)

    def test_lost_browser_response_does_not_stop_core(self):
        headers = self.setup_ota()
        self.block_core = threading.Event()
        self.addCleanup(self.block_core.set)
        package_id = "a" * 32
        path = self.daemon.OTA_PACKAGES / (package_id + ".ota")
        path.write_bytes(b"fixture")
        path.chmod(0o600)
        connection = UnixHTTPConnection(self.daemon.SOCKET_PATH)
        connection.request("POST", "/fre3nder/api/v1/ota/verify", body=json.dumps({"package_id": package_id}), headers={**headers, "Content-Type": "application/json"})
        connection.close()
        self.block_core.set()
        self.assertEqual(self.wait_execution()["state"], "succeeded")
        self.assertEqual(len(self.core_calls), 1)

    def test_core_adapter_response_validation_and_errors(self):
        # Test the real process adapter without invoking an OTA operation.
        for stdout, code, expected in [
            ("not json", 0, "ota-core-unavailable"),
            ('{"api_version":2,"ok":true,"operation":"write"}', 0, "ota-core-invalid"),
            ('{"api_version":1,"ok":false,"operation":"write","error":"fixture failure"}', 1, "ota-operation-failed"),
        ]:
            with patch.object(self.daemon.subprocess, "run", return_value=types.SimpleNamespace(stdout=stdout, returncode=code)):
                with self.assertRaises(self.daemon.ManagementError) as raised:
                    self.daemon.run_ota_core("write", ["fixture.ota", "opaque-id"])
                self.assertEqual(raised.exception.code, expected)

    def test_restart_reports_unknown_and_removes_incomplete_upload(self):
        self.setup_ota()
        self.daemon.store_execution({"id": "a" * 32, "state": "running", "operation": "write"})
        staging = self.daemon.OTA_PACKAGES / ".upload-fixture.part"
        staging.write_bytes(b"incomplete")
        self.daemon._execution = None
        self.daemon.restore_execution()
        self.assertEqual(self.daemon._execution["state"], "unknown")
        self.assertFalse(staging.exists())
        with self.assertRaises(self.daemon.ManagementError):
            self.daemon.require_ota_idle()

    def setup_apps(self):
        headers = self.setup_ota()
        apps = self.daemon.apps
        apps.STAGING = self.root / "home/.tmp/fre3nder/uploads"
        apps.STAGING.parent.chmod(0o700)
        apps.EXECUTION_FILE = self.runtime / "apps-execution.json"
        self.app_calls = []
        self.block_app = None
        self.app_identity = {"name": "sample", "version": "2.0", "publisher": "trusted",
                             "storage": "home",
                             "release_serial": 2, "fingerprint": "a" * 64,
                             "web_frontend": False, "display_frontend": False, "display_api": None}

        def core(operation, *args):
            self.app_calls.append((operation, args))
            if operation in apps.OPERATIONS and self.block_app:
                self.block_app.wait(5)
            result = {"api_version": 1, "ok": True, "operation": operation}
            if operation == "verify":
                result["package"] = dict(self.app_identity)
            elif operation == "list":
                result["apps"] = [dict(self.app_identity)]
            elif operation == "display-list":
                result.update(active=None, apps=[])
            elif operation == "frontend-status":
                result["frontend"] = {"active": None}
            elif operation == "status":
                result["app"] = {**self.app_identity, "running": True}
            elif operation == "storage-status":
                result["storage"] = {"sys": {"available_bytes": 100}, "home": {"available_bytes": 200}}
            return result

        mocked = patch.object(apps, "run_core", side_effect=core)
        mocked.start()
        self.addCleanup(mocked.stop)
        return headers

    def app_request(self, operation, payload, headers):
        return self.request_full("POST", "/fre3nder/api/v1/apps/" + operation,
                                 body=json.dumps(payload),
                                 headers={**headers, "Content-Type": "application/json"})

    def app_upload(self, headers, extra=None):
        return self.request_full("POST", "/fre3nder/api/v1/apps/upload", body=b"fixture",
                                 headers={**headers, "Content-Type": "application/octet-stream",
                                          "X-Fre3nder-Filename": "fixture.fre3app", **(extra or {})})

    def wait_app_execution(self):
        deadline = time.monotonic() + 3
        while self.daemon.apps.running() and time.monotonic() < deadline:
            time.sleep(.01)
        self.assertFalse(self.daemon.apps.running(), "App fixture did not finish")
        return self.daemon.apps._execution

    def test_apps_mutations_require_session_csrf_origin_and_web_peer(self):
        headers = self.setup_apps()
        operations = ("verify", "install", "update", "remove", "display/select",
                      "display/disable", "discard", "acknowledge", "upload", "repository/download")
        for operation in operations:
            for extra, expected in [
                ({"Cookie": ""}, 401), ({"Cookie": "fre3nder_admin=invalid"}, 401),
                ({"X-Fre3nder-CSRF": ""}, 403), ({"X-Fre3nder-CSRF": "wrong"}, 403),
                ({"Origin": ""}, 403), ({"Origin": "http://printer.test"}, 403),
                ({"Origin": "http://other.test:8081"}, 403), ({"Host": "other.test:8081"}, 403),
            ]:
                with self.subTest(operation=operation, extra=extra):
                    status, body, _ = self.request_full("POST", "/fre3nder/api/v1/apps/" + operation,
                                                      headers={**headers, **extra})
                    self.assertEqual(status, expected, body)
            with patch.object(self.daemon, "web_uids", return_value=set()):
                status, body, _ = self.request_full("POST", "/fre3nder/api/v1/apps/" + operation,
                                                  headers=headers)
                self.assertEqual(status, 403, body)
        self.assertEqual(self.app_calls, [])
        self.assertFalse(self.daemon.apps.STAGING.exists())

    def test_apps_reads_require_session_and_web_peer(self):
        headers = self.setup_apps()
        for suffix in ("status", "detail?name=sample"):
            path = "/fre3nder/api/v1/apps/" + suffix
            status, _, _ = self.request_full("GET", path)
            self.assertEqual(status, 401)
            with patch.object(self.daemon, "web_uids", return_value=set()):
                status, _, _ = self.request_full("GET", path, headers=headers)
                self.assertEqual(status, 403)
            status, body, _ = self.request_full("GET", path, headers=headers)
            self.assertEqual(status, 200, body)
            self.assertTrue(json.loads(body)["ok"])
        self.daemon.clear_web_auth()
        status, _, _ = self.app_upload(headers)
        self.assertEqual(status, 401)
        self.assertFalse(any(op in self.daemon.apps.OPERATIONS for op, _ in self.app_calls))

    def test_repository_download_http_is_async_and_uses_existing_receipts_and_locks(self):
        headers = self.setup_apps()
        entered, release = threading.Event(), threading.Event()
        self.addCleanup(release.set)
        identity = {**self.app_identity, "version": "3.0", "release_serial": 3}

        def download(job):
            entered.set()
            release.wait(3)
            return {"api_version": 1, "ok": True, "operation": "verify", "package": identity,
                    "package_id": job["package_id"]}

        with patch.object(self.daemon.apps, "download_package", side_effect=download):
            status, body, _ = self.app_request("repository/download", {"name": "sample", "release_serial": 3}, headers)
            self.assertEqual(status, 202, body)
            answer = json.loads(body)
            job = answer["execution"]
            self.assertEqual(answer["operation"], "apps-accepted")
            self.assertEqual((job["state"], job["operation"], job["name"], job["release_serial"]),
                             ("running", "repository-download", "sample", 3))
            self.assertTrue(entered.wait(1))
            status, body, _ = self.request_full("GET", "/fre3nder/api/v1/apps/status", headers=headers)
            self.assertEqual(status, 200, body)
            self.assertEqual(json.loads(body)["apps"]["execution"]["state"], "running")
            self.assertEqual(self.app_request("repository/download", {"name": "sample", "release_serial": 3}, headers)[0], 409)
            self.assertEqual(self.app_request("remove", {"name": "sample"}, headers)[0], 409)
            self.assertEqual(self.ota_request("verify", {"package_id": "a" * 32}, headers)[0], 409)
            release.set()
            receipt = self.wait_app_execution()
        self.assertEqual(receipt["state"], "succeeded", receipt)
        self.assertEqual(receipt["result"]["package_id"], job["package_id"])
        self.assertEqual(self.daemon.apps._verified[job["package_id"]], identity)
        self.assertFalse(any(op in self.daemon.apps.OPERATIONS for op, _ in self.app_calls))

    def test_repository_download_http_parameters_runtime_and_screen_authorization(self):
        headers = self.setup_apps()
        for payload in ({}, {"name": "../bad", "release_serial": 2}, {"name": "sample", "release_serial": False},
                        {"name": "sample", "release_serial": -1}, {"name": "sample", "release_serial": "2"},
                        {"name": "sample", "release_serial": 2, "url": "https://example.invalid/"}):
            self.assertEqual(self.app_request("repository/download", payload, headers)[0], 400)
        self.root_status.write_text("inactive\n")
        self.assertEqual(self.app_request("repository/download", {"name": "sample", "release_serial": 2}, headers)[0], 409)
        self.root_status.write_text("active\n")
        with patch.object(self.daemon.Handler, "is_screen_peer", return_value=True), \
                patch.object(self.daemon, "maintenance_enabled", return_value=False), \
                patch.object(self.daemon.apps, "download_package", side_effect=self.daemon.apps.AppError(409, "update-not-offered", "fixture")):
            status, body, _ = self.app_request("repository/download", {"name": "sample", "release_serial": 2}, {})
            self.assertEqual(status, 202, body)
            self.assertEqual(self.wait_app_execution()["error"]["code"], "update-not-offered")

    def test_apps_status_adds_informational_repository_without_changing_envelope(self):
        headers = self.setup_apps()
        status, body, _ = self.request_full("GET", "/fre3nder/api/v1/apps/status", headers=headers)
        self.assertEqual(status, 200, body)
        result = json.loads(body)
        self.assertEqual((result["api_version"], result["ok"], result["operation"]), (1, True, "apps-status"))
        previous = result["apps"]
        self.assertEqual(previous.pop("repository")["error"]["code"], "client-not-installed")

        apps = self.daemon.apps
        apps.REPOSITORY_STATUS = self.root / "repository/status.json"
        apps.REPOSITORY_STATUS.parent.mkdir()
        apps.REPOSITORY_STATUS.write_text(json.dumps({
            "schema": 1, "configuration": "configured", "check": "ok", "error": None,
            "repository": {"name": "Fixture", "key_fingerprint": "b" * 64,
                           "base_url": "https://repository.example.invalid/"},
            "revision": 1, "last_attempt": "2026-10-20T10:00:00+00:00",
            "last_success": "2026-10-20T10:00:00+00:00",
            "packages": [{"name": "sample", "version": "3.0", "release_serial": 3,
                          "publisher": {"id": "trusted", "key_fingerprint": "a" * 64},
                          "channel": "stable", "target": {"platform": "fre3nder-x2000", "arch": "mipsel"}}]}))
        client = {"name": "fre3nder-app-update"}
        with patch.object(apps, "installed", return_value=[self.app_identity, client]):
            status, body, _ = self.request_full("GET", "/fre3nder/api/v1/apps/status", headers=headers)
        self.assertEqual(status, 200, body)
        result = json.loads(body)
        self.assertEqual((result["api_version"], result["ok"], result["operation"]), (1, True, "apps-status"))
        current = result["apps"]
        repository = current.pop("repository")
        self.assertEqual(repository["availability"], "checked")
        self.assertEqual(repository["updates"][0]["installed"], {"version": "2.0", "release_serial": 2})
        self.assertEqual(repository["updates"][0]["offered"], {"version": "3.0", "release_serial": 3, "channel": "stable"})
        self.assertEqual(current.pop("installed"), [self.app_identity, client])
        self.assertEqual(previous.pop("installed"), [self.app_identity])
        # Available filesystem bytes can change between requests.
        current["storage"].pop("available_bytes")
        previous["storage"].pop("available_bytes")
        self.assertEqual(current, previous)
        self.assertFalse(any(op in apps.OPERATIONS for op, _ in self.app_calls))

    def test_apps_http_upload_update_identity_and_explicit_mutations(self):
        headers = self.setup_apps()
        status, body, _ = self.app_upload(headers)
        self.assertEqual(status, 202, body)
        package_id = json.loads(body)["execution"]["package_id"]
        self.assertEqual(self.wait_app_execution()["state"], "succeeded")
        self.assertEqual([op for op, _ in self.app_calls], ["verify"])
        status, body, _ = self.request_full("GET", "/fre3nder/api/v1/apps/status", headers=headers)
        self.assertEqual(status, 200, body)
        self.assertEqual(json.loads(body)["apps"]["verified_packages"], [package_id])
        status, body, _ = self.app_request("update", {"package_id": package_id, "name": "other"}, headers)
        self.assertEqual(status, 409, body)
        self.assertEqual(json.loads(body)["error"]["code"], "identity-mismatch")
        self.assertFalse(any(op == "update" for op, _ in self.app_calls))
        for operation, payload in [
            ("verify", {"package_id": package_id}),
            ("update", {"package_id": package_id, "name": "sample"}),
            ("remove", {"name": "sample"}), ("display/select", {"name": "sample"}),
            ("display/disable", {}),
        ]:
            status, body, _ = self.app_request(operation, payload, headers)
            self.assertEqual(status, 202, body)
            self.assertEqual(self.wait_app_execution()["state"], "succeeded")
        self.assertFalse(list(self.daemon.apps.STAGING.glob("*.fre3app")))

    def test_apps_http_install_discard_and_acknowledgement(self):
        headers = self.setup_apps()
        for operation in ("install", "discard"):
            status, body, _ = self.app_upload(headers)
            self.assertEqual(status, 202, body)
            package_id = json.loads(body)["execution"]["package_id"]
            self.wait_app_execution()
            status, body, _ = self.app_request(operation, {"package_id": package_id}, headers)
            self.assertEqual(status, 202 if operation == "install" else 200, body)
            self.wait_app_execution()
            self.assertFalse(list(self.daemon.apps.STAGING.glob("*.fre3app")))
        self.daemon.apps.store_execution({"id": "b" * 32, "operation": "remove", "state": "unknown"})
        status, _, _ = self.app_request("remove", {"name": "sample"}, headers)
        self.assertEqual(status, 409)
        status, body, _ = self.app_request("acknowledge", {}, headers)
        self.assertEqual(status, 200, body)
        self.assertFalse(self.daemon.apps.running())

    def test_apps_http_rejects_paths_extra_fields_and_inactive_runtime(self):
        headers = self.setup_apps()
        for operation, payload in [
            ("remove", {"name": "../etc/passwd"}), ("verify", {"package_id": "../file"}),
            ("install", {"package_id": "a" * 32, "path": "/tmp/fixture"}),
            ("update", {"package_id": "a" * 32, "name": "sample", "allow_downgrade": True}),
            ("display/disable", {"name": "sample"}), ("discard", {}),
            ("acknowledge", {"command": "true"}),
        ]:
            status, body, _ = self.app_request(operation, payload, headers)
            self.assertEqual(status, 400, body)
        for extra, expected in [
            ({"Content-Type": "multipart/form-data"}, 415),
            ({"X-Fre3nder-Filename": "..%2Ffile.fre3app"}, 400),
            ({"Content-Length": str(256 * 1024 * 1024 + 1)}, 413),
        ]:
            status, body, _ = self.app_upload(headers, extra)
            self.assertEqual(status, expected, body)
        self.root_status.write_text("inactive\n")
        status, body, _ = self.app_request("remove", {"name": "sample"}, headers)
        self.assertEqual(status, 409, body)
        self.assertEqual(self.app_calls, [])

    def test_display_start_failure_is_exposed_in_failed_http_receipt(self):
        headers = self.setup_apps()
        apps = self.daemon.apps
        original = apps.run_core.side_effect
        message = ('Display frontend "doom" failed to start (status: startup-failed; service status not confirmed). '
                   'Previous display "fre3nderscreen" restored.')

        def core(operation, *args):
            if operation == "display-select":
                raise apps.AppError(409, "package-rejected", message)
            if operation == "display-list":
                return {"active": "fre3nderscreen", "apps": []}
            return original(operation, *args)

        with patch.object(apps, "run_core", side_effect=core):
            status, body, _ = self.app_request("display/select", {"name": "doom"}, headers)
            self.assertEqual(status, 202, body)
            job = json.loads(body)["execution"]
            self.assertEqual(self.wait_app_execution()["state"], "failed")
            status, body, _ = self.request_full("GET", "/fre3nder/api/v1/apps/status", headers=headers)
        self.assertEqual(status, 200, body)
        state = json.loads(body)["apps"]
        self.assertEqual(state["execution"]["id"], job["id"])
        self.assertEqual(state["execution"]["state"], "failed")
        self.assertEqual(state["execution"]["error"]["message"], message)
        self.assertEqual(state["display"]["active"], "fre3nderscreen")

    def test_apps_and_ota_http_operations_exclude_each_other(self):
        headers = self.setup_apps()
        self.block_app = threading.Event()
        self.addCleanup(self.block_app.set)
        status, body, _ = self.app_request("remove", {"name": "sample"}, headers)
        self.assertEqual(status, 202, body)
        status, body, _ = self.ota_request("verify", {"package_id": "a" * 32}, headers)
        self.assertEqual(status, 409, body)
        self.assertEqual(json.loads(body)["error"]["code"], "apps-busy")
        status, _, _ = self.request_full("GET", "/fre3nder/api/v1/apps/status", headers=headers)
        self.assertEqual(status, 200)
        self.block_app.set()
        self.wait_app_execution()
        self.block_core = threading.Event()
        self.addCleanup(self.block_core.set)
        path = self.daemon.OTA_PACKAGES / ("a" * 32 + ".ota")
        path.write_bytes(b"fixture")
        path.chmod(0o600)
        status, body, _ = self.ota_request("verify", {"package_id": "a" * 32}, headers)
        self.assertEqual(status, 202, body)
        for operation in ("remove", "upload"):
            status, body, _ = self.app_request(operation, {"name": "sample"}, headers)
            self.assertEqual(status, 409, body)
            self.assertEqual(json.loads(body)["error"]["code"], "ota-busy")
        self.block_core.set()
        self.assertEqual(self.wait_execution()["state"], "succeeded")

    def test_apps_http_storage_selection_and_status(self):
        headers = self.setup_apps()
        for role in (None, "sys", "home"):
            status, body, _ = self.app_upload(headers)
            self.assertEqual(status, 202, body)
            package_id = json.loads(body)["execution"]["package_id"]
            self.wait_app_execution()
            payload = {"package_id": package_id}
            if role is not None:
                payload["storage"] = role
            status, body, _ = self.app_request("install", payload, headers)
            self.assertEqual(status, 202, body)
            self.wait_app_execution()
            self.assertEqual(self.app_calls[-1][1][-2:], ("--storage", role or "sys"))
        for suffix in ("status", "detail?name=sample"):
            status, body, _ = self.request_full("GET", "/fre3nder/api/v1/apps/" + suffix, headers=headers)
            self.assertEqual(status, 200, body)
            result = json.loads(body)
            app = result["apps"]["installed"][0] if suffix == "status" else result["app"]
            self.assertEqual(app["storage"], "home")
        for role in ("/tmp", "HOME", None, []):
            status, body, _ = self.app_request("install", {"package_id": "a" * 32, "storage": role}, headers)
            self.assertEqual(status, 400, body)
        status, _, _ = self.app_request("update", {"package_id": "a" * 32, "name": "sample", "storage": "sys"}, headers)
        self.assertEqual(status, 400)

    def test_ota_upload_checks_home_proxy_and_sys_staging_separately(self):
        self.setup_ota()
        directory = self.daemon.OTA_PACKAGES
        proxy = self.daemon.OTA_UPLOAD_BUFFER
        original_stat = pathlib.Path.stat

        def separate_devices(path, *args, **kwargs):
            result = original_stat(path, *args, **kwargs)
            if path == proxy:
                values = list(result)
                values[2] += 1
                return os.stat_result(values)
            return result

        reserve = self.daemon.OTA_SPACE_RESERVE
        for lacking in (directory, proxy):
            def available(path):
                return types.SimpleNamespace(f_bavail=reserve + (9 if path == lacking else 100), f_frsize=1)
            with (patch.object(pathlib.Path, "stat", separate_devices),
                  patch.object(self.daemon.os, "statvfs", side_effect=available)):
                with self.assertRaises(self.daemon.ManagementError) as exc:
                    self.daemon.upload_space(10)
                self.assertEqual(exc.exception.status, 507)
        with (patch.object(pathlib.Path, "stat", separate_devices),
              patch.object(self.daemon.os, "statvfs", return_value=types.SimpleNamespace(f_bavail=reserve + 10, f_frsize=1))):
            self.assertEqual(self.daemon.upload_space(10)["max_package_bytes"], 96 * 1024 * 1024)

    def setup_backup(self):
        headers = self.setup_ota()
        backups = self.daemon.backups
        backups.EXECUTION_FILE = self.runtime / "backup-execution.json"
        core = backups.core
        core.OPERATION_LOCK = self.runtime / "write.lock"
        (self.home / ".tmp").chmod(0o711)
        core.STAGING_DIRECTORY = self.home / ".tmp/backup"
        upper = self.root / "upper"
        upper.mkdir()
        (self.home / "data").write_bytes(b"fixture data" * 200000)
        (upper / "config").write_text("fixture config")
        original = core.execute_backup
        def execute(version, arguments, **kwargs):
            return original(version, arguments, home_source=self.home, sys_source=upper,
                home_backup_directory=self.home / "Fre3nderBackup", staging=core.STAGING_DIRECTORY, **kwargs)
        for mocked in (patch.object(core, "execute_backup", side_effect=execute),
                patch.object(core, "read_installed_version", return_value="fixture"),
                patch.object(core, "read_runtime_usb_state", return_value={"available": False, "status": "absent"})):
            mocked.start()
            self.addCleanup(mocked.stop)
        return headers

    def backup_request(self, operation, payload, headers):
        return self.request_full("POST", "/fre3nder/api/v1/backup/" + operation,
            body=json.dumps(payload).encode(), headers={**headers, "Content-Type": "application/json"})

    def wait_backup(self):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            with self.daemon.backups._lock:
                execution = self.daemon.backups._execution
            if execution and execution["state"] != "running":
                return execution
            time.sleep(.01)
        self.fail("Backup did not complete")

    def backup_download(self, job_id, headers):
        connection = UnixHTTPConnection(self.daemon.SOCKET_PATH)
        connection.request("GET", "/fre3nder/api/v1/backup/download?id=" + job_id, headers=headers)
        answer = connection.getresponse()
        body, reply_headers = answer.read(), dict(answer.getheaders())
        connection.close()
        return answer.status, body, reply_headers

    def test_backup_download_without_usb_repeat_disconnect_discard(self):
        headers = self.setup_backup()
        code, text, _ = self.backup_request("create", {"role": "home", "target": "download"}, headers)
        self.assertEqual(code, 202, text)
        job = json.loads(text)["execution"]
        self.assertRegex(job["id"], r"^[0-9a-f]{32}$")
        completed = self.wait_backup()
        self.assertEqual(completed["state"], "succeeded", completed)
        archive = pathlib.Path(completed["result"]["backup_result"]["home"]["archive"])
        self.assertEqual(archive.parent.parent, self.daemon.backups.core.STAGING_DIRECTORY)
        connection = UnixHTTPConnection(self.daemon.SOCKET_PATH)
        connection.request("GET", "/fre3nder/api/v1/backup/download?id=" + job["id"], headers=headers)
        answer = connection.getresponse()
        self.assertEqual(answer.status, 200)
        connection.close()  # Reader aborts without consuming the body.
        for _ in range(2):
            code, data, reply_headers = self.backup_download(job["id"], headers)
            self.assertEqual(code, 200)
            self.assertEqual(data, archive.read_bytes())
            self.assertEqual(int(reply_headers["Content-Length"]), len(data))
            self.assertIn('attachment; filename="fre3nder-home-', reply_headers["Content-Disposition"])
        self.daemon.backups.restore()
        self.assertEqual(self.backup_download(job["id"], headers)[0], 200)
        code, status, _ = self.request_full("GET", "/fre3nder/api/v1/backup/status", headers=headers)
        self.assertEqual(code, 200)
        value = json.loads(status)["backup"]
        self.assertEqual(value["backup_offer"]["home"]["targets"], ["download"])
        self.assertEqual(value["downloads"][0]["id"], job["id"])
        stream, _, _ = self.daemon.backups.open_download(job["id"])
        code, text, _ = self.backup_request("discard", {"id": job["id"]}, headers)
        self.assertEqual(code, 200, text)
        self.assertFalse(archive.exists())
        with stream:
            self.assertTrue(stream.read(512))  # Concurrent discard preserves the open download.
        self.assertEqual(self.backup_download(job["id"], headers)[0], 404)

    def test_ota_download_selection_and_protected_transaction_download(self):
        headers = self.setup_backup()
        package_id, transaction_id = "a" * 32, "b" * 32
        package = self.daemon.OTA_PACKAGES / (package_id + ".ota")
        package.write_bytes(b"fixture")
        package.chmod(0o600)
        choices = {"package_id": package_id, "home": "download", "sys": "none"}
        self.assertEqual(self.ota_request("backup-plan", choices, headers)[0], 202)
        self.assertEqual(self.wait_execution()["state"], "succeeded")
        self.assertEqual(self.core_calls[-1], ("backup-plan", [
            str(package), "--browser-downloads", "--home", "download", "--no-sys",
        ]))
        with patch.object(self.daemon.Handler, "is_screen_peer", return_value=True):
            self.assertEqual(self.ota_request("backup-plan", choices, headers)[0], 400)

        backups = self.daemon.backups
        result = backups.core.execute_response(["--home", "download", "--no-sys"])["backup_result"]
        self.core_state["transaction"] = {"transaction_id": transaction_id, "backup_result": result}
        confirmation = {"package_id": package_id, "transaction_id": transaction_id}
        self.assertEqual(self.ota_request("confirm", confirmation, headers)[0], 202)
        self.assertEqual(self.wait_execution()["state"], "succeeded")
        self.assertEqual(self.core_calls[-1], ("confirm", [
            str(package), "--browser-downloads", transaction_id,
        ]))
        with patch.object(self.daemon.Handler, "is_screen_peer", return_value=True):
            self.assertEqual(self.ota_request("confirm", confirmation, headers)[0], 202)
            self.assertEqual(self.wait_execution()["state"], "succeeded")
        self.assertEqual(self.core_calls[-1], ("confirm", [str(package), transaction_id]))
        url = "/fre3nder/api/v1/backup/download?id=" + transaction_id
        self.assertEqual(self.request_full("GET", url + "&role=sys", headers=headers)[0], 404)
        self.assertEqual(self.request_full("GET", url + "&role=home")[0], 401)
        archive = pathlib.Path(result["home"]["archive"])
        connection = UnixHTTPConnection(self.daemon.SOCKET_PATH)
        try:
            connection.request("GET", url + "&role=home", headers=headers)
            answer = connection.getresponse()
            self.assertEqual(answer.status, 200)
            self.assertEqual(answer.read(), archive.read_bytes())
        finally:
            connection.close()

    def test_backup_verification_allows_status_and_discard_concurrently(self):
        headers = self.setup_backup()
        self.backup_request("create", {"role": "home", "target": "download"}, headers)
        job = self.wait_backup()
        self.assertEqual(job["state"], "succeeded")
        backups = self.daemon.backups
        path = pathlib.Path(job["result"]["backup_result"]["home"]["archive"])
        expected = path.read_bytes()
        entered, released = threading.Event(), threading.Event()
        opened, errors = [], []
        original = backups.core.sha256_stream
        def slow_hash(stream):
            entered.set()
            self.assertTrue(released.wait(5), "verification fixture was not released")
            return original(stream)
        def download():
            try:
                opened.append(backups.open_download(job["id"])[0])
            except Exception as exc:
                errors.append(exc)
        with patch.object(backups.core, "sha256_stream", side_effect=slow_hash):
            reader = threading.Thread(target=download)
            reader.start()
            try:
                self.assertTrue(entered.wait(2))
                code, text, _ = self.request_full("GET", "/fre3nder/api/v1/backup/status", headers=headers)
                self.assertEqual(code, 200, text)
                self.assertFalse(released.is_set(), "status must not await verification")
                code, text, _ = self.backup_request("discard", {"id": job["id"]}, headers)
                self.assertEqual(code, 200, text)
                self.assertFalse(path.exists())
            finally:
                released.set()
                reader.join(3)
        self.assertFalse(reader.is_alive())
        self.assertFalse(errors, errors)
        self.assertEqual(len(opened), 1)
        with opened[0] as stream:
            self.assertEqual(stream.read(), expected)
        self.assertEqual(self.backup_download(job["id"], headers)[0], 404)

    def test_backup_discard_failures_keep_receipts_consistent(self):
        headers = self.setup_backup()
        self.backup_request("create", {"role": "home", "target": "download"}, headers)
        job = self.wait_backup()
        self.assertEqual(job["state"], "succeeded")
        backups = self.daemon.backups
        path = pathlib.Path(job["result"]["backup_result"]["home"]["archive"])
        with patch.object(backups, "store", side_effect=OSError(errno.ENOSPC, "fixture receipt full")):
            code, text, _ = self.backup_request("discard", {"id": job["id"]}, headers)
            self.assertEqual(code, 503, text)
        self.assertTrue(path.is_file())
        backups.restore()
        self.assertIn(job["id"], backups._downloads)
        unlink = pathlib.Path.unlink
        def denied(candidate, *args, **kwargs):
            if candidate == path:
                raise PermissionError(errno.EACCES, "fixture unlink denied")
            return unlink(candidate, *args, **kwargs)
        with patch.object(pathlib.Path, "unlink", denied):
            code, text, _ = self.backup_request("discard", {"id": job["id"]}, headers)
            self.assertEqual(code, 409, text)
        backups.restore()
        self.assertEqual(backups._execution["state"], "succeeded")
        self.assertIn(job["id"], backups._downloads)
        self.assertEqual(self.backup_download(job["id"], headers)[0], 200)
        rmdir = pathlib.Path.rmdir
        def directory_denied(candidate, *args, **kwargs):
            if candidate == path.parent:
                raise PermissionError(errno.EACCES, "fixture rmdir denied")
            return rmdir(candidate, *args, **kwargs)
        with patch.object(pathlib.Path, "rmdir", directory_denied):
            code, text, _ = self.backup_request("discard", {"id": job["id"]}, headers)
            self.assertEqual(code, 200, text)
        self.assertFalse(path.exists())
        self.assertTrue(path.parent.is_dir())
        backups.restore()
        self.assertNotIn(job["id"], backups._downloads)
        self.assertEqual(backups._execution["state"], "discarded")
        self.assertNotIn("result", backups._execution)

    def test_backup_discard_handles_missing_and_unsafe_archives(self):
        headers = self.setup_backup()
        self.backup_request("create", {"role": "home", "target": "download"}, headers)
        job = self.wait_backup()
        self.assertEqual(job["state"], "succeeded")
        path = pathlib.Path(job["result"]["backup_result"]["home"]["archive"])
        path.unlink()
        preserved = self.root / "unrelated-file"
        preserved.write_text("must survive")
        path.symlink_to(preserved)
        self.assertEqual(self.backup_request("discard", {"id": job["id"]}, headers)[0], 409)
        self.assertEqual(preserved.read_text(), "must survive")
        path.unlink()
        path.parent.rmdir()
        code, text, _ = self.backup_request("discard", {"id": job["id"]}, headers)
        self.assertEqual(code, 200, text)
        self.daemon.backups.restore()
        self.assertNotIn(job["id"], self.daemon.backups._downloads)
        self.assertEqual(self.daemon.backups._execution["state"], "discarded")

    def test_backup_auth_paths_and_corruption(self):
        headers = self.setup_backup()
        for operation, payload in (("create", {"role": "home", "target": "download"}), ("discard", {"id": "a" * 32})):
            self.assertEqual(self.backup_request(operation, payload, {})[0], 403)
            no_csrf = {key: value for key, value in headers.items() if key != "X-Fre3nder-CSRF"}
            self.assertEqual(self.backup_request(operation, payload, no_csrf)[0], 403)
            self.assertEqual(self.backup_request(operation, payload, {**headers, "Origin": "http://printer.test"})[0], 403)
        self.assertEqual(self.backup_download("a" * 32, {})[0], 401)
        for payload in ({"role": "home", "target": "home"}, {"role": "home", "target": "/tmp"},
                {"role": "invalid", "target": "download"}, {"role": "sys", "target": "download", "path": "/etc/passwd"}):
            self.assertEqual(self.backup_request("create", payload, headers)[0], 400)
        self.assertEqual(self.backup_request("create", {"role": "home", "target": "usb"}, headers)[0], 409)
        self.assertEqual(self.backup_download("../../etc/passwd", headers)[0], 400)
        for query in ("", "id", "id=", "id=a&id=b", "id=a&path=/etc/passwd"):
            path = "/fre3nder/api/v1/backup/download" + ("?" + query if query else "")
            self.assertEqual(self.request_full("GET", path, headers=headers)[0], 400)
        with patch.object(self.daemon.Handler, "peer_uid", return_value=41001), \
                patch.object(self.daemon, "web_uids", return_value={41000}):
            self.assertEqual(self.backup_download("a" * 32, headers)[0], 403)
        self.backup_request("create", {"role": "home", "target": "download"}, headers)
        completed = self.wait_backup()
        job_id = completed["id"]
        path = pathlib.Path(completed["result"]["backup_result"]["home"]["archive"])
        with path.open("r+b") as output:
            output.write(b"corruption")
        self.assertEqual(self.backup_download(job_id, headers)[0], 409)
        self.assertEqual(self.backup_request("discard", {"id": job_id}, headers)[0], 200)

    def test_backup_excludes_colliding_operations_and_failures_never_succeed(self):
        headers = self.setup_backup()
        released = threading.Event()
        self.addCleanup(released.set)
        core = self.daemon.backups.core
        original = core.execute_response
        def blocked(arguments, **kwargs):
            released.wait(5)
            return original(arguments, **kwargs)
        with patch.object(core, "execute_response", side_effect=blocked):
            self.assertEqual(self.backup_request("create", {"role": "sys", "target": "home"}, headers)[0], 202)
            self.assertEqual(self.backup_request("create", {"role": "home", "target": "download"}, headers)[0], 409)
            self.assertEqual(self.ota_request("preflight", {}, headers)[0], 409)
            self.assertEqual(self.request_full("POST", "/fre3nder/api/v1/apps/acknowledge", body=b"{}",
                headers={**headers, "Content-Type": "application/json"})[0], 409)
            released.set()
            self.assertEqual(self.wait_backup()["state"], "succeeded")
        for patcher in (patch.object(self.daemon.apps, "running", return_value=True),
                patch.object(self.daemon, "_execution", {"state": "running"})):
            with patcher:
                self.assertEqual(self.backup_request("create", {"role": "home", "target": "download"}, headers)[0], 409)
        with patch.object(core, "create_backup_archive", side_effect=OSError(errno.ENOSPC, "fixture full")):
            self.assertEqual(self.backup_request("create", {"role": "home", "target": "download"}, headers)[0], 202)
            self.assertEqual(self.wait_backup()["state"], "failed")
        self.assertFalse(list(core.STAGING_DIRECTORY.iterdir()))

    def test_backup_binds_usb_identity_at_acceptance(self):
        headers = self.setup_backup()
        core = self.daemon.backups.core
        old = {"backup_available": True, "available": True, "source": "/dev/fixture-old", "filesystem": "ext4"}
        new = {**old, "source": "/dev/fixture-new"}
        with patch.object(core, "read_runtime_usb_state", side_effect=[old, new]):
            code, text, _ = self.backup_request("create", {"role": "home", "target": "usb"}, headers)
            self.assertEqual(code, 202, text)
            job = self.wait_backup()
            self.assertEqual(job["state"], "failed")
            self.assertIn("changed after preflight", job["error"]["message"])

    def test_backup_screen_uses_same_api_and_boot_receipt_is_not_false_success(self):
        self.setup_backup()
        with patch.object(self.daemon.Handler, "is_screen_peer", return_value=True):
            code, text, _ = self.backup_request("create", {"role": "sys", "target": "home"}, {})
            self.assertEqual(code, 202, text)
            self.assertEqual(self.wait_backup()["state"], "succeeded")
            self.assertEqual(self.request("GET", "/fre3nder/api/v1/backup/status")[0], 200)
        backup = self.daemon.backups
        backup.store({"id": "a" * 32, "role": "home", "target": "download", "state": "running"}, {})
        backup.restore()
        self.assertEqual(backup._execution["state"], "failed")



if __name__ == "__main__":
    unittest.main()
