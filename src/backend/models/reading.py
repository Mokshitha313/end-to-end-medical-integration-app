"""
MediCare — Reading model (updated)
Added optional session_id field.

Replace: src/backend/models/reading.py
"""

from pydantic import BaseModel
from typing import Optional
from datetime import datetime


class ReadingCreate(BaseModel):
    device_id: str
    raw_value: str
    reading_type: Optional[str] = None
    value: Optional[float] = None
    unit: Optional[str] = None
    connection_mode: str = "BLE"
    session_id: Optional[str] = None   # ← NEW: links reading to a session


class ReadingResponse(BaseModel):
    id: str
    user_id: str
    device_id: str
    raw_value: str
    reading_type: Optional[str] = None
    value: Optional[float] = None
    unit: Optional[str] = None
    timestamp: datetime
    connection_mode: str