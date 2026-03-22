from pydantic import BaseModel, validator
from datetime import datetime


class DeviceCreate(BaseModel):
    device_id: str
    device_name: str
    connection_type: str = "BLE"

    @validator("connection_type")
    def validate_connection_type(cls, v):
        if v.upper() not in {"BLE", "WIFI"}:
            raise ValueError("connection_type must be BLE or WIFI")
        return v.upper()


class DeviceResponse(BaseModel):
    id: str
    user_id: str
    device_id: str
    device_name: str
    connection_type: str
    last_seen: datetime
