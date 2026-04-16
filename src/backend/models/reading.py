from pydantic import BaseModel, validator
from typing import Optional, List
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
    audio_data: Optional[str] = None  # Base64 encoded audio payload (will be saved as WAV file)
    signal_points: Optional[List[float]] = None  # pre-computed waveform points for visualization

    @validator("connection_mode")
    def validate_connection_mode(cls, v):
        if v.upper() not in {"BLE", "WIFI", "MIC"}:
            raise ValueError("connection_mode must be BLE, WIFI, or MIC")
        return v.upper()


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
    audio_file_path: Optional[str] = None  # Path to saved WAV file
    signal_points: Optional[List[float]] = None