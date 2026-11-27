"""Tests for WS /ws/hr: heart rate relayed by the iPhone/iPad app."""

from __future__ import annotations

import json

import pytest
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from src.events import EventBus, EventType
from src.models import AppSettings, HRSource, PreferredHRSource, RowingMetrics
from src.storage.db import Database
from src.web.server import create_app
from src.workout.state import WorkoutStateMachine


@pytest.fixture
async def db():
    d = Database(":memory:")
    await d.connect()
    yield d
    await d.close()


@pytest.fixture
def bus() -> EventBus:
    return EventBus()


@pytest.fixture
def client(bus, db):
    app = create_app(event_bus=bus, state_machine=WorkoutStateMachine(bus), db=db)
    with TestClient(app) as tc:
        yield tc


def _drain(q) -> list:
    out = []
    while not q.empty():
        out.append(q.get_nowait().data)
    return out


def _sync(ws) -> dict:
    """Send an invalid message and wait for its error reply.

    Messages are handled in order, so once the reply arrives every earlier
    message has been published.
    """
    ws.send_text("not json")
    return json.loads(ws.receive_text())


class TestIngest:
    def test_valid_sample_published_as_hr_metrics(self, client, bus):
        q = bus.subscribe(EventType.METRICS_UPDATE)
        with client.websocket_connect("/ws/hr") as ws:
            ws.send_text(json.dumps({"bpm": 142, "rr_intervals_ms": [420, 425], "source": "watch"}))
            _sync(ws)
        [m] = _drain(q)
        assert isinstance(m, RowingMetrics)
        assert m.heart_rate_bpm == 142
        assert m.rr_intervals_ms == [420, 425]
        assert m.hr_source == HRSource.WATCH
        assert m.stroke_rate is None

    def test_airpods_source(self, client, bus):
        q = bus.subscribe(EventType.METRICS_UPDATE)
        with client.websocket_connect("/ws/hr") as ws:
            ws.send_text(json.dumps({"bpm": 120, "source": "airpods"}))
            _sync(ws)
        [m] = _drain(q)
        assert m.hr_source == HRSource.AIRPODS
        assert m.rr_intervals_ms is None

    @pytest.mark.parametrize(
        "msg",
        [
            {"bpm": 300, "source": "watch"},  # out of range
            {"bpm": 140, "source": "tickr"},  # the TICKR is read by the Pi, never relayed
            {"bpm": 140},  # source missing
            {"bpm": 140, "source": "watch", "rr_intervals_ms": [50]},
            {"bpm": 140, "source": "watch", "extra": 1},
        ],
    )
    def test_invalid_sample_rejected_with_error(self, client, bus, msg):
        q = bus.subscribe(EventType.METRICS_UPDATE)
        with client.websocket_connect("/ws/hr") as ws:
            ws.send_text(json.dumps(msg))
            reply = json.loads(ws.receive_text())
            assert reply["type"] == "error"
            assert reply["detail"]
            # The connection stays open for the next sample.
            ws.send_text(json.dumps({"bpm": 140, "source": "watch"}))
            _sync(ws)
        assert [m.heart_rate_bpm for m in _drain(q)] == [140]

    def test_connect_and_disconnect_events(self, client, bus):
        up = bus.subscribe(EventType.APPLE_HR_CONNECTED)
        down = bus.subscribe(EventType.APPLE_HR_DISCONNECTED)
        with client.websocket_connect("/ws/hr") as ws:
            ws.send_text(json.dumps({"bpm": 140, "source": "watch"}))
            ws.send_text(json.dumps({"bpm": 141, "source": "watch"}))
            _sync(ws)
            assert _drain(up) == [{"connected": True, "source": "watch"}]
            assert client.get("/api/status").json()["apple_hr_connected"] is True
        assert client.get("/api/status").json()["apple_hr_connected"] is False
        assert _drain(down) == [{"connected": False, "source": "watch"}]


class TestGuard:
    def test_native_app_without_origin_allowed(self, client):
        with client.websocket_connect("/ws/hr") as ws:
            assert _sync(ws)["type"] == "error"

    def test_same_origin_allowed(self, client):
        with client.websocket_connect("/ws/hr", headers={"Origin": "http://testserver"}) as ws:
            assert _sync(ws)["type"] == "error"

    def test_cross_site_rejected(self, client):
        with pytest.raises(WebSocketDisconnect):
            with client.websocket_connect("/ws/hr", headers={"Origin": "https://evil.com"}):
                pass


class TestPreferredSourceSetting:
    def test_default_is_apple(self, client):
        assert client.get("/api/settings").json()["preferred_hr_source"] == "apple"

    def test_update_emits_settings_changed(self, client, bus):
        q = bus.subscribe(EventType.SETTINGS_CHANGED)
        r = client.put("/api/settings", json={"preferred_hr_source": "tickr"})
        assert r.status_code == 200
        assert r.json()["preferred_hr_source"] == "tickr"
        assert client.get("/api/settings").json()["preferred_hr_source"] == "tickr"
        [s] = _drain(q)
        assert isinstance(s, AppSettings)
        assert s.preferred_hr_source == PreferredHRSource.TICKR

    def test_invalid_value_rejected(self, client):
        r = client.put("/api/settings", json={"preferred_hr_source": "watch"})
        assert r.status_code == 422

    def test_other_settings_kept(self, client):
        client.put("/api/settings", json={"include_hr_in_strava_upload": False})
        client.put("/api/settings", json={"preferred_hr_source": "tickr"})
        s = client.get("/api/settings").json()
        assert s["include_hr_in_strava_upload"] is False
        assert s["preferred_hr_source"] == "tickr"
