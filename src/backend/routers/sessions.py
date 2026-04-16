from fastapi import APIRouter, HTTPException, Depends, Query
from datetime import datetime, timezone
from typing import Optional
from bson import ObjectId
from bson.errors import InvalidId

from database import get_database
from models.sessions import SessionCreate, SessionEnd, SessionResponse
from routers.auth import get_current_user

router = APIRouter(prefix="/api/sessions", tags=["sessions"])


def _as_utc(dt: Optional[datetime]) -> Optional[datetime]:
    if dt is None:
        return None
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


@router.post("", response_model=SessionResponse, status_code=201)
async def start_session(
    data: SessionCreate,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])

    # Check if there's already an active session for this PATIENT + DEVICE combo
    # (Allow different patients to have concurrent sessions on the same device)
    existing = await db.sessions.find_one({
        "user_id": user_id,
        "patient_id": data.patient_id,
        "device_id": data.device_id,
        "is_active": True,
    })
    if existing:
        stale_end = datetime.now(timezone.utc)
        stale_start = _as_utc(existing.get("start_time"))
        stale_duration = None
        if stale_start:
            stale_duration = max(0, int((stale_end - stale_start).total_seconds()))

        stale_count = await db.readings.count_documents({"session_id": str(existing["_id"])})
        await db.sessions.update_one(
            {"_id": existing["_id"]},
            {"$set": {
                "end_time": stale_end,
                "is_active": False,
                "reading_count": stale_count,
                "duration_seconds": stale_duration,
                "notes": existing.get("notes") or "Auto-closed stale active session",
            }},
        )

    now = datetime.now(timezone.utc)
    result = await db.sessions.insert_one({
        "user_id": user_id,
        "patient_id": data.patient_id,
        "device_id": data.device_id,
        "session_name": data.session_name or f"Session {now.strftime('%d/%m/%Y %H:%M')}",
        "notes": data.notes,
        "start_time": now,
        "end_time": None,
        "is_active": True,
        "reading_count": 0,
    })
    return SessionResponse(
        id=str(result.inserted_id),
        user_id=user_id,
        patient_id=data.patient_id,
        device_id=data.device_id,
        session_name=data.session_name or f"Session {now.strftime('%d/%m/%Y %H:%M')}",
        notes=data.notes,
        start_time=now,
        end_time=None,
        is_active=True,
        reading_count=0,
        duration_seconds=None,
    )


@router.post("/{session_id}/end", response_model=SessionResponse)
async def end_session(
    session_id: str,
    data: SessionEnd,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])
    doc = await db.sessions.find_one({"_id": ObjectId(session_id), "user_id": user_id})
    if not doc:
        raise HTTPException(status_code=404, detail="Session not found")
    if not doc.get("is_active"):
        raise HTTPException(status_code=400, detail="Session already ended")

    now = datetime.now(timezone.utc)
    count = await db.readings.count_documents({"session_id": session_id})
    
    # Calculate duration in seconds
    start_time = doc.get("start_time")
    duration_seconds = data.duration_seconds
    if duration_seconds is None and start_time:
        duration_seconds = int((now - _as_utc(start_time)).total_seconds())
    
    await db.sessions.update_one(
        {"_id": ObjectId(session_id)},
        {"$set": {
            "end_time": now,
            "is_active": False,
            "notes": data.notes or doc.get("notes"),
            "reading_count": count,
            "duration_seconds": duration_seconds,
        }},
    )
    updated = await db.sessions.find_one({"_id": ObjectId(session_id)})
    return _doc_to_response(updated)


@router.get("", response_model=list[SessionResponse])
async def get_sessions(
    current_user: dict = Depends(get_current_user),
    patient_id: Optional[str] = Query(None),
    active_only: bool = Query(False),
):
    db = get_database()
    user_id = str(current_user["_id"])
    query: dict = {"user_id": user_id}
    if patient_id:
        query["patient_id"] = patient_id
    if active_only:
        query["is_active"] = True
    cursor = db.sessions.find(query).sort("start_time", -1)
    result = []
    async for doc in cursor:
        count = await db.readings.count_documents({"session_id": str(doc["_id"])})
        doc["reading_count"] = count
        result.append(_doc_to_response(doc))
    return result


@router.get("/active", response_model=list[SessionResponse])
async def get_active_sessions(current_user: dict = Depends(get_current_user)):
    db = get_database()
    user_id = str(current_user["_id"])
    cursor = db.sessions.find({"user_id": user_id, "is_active": True})
    result = []
    async for doc in cursor:
        result.append(_doc_to_response(doc))
    return result


@router.delete("/{session_id}")
async def delete_session(
    session_id: str,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])

    try:
        oid = ObjectId(session_id)
    except InvalidId:
        raise HTTPException(status_code=400, detail="Invalid session id")

    doc = await db.sessions.find_one({"_id": oid, "user_id": user_id})
    if not doc:
        raise HTTPException(status_code=404, detail="Session not found")

    await db.readings.delete_many({"session_id": session_id, "user_id": user_id})
    await db.sessions.delete_one({"_id": oid, "user_id": user_id})
    return {"ok": True}


def _doc_to_response(doc: dict) -> SessionResponse:
    # Calculate duration if end_time exists but duration_seconds is not set
    duration_seconds = doc.get("duration_seconds")
    if duration_seconds is None and doc.get("end_time"):
        start_time = _as_utc(doc.get("start_time"))
        end_time = _as_utc(doc.get("end_time"))
        if start_time and end_time:
            duration_seconds = int((end_time - start_time).total_seconds())
    
    return SessionResponse(
        id=str(doc["_id"]),
        user_id=doc["user_id"],
        patient_id=doc.get("patient_id"),
        device_id=doc["device_id"],
        session_name=doc.get("session_name"),
        notes=doc.get("notes"),
        start_time=doc["start_time"],
        end_time=doc.get("end_time"),
        is_active=doc.get("is_active", False),
        reading_count=doc.get("reading_count", 0),
        duration_seconds=duration_seconds,
    )