from fastapi import APIRouter, Depends, HTTPException, Query
from datetime import datetime, timezone
from typing import Optional
from bson import ObjectId
from bson.errors import InvalidId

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

    session_doc = None
    session_oid = None
    resolved_patient_id = data.patient_id

    if data.session_id:
        try:
            session_oid = ObjectId(data.session_id)
        except InvalidId:
            raise HTTPException(status_code=400, detail="Invalid session_id")

        session_doc = await db.sessions.find_one({"_id": session_oid, "user_id": user_id})
        if not session_doc:
            raise HTTPException(status_code=404, detail="Session not found")

        session_patient_id = session_doc.get("patient_id")
        if not resolved_patient_id:
            resolved_patient_id = session_patient_id
        elif session_patient_id and resolved_patient_id != session_patient_id:
            raise HTTPException(
                status_code=400,
                detail="patient_id does not match the selected session",
            )

        if session_doc.get("device_id") != data.device_id:
            raise HTTPException(
                status_code=400,
                detail="device_id does not match the selected session",
            )

    if not resolved_patient_id:
        raise HTTPException(
            status_code=400,
            detail="patient_id is required for every reading",
        )

    try:
        patient_oid = ObjectId(resolved_patient_id)
    except InvalidId:
        raise HTTPException(status_code=400, detail="Invalid patient_id")

    patient_doc = await db.patients.find_one({"_id": patient_oid, "user_id": user_id})
    if not patient_doc:
        raise HTTPException(status_code=404, detail="Patient not found")

    doc = {
        "user_id": user_id,
        "device_id": data.device_id,
        "raw_value": data.raw_value,
        "reading_type": data.reading_type,
        "value": data.value,
        "unit": data.unit,
        "timestamp": now,
        "connection_mode": data.connection_mode,
        "session_id": data.session_id,
        "patient_id": resolved_patient_id,
    }

    result = await db.readings.insert_one(doc)

    # Increment session reading count if session_id provided
    if session_oid is not None:
        await db.sessions.update_one(
            {"_id": session_oid},
            {"$inc": {"reading_count": 1}},
        )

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
        session_id=data.session_id,
        patient_id=resolved_patient_id,
    )


@router.get("", response_model=list[ReadingResponse])
async def get_readings(
    current_user: dict = Depends(get_current_user),
    device_id: Optional[str] = Query(None),
    patient_id: Optional[str] = Query(None),
    session_id: Optional[str] = Query(None),
    reading_type: Optional[str] = Query(None),
    start_date: Optional[str] = Query(None),   # ISO format: 2025-01-01T00:00:00
    end_date: Optional[str] = Query(None),
    limit: int = Query(50, ge=1, le=500),
    skip: int = Query(0, ge=0),
):
    db = get_database()
    user_id = str(current_user["_id"])
    query: dict = {"user_id": user_id}
    if device_id:
        query["device_id"] = device_id
    if patient_id:
        query["patient_id"] = patient_id
    if session_id:
        query["session_id"] = session_id
    if reading_type:
        query["reading_type"] = reading_type.upper()
    if start_date or end_date:
        ts_filter = {}
        if start_date:
            ts_filter["$gte"] = datetime.fromisoformat(start_date)
        if end_date:
            ts_filter["$lte"] = datetime.fromisoformat(end_date)
        query["timestamp"] = ts_filter

    cursor = db.readings.find(query).sort("timestamp", -1).skip(skip).limit(limit)
    result = []
    async for doc in cursor:
        result.append(_doc_to_response(doc))
    return result


@router.get("/count")
async def count_readings(
    current_user: dict = Depends(get_current_user),
    patient_id: Optional[str] = Query(None),
):
    db = get_database()
    user_id = str(current_user["_id"])
    query: dict = {"user_id": user_id}
    if patient_id:
        query["patient_id"] = patient_id
    total = await db.readings.count_documents(query)
    return {"count": total}


@router.get("/summary")
async def get_summary(
    current_user: dict = Depends(get_current_user),
    patient_id: Optional[str] = Query(None),
):
    """Get min/max/avg for each reading type — for a patient or all readings."""
    db = get_database()
    user_id = str(current_user["_id"])
    match: dict = {"user_id": user_id, "value": {"$ne": None}}
    if patient_id:
        match["patient_id"] = patient_id

    pipeline = [
        {"$match": match},
        {"$group": {
            "_id": "$reading_type",
            "min": {"$min": "$value"},
            "max": {"$max": "$value"},
            "avg": {"$avg": "$value"},
            "count": {"$sum": 1},
            "unit": {"$first": "$unit"},
        }},
    ]
    cursor = db.readings.aggregate(pipeline)
    result = {}
    async for doc in cursor:
        if doc["_id"]:
            result[doc["_id"]] = {
                "min": round(doc["min"], 2),
                "max": round(doc["max"], 2),
                "avg": round(doc["avg"], 2),
                "count": doc["count"],
                "unit": doc["unit"],
            }
    return result


def _doc_to_response(doc: dict) -> ReadingResponse:
    return ReadingResponse(
        id=str(doc["_id"]),
        user_id=doc["user_id"],
        device_id=doc["device_id"],
        raw_value=doc["raw_value"],
        reading_type=doc.get("reading_type"),
        value=doc.get("value"),
        unit=doc.get("unit"),
        timestamp=doc["timestamp"],
        connection_mode=doc["connection_mode"],
        session_id=doc.get("session_id"),
        patient_id=doc.get("patient_id"),
    )