"""Tests for the data merger."""

import asyncio
from datetime import UTC, datetime, timedelta

import pytest

from src.events import EventBus, EventType
from src.merger import STALE_THRESHOLD_S, DataMerger
from src.models import AppSettings, HRSource, PreferredHRSource, RowingMetrics


def _s4_metrics(**kwargs: object) -> RowingMetrics:
    """Create S4-style metrics (has rowing fields, no HR)."""
    defaults = {
        "timestamp": datetime.now(tz=UTC),
        "stroke_rate": 28.0,
        "stroke_count": 100,
        "distance_m": 500.0,
        "pace_s_per_500m": 120.0,
        "power_watts": 150.0,
        "calories": 50,
        "elapsed_seconds": 600,
    }
    defaults.update(kwargs)
    return RowingMetrics(**defaults)


def _hr_metrics(bpm: int = 140, rr: list[int] | None = None) -> RowingMetrics:
    """Create TICKR-style metrics (has HR, no rowing fields)."""
    return RowingMetrics(
        timestamp=datetime.now(tz=UTC),
        heart_rate_bpm=bpm,
        rr_intervals_ms=rr,
    )


@pytest.fixture
def event_bus() -> EventBus:
    return EventBus()


class TestMergerBasic:
    async def test_s4_plus_hr_merges(self, event_bus: EventBus):
        merger = DataMerger(event_bus)

        # We need a second subscriber to receive merged output.
        # The merger subscribes first, then we subscribe.
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        # Send HR first
        await event_bus.emit(EventType.METRICS_UPDATE, data=_hr_metrics(bpm=145))
        await asyncio.sleep(0.05)

        # Send S4 metrics — triggers merge + re-publish
        await event_bus.emit(EventType.METRICS_UPDATE, data=_s4_metrics())
        await asyncio.sleep(0.05)

        # The merged output will be in our queue
        # Skip any HR-only events we might receive
        merged = None
        while not q_out.empty():
            event = q_out.get_nowait()
            m: RowingMetrics = event.data
            if isinstance(m, RowingMetrics) and m.stroke_rate is not None:
                merged = m

        assert merged is not None
        assert merged.stroke_rate == 28.0
        assert merged.heart_rate_bpm == 145

        await merger.stop()

    async def test_s4_without_hr(self, event_bus: EventBus):
        merger = DataMerger(event_bus)
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        # Only S4, no HR ever sent
        await event_bus.emit(EventType.METRICS_UPDATE, data=_s4_metrics())
        await asyncio.sleep(0.05)

        merged = None
        while not q_out.empty():
            event = q_out.get_nowait()
            m = event.data
            if isinstance(m, RowingMetrics) and m.stroke_rate is not None:
                merged = m

        assert merged is not None
        assert merged.stroke_rate == 28.0
        assert merged.heart_rate_bpm is None

        await merger.stop()


class TestMergerStaleHR:
    async def test_stale_hr_set_to_none(self, event_bus: EventBus):
        merger = DataMerger(event_bus)
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        # Send HR with a timestamp beyond the stale threshold
        old_hr = _hr_metrics(bpm=145).model_copy(
            update={"timestamp": datetime.now(tz=UTC) - timedelta(seconds=STALE_THRESHOLD_S + 1)}
        )
        await event_bus.emit(EventType.METRICS_UPDATE, data=old_hr)
        await asyncio.sleep(0.05)

        # Send S4 metrics
        await event_bus.emit(EventType.METRICS_UPDATE, data=_s4_metrics())
        await asyncio.sleep(0.05)

        merged = None
        while not q_out.empty():
            event = q_out.get_nowait()
            m = event.data
            if isinstance(m, RowingMetrics) and m.stroke_rate is not None:
                merged = m

        assert merged is not None
        assert merged.heart_rate_bpm is None

        await merger.stop()


class TestMergerTickrDisconnected:
    async def test_s4_flows_without_tickr(self, event_bus: EventBus):
        merger = DataMerger(event_bus)
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        # S4 metrics only, TICKR never connected (during a workout started
        # from a freshly reset monitor, so counters pass through unchanged)
        await event_bus.emit(EventType.WORKOUT_STARTED)
        await asyncio.sleep(0.01)
        await event_bus.emit(EventType.METRICS_UPDATE, data=_s4_metrics(distance_m=1000.0))
        await asyncio.sleep(0.05)

        merged = None
        while not q_out.empty():
            event = q_out.get_nowait()
            m = event.data
            if isinstance(m, RowingMetrics) and m.stroke_rate is not None:
                merged = m

        assert merged is not None
        assert merged.distance_m == 1000.0
        assert merged.heart_rate_bpm is None
        assert merged.rr_intervals_ms is None

        await merger.stop()


class TestMergerReset:
    async def test_reset_clears_stale_hr(self, event_bus: EventBus):
        merger = DataMerger(event_bus)
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        # Send HR
        await event_bus.emit(EventType.METRICS_UPDATE, data=_hr_metrics(bpm=145))
        await asyncio.sleep(0.05)

        # Reset — simulating new workout
        merger.reset()

        # S4 metrics after reset should have no HR
        await event_bus.emit(EventType.METRICS_UPDATE, data=_s4_metrics())
        await asyncio.sleep(0.05)

        merged = None
        while not q_out.empty():
            event = q_out.get_nowait()
            m = event.data
            if isinstance(m, RowingMetrics) and m.stroke_rate is not None:
                merged = m

        assert merged is not None
        assert merged.heart_rate_bpm is None

        await merger.stop()


def _source_hr(bpm: int, source: HRSource, age_s: float = 0.0) -> RowingMetrics:
    return RowingMetrics(
        timestamp=datetime.now(tz=UTC) - timedelta(seconds=age_s),
        heart_rate_bpm=bpm,
        hr_source=source,
    )


async def _merge_once(event_bus: EventBus, q_out, *hr: RowingMetrics) -> RowingMetrics:
    """Send HR readings then one S4 tick; return the merged output."""
    for m in hr:
        await event_bus.emit(EventType.METRICS_UPDATE, data=m)
    await event_bus.emit(EventType.METRICS_UPDATE, data=_s4_metrics())
    await asyncio.sleep(0.05)
    merged = None
    while not q_out.empty():
        merged = q_out.get_nowait().data
    assert merged is not None
    return merged


class TestMergerHRSourceChoice:
    async def test_apple_preferred_by_default(self, event_bus: EventBus):
        merger = DataMerger(event_bus)
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        merged = await _merge_once(
            event_bus, q_out, _source_hr(150, HRSource.TICKR), _source_hr(140, HRSource.WATCH)
        )
        assert merged.heart_rate_bpm == 140
        assert merged.hr_source == HRSource.WATCH
        await merger.stop()

    async def test_tickr_preferred(self, event_bus: EventBus):
        merger = DataMerger(event_bus, preferred_hr_source=PreferredHRSource.TICKR)
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        merged = await _merge_once(
            event_bus, q_out, _source_hr(150, HRSource.TICKR), _source_hr(140, HRSource.AIRPODS)
        )
        assert merged.heart_rate_bpm == 150
        assert merged.hr_source == HRSource.TICKR
        await merger.stop()

    async def test_falls_back_when_preferred_is_stale(self, event_bus: EventBus):
        merger = DataMerger(event_bus)
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        merged = await _merge_once(
            event_bus,
            q_out,
            _source_hr(140, HRSource.WATCH, age_s=STALE_THRESHOLD_S + 1),
            _source_hr(150, HRSource.TICKR),
        )
        assert merged.heart_rate_bpm == 150
        assert merged.hr_source == HRSource.TICKR
        await merger.stop()

    async def test_untagged_hr_counts_as_tickr(self, event_bus: EventBus):
        merger = DataMerger(event_bus)
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        merged = await _merge_once(event_bus, q_out, _hr_metrics(bpm=133))
        assert merged.heart_rate_bpm == 133
        assert merged.hr_source == HRSource.TICKR
        await merger.stop()

    async def test_follows_settings_changed(self, event_bus: EventBus):
        merger = DataMerger(event_bus)
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        await event_bus.emit(
            EventType.SETTINGS_CHANGED,
            data=AppSettings(preferred_hr_source=PreferredHRSource.TICKR),
        )
        await asyncio.sleep(0.05)
        assert merger.preferred_hr_source == PreferredHRSource.TICKR

        merged = await _merge_once(
            event_bus, q_out, _source_hr(150, HRSource.TICKR), _source_hr(140, HRSource.WATCH)
        )
        assert merged.hr_source == HRSource.TICKR
        await merger.stop()

    async def test_no_hr_has_no_source(self, event_bus: EventBus):
        merger = DataMerger(event_bus)
        await merger.start()
        q_out = event_bus.subscribe(EventType.MERGED_METRICS)

        merged = await _merge_once(event_bus, q_out)
        assert merged.heart_rate_bpm is None
        assert merged.hr_source is None
        await merger.stop()
