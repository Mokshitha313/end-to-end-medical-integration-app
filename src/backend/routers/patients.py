from fastapi import APIRouter, HTTPException, Depends
from datetime import datetime, timezone
from bson import ObjectId

from database import get_database
from models.patient import PatientCreate, PatientResponse
from routers.auth import get_current_user

router = APIRouter(prefix="/api/patients", tags=["patients"])


@router.post("", response_model=PatientResponse, status_code=201)
async def create_patient(
    data: PatientCreate,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])
    now = datetime.now(timezone.utc)
    result = await db.patients.insert_one({
        "user_id": user_id,
        "name": data.name,
        "age": data.age,
        "gender": data.gender,
        "blood_group": data.blood_group,
        "phone": data.phone,
        "email": data.email,
        "address": data.address,
        "medical_history": data.medical_history,
        "allergies": data.allergies,
        "emergency_contact": data.emergency_contact,
        "created_at": now,
    })
    return PatientResponse(
        id=str(result.inserted_id),
        user_id=user_id,
        name=data.name,
        age=data.age,
        gender=data.gender,
        blood_group=data.blood_group,
        phone=data.phone,
        email=data.email,
        address=data.address,
        medical_history=data.medical_history,
        allergies=data.allergies,
        emergency_contact=data.emergency_contact,
        created_at=now,
    )


@router.get("", response_model=list[PatientResponse])
async def get_patients(current_user: dict = Depends(get_current_user)):
    db = get_database()
    user_id = str(current_user["_id"])
    cursor = db.patients.find({"user_id": user_id}).sort("created_at", -1)
    result = []
    async for doc in cursor:
        result.append(_doc_to_response(doc))
    return result


@router.get("/{patient_id}", response_model=PatientResponse)
async def get_patient(
    patient_id: str,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])
    doc = await db.patients.find_one({"_id": ObjectId(patient_id), "user_id": user_id})
    if not doc:
        raise HTTPException(status_code=404, detail="Patient not found")
    return _doc_to_response(doc)


@router.put("/{patient_id}", response_model=PatientResponse)
async def update_patient(
    patient_id: str,
    data: PatientCreate,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])
    doc = await db.patients.find_one({"_id": ObjectId(patient_id), "user_id": user_id})
    if not doc:
        raise HTTPException(status_code=404, detail="Patient not found")
    await db.patients.update_one(
        {"_id": ObjectId(patient_id)},
        {"$set": {
            "name": data.name,
            "age": data.age,
            "gender": data.gender,
            "blood_group": data.blood_group,
            "phone": data.phone,
            "email": data.email,
            "address": data.address,
            "medical_history": data.medical_history,
            "allergies": data.allergies,
            "emergency_contact": data.emergency_contact,
        }},
    )
    updated = await db.patients.find_one({"_id": ObjectId(patient_id)})
    return _doc_to_response(updated)


@router.delete("/{patient_id}")
async def delete_patient(
    patient_id: str,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])
    doc = await db.patients.find_one({"_id": ObjectId(patient_id), "user_id": user_id})
    if not doc:
        raise HTTPException(status_code=404, detail="Patient not found")
    await db.patients.delete_one({"_id": ObjectId(patient_id)})
    return {"message": "Patient deleted"}


def _doc_to_response(doc: dict) -> PatientResponse:
    return PatientResponse(
        id=str(doc["_id"]),
        user_id=doc["user_id"],
        name=doc["name"],
        age=doc["age"],
        gender=doc["gender"],
        blood_group=doc.get("blood_group"),
        phone=doc.get("phone"),
        email=doc.get("email"),
        address=doc.get("address"),
        medical_history=doc.get("medical_history"),
        allergies=doc.get("allergies"),
        emergency_contact=doc.get("emergency_contact"),
        created_at=doc["created_at"],
    )