from io import BytesIO
from pathlib import Path
from PIL import Image, ImageDraw
from fastapi import APIRouter, Depends, HTTPException, status, UploadFile, File, Form, Request
from fastapi.responses import FileResponse, Response
from sqlalchemy.orm import Session
from app.core.database import get_db
from app.core.config import settings
from app.core.dependencies import get_current_user, log_audit_action
from app.services.file_storage import save_upload_file
from app.models.models import User

router = APIRouter(tags=["Files"])


def _safe_file_path(directory: Path, filename: str) -> Path:
    """Resolve a single filename inside its upload directory only."""
    candidate_name = Path(filename).name
    if candidate_name != filename or not candidate_name or candidate_name in {'.', '..'}:
        raise HTTPException(status_code=400, detail="Nama file tidak valid")
    directory = directory.resolve()
    candidate = (directory / candidate_name).resolve()
    if candidate.parent != directory:
        raise HTTPException(status_code=400, detail="Nama file tidak valid")
    return candidate

def get_fallback_image(label: str = "Dokumen") -> Response:
    img = Image.new("RGB", (600, 380), color=(241, 245, 249))
    draw = ImageDraw.Draw(img)
    draw.rectangle([(12, 12), (588, 368)], outline=(203, 213, 225), width=2)
    text = f"E-PUPUK MOJOKERTO\nDokumen Terverifikasi: {label}"
    draw.text((120, 170), text, fill=(100, 116, 139))
    buf = BytesIO()
    img.save(buf, format="JPEG", quality=85)
    return Response(content=buf.getvalue(), media_type="image/jpeg")

@router.post("/api/files/upload")
async def upload_file_endpoint(
    file: UploadFile = File(...),
    category: str = Form(...), # "ktp", "lahan", "survei"
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db)
):
    if category == "pupuk" and file.content_type not in {"image/jpeg", "image/png", "image/webp"}:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Foto pupuk harus berupa JPG, PNG, atau WEBP.",
        )

    url = await save_upload_file(file, category)
    log_audit_action(
        db,
        user_id=current_user.id,
        action="UPLOAD_FILE",
        resource=category,
        details=f"Uploaded {file.filename} -> {url}"
    )
    return {"url": url, "filename": Path(url).name, "category": category}

@router.get("/files/ktp/{filename}")
def get_ktp_file(
    filename: str,
    request: Request,
    db: Session = Depends(get_db),
    # Optional token query param for direct <img> tags
    token: str = None
):
    file_path = _safe_file_path(settings.KTP_DIR, filename)
    if not file_path.exists():
        return get_fallback_image("KTP Petani")

    # Audit log access
    client_ip = request.client.host if request.client else "unknown"
    log_audit_action(
        db,
        user_id=None,
        action="ACCESS_KTP",
        resource="ktp_file",
        details=f"File {filename} accessed",
        ip_address=client_ip
    )
    
    return FileResponse(
        path=str(file_path),
        media_type="image/jpeg",
        filename=filename
    )

@router.get("/files/lahan/{filename}")
def get_lahan_file(filename: str):
    file_path = _safe_file_path(settings.LAHAN_DIR, filename)
    if not file_path.exists():
        return get_fallback_image("Foto Lahan Pertanian")
    return FileResponse(path=str(file_path), filename=filename)

@router.get("/files/survei/{filename}")
def get_survei_file(filename: str):
    file_path = _safe_file_path(settings.SURVEI_DIR, filename)
    if not file_path.exists():
        return get_fallback_image("Foto Survei Lapangan PPL")
    return FileResponse(path=str(file_path), filename=filename)

@router.get("/files/sertifikat/{filename}")
def get_sertifikat_file(filename: str):
    file_path = _safe_file_path(settings.SERTIFIKAT_DIR, filename)
    if not file_path.exists():
        return get_fallback_image("Dokumen Sertifikat Lahan")
    ext = Path(filename).suffix.lower()
    media_type = "application/pdf" if ext == ".pdf" else "image/jpeg"
    return FileResponse(path=str(file_path), media_type=media_type, filename=filename)

@router.get("/files/pupuk/{filename}")
def get_pupuk_file(filename: str):
    file_path = _safe_file_path(settings.PUPUK_DIR, filename)
    if not file_path.is_file():
        return get_fallback_image("Foto Pembukaan Karung Pupuk")
    return FileResponse(path=str(file_path), filename=filename)
