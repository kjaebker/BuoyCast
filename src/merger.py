"""Data merger — combines S4 rowing metrics with heart rate data.

Subscribes to METRICS_UPDATE events from every source, maintains latest
values independently, and publishes a unified RowingMetrics on each S4 tick.

Heart rate can come from the TICKR (read by the Pi) or from an Apple Watch
or AirPods (relayed by the iPhone/iPad app over /ws/hr). The Settings toggle
``preferred_hr_source`` picks which one wins; the other is the fallback
while the preferred one is stale or silent.
"""

from __future__ import annotations

import asyncio
import logging
from datetime import UTC, datetime

from src.events import EventBus, EventType
from src.models import AppSettings, HRSource, PreferredHRSource, RowingMetrics
from src.workout.counters import WorkoutCounters

logger = logging.getLogger(__name__)

# If TICKR data is older than this, treat HR as unavailable.
# 5 seconds gives ample margin for BLE notification jitter (~1Hz)
# while still clearing stale data after a genuine disconnect.
STALE_THRESHOLD_S = 5.0


def _hr_group(metrics: RowingMetrics) -> PreferredHRSource:
    """Which side of the Settings toggle a reading belongs to."""
    if metrics.hr_source in (HRSource.WATCH, HRSource.AIRPODS):
        return PreferredHRSource.APPLE
    return PreferredHRSource.TICKR


class DataMerger:
    """Merges S4 and TICKR metrics streams into a unified output.

    The merger distinguishes S4 vs TICKR metrics by checking which fields
    are populated: S4 metrics have stroke_rate/distance/etc., TICKR metrics
    have heart_rate_bpm/rr_intervals.

    On each S4 update, a merged RowingMetrics is published with the latest
    HR data overlaid — unless the HR data is stale (> 3s old).
    """

    def __init__(
        self,
        event_bus: EventBus,
        preferred_hr_source: PreferredHRSource = PreferredHRSource.APPLE,
    ) -> None:
        self._bus = event_bus
        self._running = False
        self._task: asyncio.Task[None] | None = None
        self.preferred_hr_source = preferred_hr_source

        # Latest data from each source; HR is kept per side of the toggle
        self._latest_s4: RowingMetrics | None = None
        self._latest_hr: dict[PreferredHRSource, RowingMetrics] = {}

        # Rebases the S4's cumulative counters onto the current workout.
        self._counters = WorkoutCounters()
        self._lifecycle_task: asyncio.Task[None] | None = None

    async def start(self) -> None:
        """Start listening for metrics and workout lifecycle events."""
        self._running = True
        self._queue = self._bus.subscribe(EventType.METRICS_UPDATE)
        self._started_q = self._bus.subscribe(EventType.WORKOUT_STARTED)
        self._ended_q = self._bus.subscribe(EventType.WORKOUT_ENDED)
        self._settings_q = self._bus.subscribe(EventType.SETTINGS_CHANGED)
        self._task = asyncio.create_task(self._run_loop())
        self._lifecycle_task = asyncio.create_task(self._lifecycle_loop())

    async def stop(self) -> None:
        """Stop the merger."""
        self._running = False
        if self._task:
            self._task.cancel()
            try:
                await self._task
            except asyncio.CancelledError:
                pass
            self._task = None
        if self._lifecycle_task:
            self._lifecycle_task.cancel()
            try:
                await self._lifecycle_task
            except asyncio.CancelledError:
                pass
            self._lifecycle_task = None
        if hasattr(self, "_queue"):
            self._bus.unsubscribe(EventType.METRICS_UPDATE, self._queue)
            self._bus.unsubscribe(EventType.WORKOUT_STARTED, self._started_q)
            self._bus.unsubscribe(EventType.WORKOUT_ENDED, self._ended_q)
            self._bus.unsubscribe(EventType.SETTINGS_CHANGED, self._settings_q)

    async def _lifecycle_loop(self) -> None:
        """Track workout start/end (counters) and the preferred HR source."""
        started = asyncio.ensure_future(self._started_q.get())
        ended = asyncio.ensure_future(self._ended_q.get())
        changed = asyncio.ensure_future(self._settings_q.get())
        try:
            while self._running:
                done, _ = await asyncio.wait(
                    {started, ended, changed}, return_when=asyncio.FIRST_COMPLETED
                )
                if started in done:
                    self._counters.start_workout()
                    started = asyncio.ensure_future(self._started_q.get())
                if ended in done:
                    self._counters.end_workout()
                    ended = asyncio.ensure_future(self._ended_q.get())
                if changed in done:
                    settings = changed.result().data
                    if isinstance(settings, AppSettings):
                        self.preferred_hr_source = settings.preferred_hr_source
                    changed = asyncio.ensure_future(self._settings_q.get())
        finally:
            started.cancel()
            ended.cancel()
            changed.cancel()

    async def _run_loop(self) -> None:
        """Process incoming metrics events."""
        while self._running:
            try:
                event = await self._queue.get()
            except asyncio.CancelledError:
                raise

            metrics: RowingMetrics = event.data
            if not isinstance(metrics, RowingMetrics):
                continue

            if self._is_hr_source(metrics):
                self._latest_hr[_hr_group(metrics)] = metrics
            else:
                # S4 source — rebase counters, merge and publish
                self._latest_s4 = self._counters.apply(metrics)
                merged = self._merge()
                await self._bus.emit(EventType.MERGED_METRICS, data=merged)

    def _is_hr_source(self, metrics: RowingMetrics) -> bool:
        """Determine if metrics came from an HR device (HR only) vs S4."""
        # HR metrics have HR but no rowing data
        return metrics.heart_rate_bpm is not None and metrics.stroke_rate is None

    def _merge(self) -> RowingMetrics:
        """Merge latest S4 data with latest HR data."""
        s4 = self._latest_s4
        if s4 is None:
            return RowingMetrics(timestamp=datetime.now(tz=UTC))

        hr = self._fresh_hr()

        return RowingMetrics(
            timestamp=datetime.now(tz=UTC),
            stroke_rate=s4.stroke_rate,
            stroke_count=s4.stroke_count,
            distance_m=s4.distance_m,
            pace_s_per_500m=s4.pace_s_per_500m,
            power_watts=s4.power_watts,
            calories=s4.calories,
            elapsed_seconds=s4.elapsed_seconds,
            drive_length_cm=s4.drive_length_cm,
            heart_rate_bpm=hr.heart_rate_bpm if hr else None,
            rr_intervals_ms=hr.rr_intervals_ms if hr else None,
            hr_source=(hr.hr_source or HRSource.TICKR) if hr else None,
        )

    def _fresh_hr(self) -> RowingMetrics | None:
        """Latest HR from the preferred side if fresh, else from the other side."""
        other = (
            PreferredHRSource.TICKR
            if self.preferred_hr_source == PreferredHRSource.APPLE
            else PreferredHRSource.APPLE
        )
        now = datetime.now(tz=UTC)
        for group in (self.preferred_hr_source, other):
            hr = self._latest_hr.get(group)
            if hr is not None and (now - hr.timestamp).total_seconds() <= STALE_THRESHOLD_S:
                return hr
        return None

    def reset(self) -> None:
        """Clear cached data — call between workouts to prevent stale HR bleed."""
        self._latest_s4 = None
        self._latest_hr.clear()
