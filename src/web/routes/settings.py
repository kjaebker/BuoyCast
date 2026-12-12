"""Settings API endpoints."""

from fastapi import APIRouter, Request
from pydantic import BaseModel

from src.events import EventType
from src.models import PreferredHRSource
from src.storage.queries import get_app_settings, update_app_settings

router = APIRouter()


class SettingsUpdateRequest(BaseModel):
    """Request body for partial settings updates."""

    include_hr_in_strava_upload: bool | None = None
    preferred_hr_source: PreferredHRSource | None = None


@router.get("/settings")
async def get_settings(request: Request):
    """Get current app settings."""
    state = request.app.state.app_state
    settings = await get_app_settings(state.db)
    return settings.model_dump(mode="json")


@router.put("/settings")
async def update_settings(request: Request, body: SettingsUpdateRequest):
    """Update app settings (partial update)."""
    state = request.app.state.app_state
    update_fields = {k: v for k, v in body.model_dump(mode="json").items() if v is not None}
    if update_fields:
        await update_app_settings(state.db, **update_fields)
    settings = await get_app_settings(state.db)
    if update_fields and state.event_bus is not None:
        # The merger follows preferred_hr_source through this event.
        await state.event_bus.emit(EventType.SETTINGS_CHANGED, data=settings)
    return settings.model_dump(mode="json")
