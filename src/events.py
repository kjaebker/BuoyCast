"""Event bus for inter-component communication via asyncio.Queue."""

import asyncio
from dataclasses import dataclass, field
from datetime import UTC, datetime
from enum import Enum
from typing import Any


class EventType(str, Enum):
    """All event types flowing through the bus."""

    METRICS_UPDATE = "metrics_update"
    WORKOUT_STARTED = "workout_started"
    WORKOUT_PAUSED = "workout_paused"
    WORKOUT_RESUMED = "workout_resumed"
    WORKOUT_ENDED = "workout_ended"
    TICKR_CONNECTED = "tickr_connected"
    TICKR_DISCONNECTED = "tickr_disconnected"
    S4_CONNECTED = "s4_connected"
    S4_DISCONNECTED = "s4_disconnected"
    MERGED_METRICS = "merged_metrics"
    IDLE_WARNING = "idle_warning"
    STRAVA_UPLOAD_STATUS = "strava_upload_status"
    # The recorder has written a finished workout's summary; data: workout_id (str)
    WORKOUT_SAVED = "workout_saved"
    # An HTTP export attempt changed a workout's export status; data: dict
    EXPORT_STATUS = "export_status"
    # Pushed by the S4 the instant each drive starts/ends (SS/SE); data: StrokeEvent
    STROKE = "stroke"
    # App settings were changed through the API; data: AppSettings
    SETTINGS_CHANGED = "settings_changed"
    # An iPhone/iPad app opened or closed WS /ws/hr; data: dict(connected, source)
    APPLE_HR_CONNECTED = "apple_hr_connected"
    APPLE_HR_DISCONNECTED = "apple_hr_disconnected"


@dataclass(slots=True)
class Event:
    """Typed event envelope carried on the bus.

    Uses a dataclass instead of Pydantic BaseModel for minimal overhead —
    events are created at high frequency (~5/sec × N subscribers) on the
    hot path and never cross a trust boundary that requires validation.
    """

    type: EventType
    data: Any = None
    timestamp: datetime = field(default_factory=lambda: datetime.now(tz=UTC))


class EventBus:
    """Pub/sub event bus backed by asyncio.Queue instances.

    Each subscriber gets its own queue, so multiple consumers receive
    every event independently.
    """

    def __init__(self) -> None:
        self._subscribers: dict[EventType, list[asyncio.Queue[Event]]] = {}

    def subscribe(self, event_type: EventType) -> asyncio.Queue[Event]:
        """Subscribe to an event type. Returns a queue that will receive matching events."""
        queue: asyncio.Queue[Event] = asyncio.Queue()
        self._subscribers.setdefault(event_type, []).append(queue)
        return queue

    def unsubscribe(self, event_type: EventType, queue: asyncio.Queue[Event]) -> None:
        """Remove a subscription."""
        queues = self._subscribers.get(event_type, [])
        try:
            queues.remove(queue)
        except ValueError:
            pass

    async def publish(self, event: Event) -> None:
        """Publish an event to all subscribers of its type."""
        for queue in self._subscribers.get(event.type, []):
            await queue.put(event)

    async def emit(self, event_type: EventType, data: Any = None) -> None:
        """Convenience: create and publish an event in one call."""
        await self.publish(Event(type=event_type, data=data))

    def subscriber_count(self, event_type: EventType) -> int:
        """Number of active subscribers for an event type."""
        return len(self._subscribers.get(event_type, []))
