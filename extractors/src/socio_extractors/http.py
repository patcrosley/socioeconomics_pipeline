import requests
from requests.adapters import HTTPAdapter
from urllib3.util import Retry

USER_AGENT = "socio-extractors/0.1 (portfolio project)"
RETRY_STATUSES = (429, 500, 502, 503, 504)


class TimeoutAdapter(HTTPAdapter):
    def __init__(self, timeout: float, **kwargs):
        self.timeout = timeout
        super().__init__(**kwargs)

    def send(self, request, **kwargs):
        kwargs["timeout"] = kwargs.get("timeout") or self.timeout
        return super().send(request, **kwargs)


def make_session(
    timeout: float = 30, retries: int = 5, backoff_factor: float = 1.0
) -> requests.Session:
    retry = Retry(
        total=retries,
        backoff_factor=backoff_factor,
        status_forcelist=RETRY_STATUSES,
        allowed_methods=("GET",),
        raise_on_status=False,
    )
    adapter = TimeoutAdapter(timeout, max_retries=retry)
    session = requests.Session()
    session.mount("https://", adapter)
    session.mount("http://", adapter)
    session.headers["User-Agent"] = USER_AGENT
    return session
