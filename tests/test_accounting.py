"""Usage accounting: failed calls and error text. No network."""

from io import BytesIO
from uuid import uuid4

import pytest

from harness.accounting import UsageRecorder, dollars, error_text, fetch_price


@pytest.fixture
def price(monkeypatch):
    """``fetch_price`` for an endpoint with the given pricing."""

    def fetch(pricing: bytes):
        payload = b'{"data":{"endpoints":[{"tag":"test","pricing":' + pricing + b"}]}}"
        monkeypatch.setattr("urllib.request.urlopen", lambda *a, **kw: BytesIO(payload))
        return fetch_price("model", "test")

    return fetch


def test_endpoint_requires_explicit_finite_prices(price):
    free = price(b'{"prompt":0,"completion":"0"}')
    assert free.prompt == free.completion == 0
    for invalid in [b'{"prompt":0}', b'{"completion":0}', b'{"prompt":"NaN","completion":0}']:
        with pytest.raises(ValueError):
            price(invalid)


def test_an_endpoint_without_a_cache_price_charges_the_prompt_price(price):
    missing = price(b'{"prompt":"0.000001","completion":"0.000004"}')
    assert missing.input_cache_read == missing.input_cache_write == 1e-6
    usage = {"input_tokens": 1000, "output_tokens": 0, "input_token_details": {"cache_read": 400}}
    assert dollars(usage, missing) == pytest.approx(0.001)
    # A price of zero is a price: this endpoint does not charge for cached tokens.
    free = price(b'{"prompt":"0.000001","completion":"0.000004","input_cache_read":"0"}')
    assert free.input_cache_read == 0


class HTTPError(Exception):
    status_code = 429

    def __repr__(self) -> str:
        return "HTTPError(body='{\"user_id\":\"user_secret\"}', headers={'set-cookie': 'x'})"


def test_error_text_leaves_out_body_and_headers():
    text = error_text(HTTPError("Provider returned error"))
    assert text == "HTTPError (HTTP 429): Provider returned error"


def test_failed_call_is_not_a_model_call_or_unpriced():
    rec = UsageRecorder(prices=[])
    run_id = uuid4()
    rec.on_chat_model_start({}, [], run_id=run_id)
    rec.on_llm_error(HTTPError("rate limited"), run_id=run_id)
    t = rec.totals()
    assert (t.model_calls, t.unpriced_calls, t.failed_calls) == (0, 0, 1)
    assert "user_secret" not in rec.dump()["model_calls"][0]["error"]


def test_openai_model_pricing_and_unknown_model():
    from harness.openai_model import PRICES

    price = PRICES["gpt-6.2-sol"]
    cost = dollars(
        {
            "input_tokens": 1000,
            "output_tokens": 200,
            "input_token_details": {"cache_read": 400, "cache_creation": 0},
        },
        price,
    )
    # 600 uncached * 2e-6 + 400 cached * 1e-7 + 200 out * 1e-5
    assert abs(cost - (0.0012 + 0.00004 + 0.002)) < 1e-12
    assert PRICES.get("unknown-openai-model") is None
