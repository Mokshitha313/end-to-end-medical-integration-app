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
    session_id: Optional[str] = None
    patient_id: Optional[str] = None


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
    session_id: Optional[str] = None
    patient_id: Optional[str] = None