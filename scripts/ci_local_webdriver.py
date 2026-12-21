"""Minimal local WebDriver harness for the real auth rehearsal.

Uses the hosted runner's matching Chrome/ChromeDriver, without adding
application dependencies. Never logs browser URLs, credentials or responses.
"""
import functools
import http.server
import json
import os
import re
from pathlib import Path
import shutil
import socket
import subprocess
import threading
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, ProxyHandler

ORIGIN = "http://127.0.0.1:3000"
ELEMENT = "element-6066-11e4-a52e-4f735466cecf"

class DriverError(Exception):
    def __init__(self, code, operation, hint=""):
        super().__init__(code)
        self.operation = operation
        self.hint = hint

class SpaHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def do_GET(self):
        # Serve real production bundles and the browser router's entry document.
        if not Path(self.translate_path(self.path)).is_file():
            if "text/html" in self.headers.get("Accept", ""):
                self.path = "/index.html"
        super().do_GET()

def wait_for(condition, label, seconds=30):
    until = time.monotonic() + seconds
    while time.monotonic() < until:
        try:
            value = condition()
            if value:
                return value
        except DriverError as exc:
            if str(exc) not in ("no such element", "stale element reference",
                                "element click intercepted", "element not interactable"):
                raise
        time.sleep(0.2)
    raise AssertionError(label)

class Browser:
    def __init__(self, serve_application=True):
        self.serve_application = serve_application
        self.driver = None
        self.server = None
        self.session = None
        self.opener = build_opener(ProxyHandler({}))

    def __enter__(self):
        try:
            if not Path("dist/index.html").is_file():
                raise AssertionError("local production bundle missing")
            if self.serve_application:
                self.server = http.server.ThreadingHTTPServer(
                    ("127.0.0.1", 3000),
                    functools.partial(SpaHandler, directory=str(Path("dist").resolve())))
                threading.Thread(target=self.server.serve_forever, daemon=True).start()
            # Independently confirm the loopback application server before starting Chrome.
            with self.opener.open(ORIGIN + "/", timeout=5) as response:
                if response.status != 200 or b"<html" not in response.read().lower():
                    raise AssertionError("local application server did not serve the bundle")
            print("Local application server ready.", flush=True)
            driver = shutil.which("chromedriver")
            if not driver and os.environ.get("CHROMEWEBDRIVER"):
                driver = str(Path(os.environ["CHROMEWEBDRIVER"]) / "chromedriver")
            if not driver:
                raise AssertionError("runner ChromeDriver unavailable")
            with socket.socket() as sock:
                sock.bind(("127.0.0.1", 0))
                port = sock.getsockname()[1]
            self.endpoint = "http://127.0.0.1:" + str(port)
            chrome = shutil.which("google-chrome") or shutil.which("google-chrome-stable")
            print("WebDriver: " + subprocess.check_output([driver, "--version"], text=True).strip(), flush=True)
            if chrome:
                print("Browser: " + subprocess.check_output([chrome, "--version"], text=True).strip(), flush=True)
            self.driver = subprocess.Popen(
                [driver, "--port=" + str(port), "--allowed-ips=127.0.0.1"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            def ready():
                if self.driver.poll() is not None:
                    raise AssertionError("ChromeDriver stopped")
                try:
                    return self.raw("GET", "/status").get("ready")
                except URLError:
                    return False
            wait_for(ready, "ChromeDriver did not start")
            capabilities = {"capabilities": {"alwaysMatch": {
                "browserName": "chrome", "pageLoadStrategy": "eager",
                "goog:chromeOptions": {"args": [
                    "--headless=new", "--window-size=1440,1000",
                    # Disposable local-only CI runner; no external browsing or live data.
                    "--no-sandbox",
                    "--disable-dev-shm-usage", "--disable-background-networking",
                    "--no-proxy-server",
                    "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE 127.0.0.1",
                ]}}}}
            if chrome:
                capabilities["capabilities"]["alwaysMatch"]["goog:chromeOptions"]["binary"] = chrome
            self.session = self.raw("POST", "/session", capabilities)["sessionId"]
            print("Local Chrome WebDriver session established.", flush=True)
            self.command("POST", "/timeouts", {"pageLoad": 45000, "script": 10000})
            return self
        except BaseException:
            self.__exit__(None, None, None)
            raise

    def __exit__(self, *_args):
        if self.session:
            try:
                self.command("DELETE", "")
            except Exception:
                pass
        if self.driver:
            self.driver.terminate()
            try:
                self.driver.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.driver.kill()
                self.driver.wait()
        if self.server:
            self.server.shutdown()
            self.server.server_close()

    def raw(self, method, path, body=None):
        req = Request(self.endpoint + path, method=method,
                      data=None if body is None else json.dumps(body).encode(),
                      headers={"Content-Type": "application/json"})
        try:
            response = self.opener.open(req, timeout=60)
        except HTTPError as exc:
            response = exc
        with response:
            value = json.loads(response.read()).get("value")
            if response.status >= 400:
                code = value.get("error", "webdriver error") if isinstance(value, dict) else "webdriver error"
                message = value.get("message", "").lower() if isinstance(value, dict) else ""
                # Classify only known diagnostics. Never print driver response bodies,
                # recovery link URLs, session IDs, token fragments, or form contents.
                hints = ("chrome failed to start", "chrome instance exited",
                         "only supports chrome version", "devtoolsactiveport",
                         "user data directory", "invalid argument", "net::err_",
                         "no chrome binary", "cannot find chrome binary")
                hint = next((h for h in hints if h in message), "")
                network_error = re.search(r"\bnet::err_[a-z0-9_]+\b", message)
                if network_error:
                    hint = network_error.group(0)
                suffix = path.rsplit("/", 1)[-1]
                operation = method + " " + (suffix if suffix in (
                    "session", "status", "timeouts", "url", "element", "displayed",
                    "clear", "value", "click", "sync", "back") else "session-command")
                raise DriverError(code, operation, hint)
            return value

    def command(self, method, path, body=None):
        return self.raw(method, "/session/" + self.session + path, body)

    def go(self, url):
        parsed = urlsplit(url)
        if (parsed.scheme != "http" or parsed.hostname not in ("127.0.0.1", "localhost")
                or parsed.username or parsed.password):
            raise AssertionError("nonlocal browser navigation refused")
        self.command("POST", "/url", {"url": url})

    def path(self):
        return urlsplit(self.command("GET", "/url")).path

    def back(self):
        self.command("POST", "/back", {})

    def element(self, selector, using="css selector"):
        def locate():
            item = self.command("POST", "/element", {"using": using, "value": selector})
            ident = item[ELEMENT]
            return ident if self.command("GET", "/element/" + ident + "/displayed") else None
        return wait_for(locate, "visible element missing: " + selector)

    def fill(self, selector, value):
        ident = self.element(selector)
        self.command("POST", "/element/" + ident + "/clear", {})
        self.command("POST", "/element/" + ident + "/value",
                     {"text": value, "value": list(value)})

    def click(self, selector, using="css selector"):
        ident = self.element(selector, using)
        wait_for(lambda: self._click(ident), "click failed: " + selector)

    def _click(self, ident):
        self.command("POST", "/element/" + ident + "/click", {})
        return True

    def button(self, label):
        self.click("//button[normalize-space(.)='" + label + "']", "xpath")

    def text(self):
        return self.command("POST", "/execute/sync",
                            {"script": "return document.body.innerText;", "args": []})

    def expect_text(self, phrase):
        wait_for(lambda: phrase in self.text(), "visible text missing: " + phrase)

    def expect_sign_in(self, private_marker=None):
        self.element("#login-email")
        self.element("#login-password")
        if self.path() != "/auth":
            raise AssertionError("not redirected to sign-in")
        if private_marker and private_marker in self.text():
            raise AssertionError("private project remained visible after logout")
