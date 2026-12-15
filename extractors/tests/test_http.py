import threading
import time
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest
import requests

from socio_extractors.http import USER_AGENT, make_session


class Handler(BaseHTTPRequestHandler):
    hits: Counter = Counter()
    last_user_agent: str | None = None

    def do_GET(self):
        Handler.hits[self.path] += 1
        Handler.last_user_agent = self.headers.get("User-Agent")
        if self.path == "/flaky" and Handler.hits[self.path] <= 2:
            self.send_response(503)
        elif self.path == "/down":
            self.send_response(503)
        elif self.path == "/missing":
            self.send_response(404)
        elif self.path == "/slow":
            time.sleep(1)
            self.send_response(200)
        else:
            self.send_response(200)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass


@pytest.fixture
def server():
    Handler.hits = Counter()
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    yield f"http://127.0.0.1:{httpd.server_port}"
    httpd.shutdown()
    httpd.server_close()


def test_retries_transient_errors_then_succeeds(server):
    session = make_session(backoff_factor=0)
    assert session.get(f"{server}/flaky").status_code == 200
    assert Handler.hits["/flaky"] == 3


def test_gives_up_after_max_retries_and_returns_last_response(server):
    session = make_session(retries=3, backoff_factor=0)
    assert session.get(f"{server}/down").status_code == 503
    assert Handler.hits["/down"] == 4


def test_does_not_retry_client_errors(server):
    session = make_session(backoff_factor=0)
    assert session.get(f"{server}/missing").status_code == 404
    assert Handler.hits["/missing"] == 1


def test_default_timeout_applies_without_caller_passing_one(server):
    session = make_session(timeout=0.2, retries=0)
    start = time.monotonic()
    with pytest.raises(requests.exceptions.RequestException, match="Read timed out"):
        session.get(f"{server}/slow")
    assert time.monotonic() - start < 0.9


def test_sends_user_agent(server):
    make_session().get(f"{server}/ok")
    assert Handler.last_user_agent == USER_AGENT
