from fastapi import APIRouter, Depends
from datetime import datetime, timezone
from bson import ObjectId

from database import get_database
from models.device import DeviceCreate, DeviceResponse
from routers.auth import get_current_user

router = APIRouter(prefix="/api/devices", tags=["devices"])


@router.post("", response_model=DeviceResponse, status_code=201)
async def register_device(
    data: DeviceCreate,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])
    now = datetime.now(timezone.utc)

    existing = await db.devices.find_one({"user_id": user_id, "device_id": data.device_id})
    if existing:
        await db.devices.update_one(
            {"_id": existing["_id"]},
            {"$set": {
                "device_name": data.device_name,
                "connection_type": data.connection_type,
                "last_seen": now,
            }},
        )
        return DeviceResponse(
            id=str(existing["_id"]),
            user_id=user_id,
            device_id=data.device_id,
            device_name=data.device_name,
            connection_type=data.connection_type,
            last_seen=now,
        )

    result = await db.devices.insert_one({
        "user_id": user_id,
        "device_id": data.device_id,
        "device_name": data.device_name,
        "connection_type": data.connection_type,
        "last_seen": now,
    })
    return DeviceResponse(
        id=str(result.inserted_id),
        user_id=user_id,
        device_id=data.device_id,
        device_name=data.device_name,
        connection_type=data.connection_type,
        last_seen=now,
    )


@router.get("", response_model=list[DeviceResponse])
async def get_devices(current_user: dict = Depends(get_current_user)):
    db = get_database()
    user_id = str(current_user["_id"])
    cursor = db.devices.find({"user_id": user_id}).sort("last_seen", -1)
    result = []
    async for doc in cursor:
        result.append(DeviceResponse(
            id=str(doc["_id"]),
            user_id=doc["user_id"],
            device_id=doc["device_id"],
            device_name=doc["device_name"],
            connection_type=doc["connection_type"],
            last_seen=doc["last_seen"],
        ))
    return result
