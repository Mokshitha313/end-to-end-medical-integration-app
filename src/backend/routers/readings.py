"""
MediCare — Readings Router (updated)
Added optional session_id field so readings can be linked to a session.

Replace: src/backend/routers/readings.py
"""

from fastapi import APIRouter, Depends, Query
from datetime import datetime, timezone
from typing import Optional
from bson import ObjectId

from database import get_database
from models.reading import ReadingCreate, ReadingResponse
from routers.auth import get_current_user

router = APIRouter(prefix="/api/readings", tags=["readings"])


@router.post("", response_model=ReadingResponse, status_code=201)
async def store_reading(
    data: ReadingCreate,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])
    now = datetime.now(timezone.utc)

    doc = {
        "user_id":        user_id,
        "device_id":      data.device_id,
        "raw_value":      data.raw_value,
        "reading_type":   data.reading_type,
        "value":          data.value,
        "unit":           data.unit,
        "timestamp":      now,
        "connection_mode": data.connection_mode,
    }

    # Link to session if provided
    if hasattr(data, "session_id") and data.session_id:
        doc["session_id"] = data.session_id

    result = await db.readings.insert_one(doc)

    return ReadingResponse(
        id=str(result.inserted_id),
        user_id=user_id,
        device_id=data.device_id,
        raw_value=data.raw_value,
        reading_type=data.reading_type,
        value=data.value,
        unit=data.unit,
        timestamp=now,
        connection_mode=data.connection_mode,
    )


@router.get("", response_model=list[ReadingResponse])
async def get_readings(
    current_user: dict = Depends(get_current_user),
    device_id: Optional[str] = Query(None),
    limit: int = Query(50, ge=1, le=200),
    skip:  int = Query(0, ge=0),
):
    db = get_database()
    user_id = str(current_user["_id"])
    query: dict = {"user_id": user_id}
    if device_id:
        query["device_id"] = device_id
    cursor = db.readings.find(query).sort("timestamp", -1).skip(skip).limit(limit)
    result = []
    async for doc in cursor:
        result.append(ReadingResponse(
            id=str(doc["_id"]),
            user_id=doc["user_id"],
            device_id=doc["device_id"],
            raw_value=doc["raw_value"],
            reading_type=doc.get("reading_type"),
            value=doc.get("value"),
            unit=doc.get("unit"),
            timestamp=doc["timestamp"],
            connection_mode=doc["connection_mode"],
        ))
    return result


@router.get("/count")
async def count_readings(current_user: dict = Depends(get_current_user)):
    db = get_database()
    user_id = str(current_user["_id"])
    total = await db.readings.count_documents({"user_id": user_id})
    return {"count": total}