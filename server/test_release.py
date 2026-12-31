"""python3 -m unittest discover -s server

release.py against a fake Edgegap and a fake docker. What the fake answers is
from Edgegap's API reference, not from the service itself.
"""

import http.server
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))


class Edgegap(http.server.BaseHTTPRequestHandler):
    calls = []
    versions = []

    def answer(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        self.calls.append((self.command, self.path, json.loads(body) if body else None,
                           self.headers["Authorization"]))
        code, out = 200, {}
        if self.path == "/v1/app/mitts" and self.command == "GET":
            code = 200 if self.versions else 404
        elif self.path == "/v1/app/mitts/versions":
            out = {"versions": self.versions}
        elif self.path.startswith("/v1/app/mitts/version/") and self.command == "GET":
            name = self.path.rsplit("/", 1)[1]
            code = 200 if name in [v["name"] for v in self.versions] else 404
        elif self.path.endswith("/short-lived-credentials"):
            out = {"id": "abc", "username": "robot", "secret": "s3cret", "project": "studio",
                   "registry_host": "registry.test"}
        self.send_response(code)
        self.end_headers()
        self.wfile.write(json.dumps(out).encode())

    do_GET = do_POST = do_DELETE = answer

    def log_message(self, *_):
        pass


class ReleaseTest(unittest.TestCase):
    def release(self, versions, version="0.1.30", docker_exit=0):
        Edgegap.calls = []
        Edgegap.versions = [{"name": v, "docker_tag": v} for v in versions]
        server = http.server.HTTPServer(("127.0.0.1", 0), Edgegap)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        with tempfile.TemporaryDirectory() as bin_dir:
            log = os.path.join(bin_dir, "log")
            docker = os.path.join(bin_dir, "docker")
            with open(docker, "w") as f:
                f.write(f'#!/bin/sh\necho "$@" >> {log}\n[ "$1" != push ] || exit {docker_exit}\n')
            os.chmod(docker, 0o755)
            env = {**os.environ, "PATH": bin_dir + ":" + os.environ["PATH"], "NO_PROXY": "127.0.0.1",
                   "no_proxy": "127.0.0.1",
                   "EDGEGAP_API": f"http://127.0.0.1:{server.server_port}",
                   "EDGEGAP_API_TOKEN": "key", "EDGEGAP_REGISTRY_USERNAME": "puller",
                   "EDGEGAP_REGISTRY_TOKEN": "pull"}
            done = subprocess.run([sys.executable, os.path.join(HERE, "release.py"), "local:1", version],
                                  env=env, capture_output=True, text=True)
            self.docker = []
            if os.path.exists(log):
                with open(log) as f:
                    self.docker = f.read().splitlines()
        server.shutdown()
        server.server_close()
        self.made = [c[2] for c in Edgegap.calls if c[:2] == ("POST", "/v1/app/mitts/version")]
        self.deleted = [c[1] for c in Edgegap.calls if c[0] == "DELETE"]
        return done

    def test_the_first_release_makes_the_app_and_a_version_named_for_the_build(self):
        done = self.release([])
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn(("POST", "/v1/app"), [c[:2] for c in Edgegap.calls])
        self.assertIn("push registry.test/studio/mitts-server:0.1.30", self.docker)
        made = self.made[0]
        self.assertEqual((made["name"], made["docker_tag"]), ("0.1.30", "0.1.30"))
        self.assertEqual(made["docker_image"], "studio/mitts-server")
        self.assertEqual(made["restart_policy"], "never")
        self.assertTrue(all(c[3] == "token key" for c in Edgegap.calls))

    def test_the_oldest_go_by_number_and_the_last_release_stays(self):
        self.release(["0.1.9", "0.1.29", "0.1.10"])
        self.assertIn("/v1/app/mitts/version/0.1.9", self.deleted)
        self.assertIn("/v1/app/mitts/version/0.1.10", self.deleted)
        self.assertNotIn("/v1/app/mitts/version/0.1.29", self.deleted)

    def test_a_version_already_there_is_left_alone(self):
        self.assertEqual(self.release(["0.1.30"]).returncode, 0)
        self.assertEqual((self.docker, self.made, self.deleted), ([], [], []))

    def test_a_failed_push_deletes_its_credentials_and_no_version(self):
        self.assertNotEqual(self.release(["0.1.28", "0.1.29"], docker_exit=1).returncode, 0)
        self.assertEqual(self.made, [])
        self.assertEqual(self.deleted, ["/v3/container-registry/short-lived-credentials/abc"])


if __name__ == "__main__":
    unittest.main()
