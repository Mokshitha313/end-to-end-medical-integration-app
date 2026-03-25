from pydantic import BaseModel
from typing import Optional
from datetime import datetime


class SessionCreate(BaseModel):
    patient_id: Optional[str] = None
    device_id: str
    session_name: Optional[str] = None
    notes: Optional[str] = None


class SessionEnd(BaseModel):
    notes: Optional[str] = None
    duration_seconds: Optional[int] = None


class SessionResponse(BaseModel):
    id: str
    user_id: str
    patient_id: Optional[str] = None
    device_id: str
    session_name: Optional[str] = None
    notes: Optional[str] = None
    start_time: datetime
    end_time: Optional[datetime] = None
    is_active: bool
    reading_count: int = 0
    duration_seconds: Optional[int] = None