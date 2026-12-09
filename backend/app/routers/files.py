from io import BytesIO
from pathlib import Path
from PIL import Image, ImageDraw
from fastapi import APIRouter, Depends, HTTPException, status, UploadFile, File, Form, Request
from fastapi.responses import FileResponse, Response
from sqlalchemy.orm import Session
from app.core.database import get_db
from app.core.config import settings
from app.core.dependencies import get_current_user, log_audit_action
from app.services.file_storage import save_upload_file, ensure_uploaded_files_table
from app.models.models import User, UploadedFile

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

    url = await save_upload_file(file, category, db=db)
    log_audit_action(
        db,
        user_id=current_user.id,
        action="UPLOAD_FILE",
        resource=category,
        details=f"Uploaded {file.filename} -> {url}"
    )
    return {"url": url, "filename": Path(url).name, "category": category}


def _serve_uploaded_file(category: str, directory: Path, filename: str, fallback_label: str, db: Session):
    file_path = _safe_file_path(directory, filename)
    ext = Path(filename).suffix.lower()
    default_media_type = "application/pdf" if ext == ".pdf" else "image/jpeg"
    if file_path.is_file():
        return FileResponse(path=str(file_path), media_type=default_media_type, filename=filename)

    ensure_uploaded_files_table(db)
    stored = (
        db.query(UploadedFile)
        .filter(UploadedFile.category == category, UploadedFile.filename == filename)
        .first()
    )
    if stored:
        return Response(content=stored.data, media_type=stored.content_type or default_media_type)

    return get_fallback_image(fallback_label)


@router.get("/files/ktp/{filename}")
def get_ktp_file(
    filename: str,
    request: Request,
    db: Session = Depends(get_db),
    # Optional token query param for direct <img> tags
    token: str = None
):
    response = _serve_uploaded_file("ktp", settings.KTP_DIR, filename, "KTP Petani", db)
    if isinstance(response, FileResponse) or response.media_type != "image/jpeg" or len(response.body) > 0:
        client_ip = request.client.host if request.client else "unknown"
        log_audit_action(
            db,
            user_id=None,
            action="ACCESS_KTP",
            resource="ktp_file",
            details=f"File {filename} accessed",
            ip_address=client_ip
        )
    return response


@router.get("/files/lahan/{filename}")
def get_lahan_file(filename: str, db: Session = Depends(get_db)):
    return _serve_uploaded_file("lahan", settings.LAHAN_DIR, filename, "Foto Lahan Pertanian", db)


@router.get("/files/survei/{filename}")
def get_survei_file(filename: str, db: Session = Depends(get_db)):
    return _serve_uploaded_file("survei", settings.SURVEI_DIR, filename, "Foto Survei Lapangan PPL", db)


@router.get("/files/sertifikat/{filename}")
def get_sertifikat_file(filename: str, db: Session = Depends(get_db)):
    return _serve_uploaded_file("sertifikat", settings.SERTIFIKAT_DIR, filename, "Dokumen Sertifikat Lahan", db)


@router.get("/files/pupuk/{filename}")
def get_pupuk_file(filename: str, db: Session = Depends(get_db)):
    return _serve_uploaded_file("pupuk", settings.PUPUK_DIR, filename, "Foto Pembukaan Karung Pupuk", db)
