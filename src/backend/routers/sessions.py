"""
MediCare — Sessions Router
Handles recording sessions: start → collect readings → stop
Each session groups all readings between START and STOP commands.

Place this file at:  src/backend/routers/sessions.py

Then add to src/backend/main.py:
    from routers.sessions import router as sessions_router
    app.include_router(sessions_router)
"""

from fastapi import APIRouter, Depends, HTTPException, Query
from datetime import datetime, timezone
from typing import Optional
from bson import ObjectId

from database import get_database
from routers.auth import get_current_user

router = APIRouter(prefix="/api/sessions", tags=["sessions"])


# ─────────────────────────────────────────────────────────────────────────────
# POST /api/sessions/start  — begin a new recording session
# ─────────────────────────────────────────────────────────────────────────────
@router.post("/start", status_code=201)
async def start_session(
    device_id: str,
    device_name: str = "ESP32-MediCare",
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])
    now = datetime.now(timezone.utc)

    # Close any existing open session for this user+device (safety)
    await db.sessions.update_many(
        {"user_id": user_id, "device_id": device_id, "ended_at": None},
        {"$set": {"ended_at": now, "status": "interrupted"}},
    )

    result = await db.sessions.insert_one({
        "user_id":     user_id,
        "device_id":   device_id,
        "device_name": device_name,
        "started_at":  now,
        "ended_at":    None,
        "status":      "recording",  # recording | completed | interrupted
        "reading_count": 0,
        "params_recorded": [],       # e.g. ["TEMP", "HUM"]
    })

    return {
        "session_id": str(result.inserted_id),
        "started_at": now.isoformat(),
        "status": "recording",
    }


# ─────────────────────────────────────────────────────────────────────────────
# POST /api/sessions/{session_id}/stop  — end the session
# ─────────────────────────────────────────────────────────────────────────────
@router.post("/{session_id}/stop")
async def stop_session(
    session_id: str,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])
    now = datetime.now(timezone.utc)

    try:
        oid = ObjectId(session_id)
    except Exception:
        raise HTTPException(status_code=400, detail="Invalid session_id")

    session = await db.sessions.find_one({"_id": oid, "user_id": user_id})
    if not session:
        raise HTTPException(status_code=404, detail="Session not found")

    # Count readings that belong to this session
    count = await db.readings.count_documents({"session_id": session_id})

    # Collect unique param types stored in this session
    pipeline = [
        {"$match": {"session_id": session_id}},
        {"$group": {"_id": "$reading_type"}},
    ]
    params = []
    async for doc in db.readings.aggregate(pipeline):
        if doc["_id"]:
            params.append(doc["_id"])

    await db.sessions.update_one(
        {"_id": oid},
        {"$set": {
            "ended_at":        now,
            "status":          "completed",
            "reading_count":   count,
            "params_recorded": sorted(params),
        }},
    )

    # Calculate duration
    started = session["started_at"]
    duration_s = int((now - started).total_seconds())

    return {
        "session_id":      session_id,
        "ended_at":        now.isoformat(),
        "status":          "completed",
        "reading_count":   count,
        "params_recorded": sorted(params),
        "duration_seconds": duration_s,
    }


# ─────────────────────────────────────────────────────────────────────────────
# GET /api/sessions  — list all sessions for current user
# ─────────────────────────────────────────────────────────────────────────────
@router.get("")
async def list_sessions(
    current_user: dict = Depends(get_current_user),
    limit: int = Query(50, ge=1, le=200),
    skip:  int = Query(0, ge=0),
):
    db = get_database()
    user_id = str(current_user["_id"])
    cursor = (
        db.sessions.find({"user_id": user_id})
        .sort("started_at", -1)
        .skip(skip)
        .limit(limit)
    )
    result = []
    async for doc in cursor:
        started = doc["started_at"]
        ended   = doc.get("ended_at")
        duration_s = None
        if ended:
            duration_s = int((ended - started).total_seconds())

        result.append({
            "session_id":       str(doc["_id"]),
            "device_id":        doc["device_id"],
            "device_name":      doc.get("device_name", ""),
            "started_at":       started.isoformat(),
            "ended_at":         ended.isoformat() if ended else None,
            "status":           doc.get("status", "unknown"),
            "reading_count":    doc.get("reading_count", 0),
            "params_recorded":  doc.get("params_recorded", []),
            "duration_seconds": duration_s,
        })
    return result


# ─────────────────────────────────────────────────────────────────────────────
# GET /api/sessions/{session_id}/readings  — all readings in a session
# ─────────────────────────────────────────────────────────────────────────────
@router.get("/{session_id}/readings")
async def get_session_readings(
    session_id: str,
    current_user: dict = Depends(get_current_user),
    reading_type: Optional[str] = Query(None),
):
    db = get_database()
    user_id = str(current_user["_id"])

    # Verify session belongs to user
    try:
        oid = ObjectId(session_id)
    except Exception:
        raise HTTPException(status_code=400, detail="Invalid session_id")

    session = await db.sessions.find_one({"_id": oid, "user_id": user_id})
    if not session:
        raise HTTPException(status_code=404, detail="Session not found")

    query: dict = {"session_id": session_id}
    if reading_type:
        query["reading_type"] = reading_type

    cursor = db.readings.find(query).sort("timestamp", 1)  # ascending (oldest first)
    readings = []
    async for doc in cursor:
        readings.append({
            "id":           str(doc["_id"]),
            "reading_type": doc.get("reading_type"),
            "value":        doc.get("value"),
            "unit":         doc.get("unit"),
            "raw_value":    doc.get("raw_value"),
            "timestamp":    doc["timestamp"].isoformat(),
        })
    return readings


# ─────────────────────────────────────────────────────────────────────────────
# DELETE /api/sessions/{session_id}  — delete a session + its readings
# ─────────────────────────────────────────────────────────────────────────────
@router.delete("/{session_id}")
async def delete_session(
    session_id: str,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])

    try:
        oid = ObjectId(session_id)
    except Exception:
        raise HTTPException(status_code=400, detail="Invalid session_id")

    session = await db.sessions.find_one({"_id": oid, "user_id": user_id})
    if not session:
        raise HTTPException(status_code=404, detail="Session not found")

    await db.readings.delete_many({"session_id": session_id})
    await db.sessions.delete_one({"_id": oid})

    return {"deleted": True, "session_id": session_id}