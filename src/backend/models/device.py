from pydantic import BaseModel
from datetime import datetime


class DeviceCreate(BaseModel):
    device_id: str
    device_name: str
    connection_type: str = "BLE"


class DeviceResponse(BaseModel):
    id: str
    user_id: str
    device_id: str
    device_name: str
    connection_type: str
    last_seen: datetime
