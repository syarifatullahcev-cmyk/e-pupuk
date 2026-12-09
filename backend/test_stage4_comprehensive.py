import io
from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.database import Base, get_db
from app.core.security import get_password_hash
from app.main import app
from app.models.models import (
    Application,
    ApplicationStatus,
    AuditLog,
    Commodity,
    Distribution,
    Farmer,
    FarmerGroup,
    Fertilizer,
    FertilizerBatch,
    Land,
    QRScan,
    User,
    UserRole,
)


def _make_png_bytes() -> bytes:
    img = Image.new("RGB", (16, 16), color=(34, 139, 34))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


@pytest.fixture()
def ctx():
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
    Base.metadata.create_all(bind=engine)

    def override_get_db():
        db = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = override_get_db

    db = TestingSessionLocal()
    poktan = FarmerGroup(nama_kelompok="Poktan Makmur", wilayah="Kecamatan Mojosari")
    db.add(poktan)
    db.flush()

    u_petani1 = User(
        username="petani1",
        email="petani1@test.local",
        password_hash=get_password_hash("pass123"),
        role=UserRole.PETANI,
    )
    u_petani2 = User(
        username="petani2",
        email="petani2@test.local",
        password_hash=get_password_hash("pass123"),
        role=UserRole.PETANI,
    )
    u_ppl1 = User(
        username="ppl1",
        email="ppl1@test.local",
        password_hash=get_password_hash("pass123"),
        role=UserRole.PPL,
    )
    u_ppl2 = User(
        username="ppl2",
        email="ppl2@test.local",
        password_hash=get_password_hash("pass123"),
        role=UserRole.PPL,
    )
    db.add_all([u_petani1, u_petani2, u_ppl1, u_ppl2])
    db.flush()

    f1 = Farmer(
        user_id=u_petani1.id,
        nama="Petani Satu",
        nik="3516010101010001",
        kontak="081234567890",
        alamat="Mojosari",
        farmer_group_id=poktan.id,
        foto_ktp_url="/files/ktp/ktp1.png",
    )
    f2 = Farmer(
        user_id=u_petani2.id,
        nama="Petani Dua",
        nik="3516010101010002",
        kontak="081234567891",
        alamat="Trowulan",
        farmer_group_id=poktan.id,
        foto_ktp_url=None,
    )
    db.add_all([f1, f2])
    db.flush()

    komoditas = Commodity(nama_komoditas="Padi", standar_kebutuhan_kg_per_ha=250.0)
    pupuk = Fertilizer(nama_pupuk="Urea", satuan="kg")
    db.add_all([komoditas, pupuk])
    db.flush()

    land1 = Land(
        farmer_id=f1.id,
        lokasi_deskripsi="Sawah 1",
        alamat_lahan="Kebondalem",
        latitude=-7.5264,
        longitude=112.5342,
        luas_m2=5000.0,
        commodity_id=komoditas.id,
        status_kepemilikan="MILIK",
        foto_lahan_url="/files/lahan/lahan1.png",
    )
    land1_no_photo = Land(
        farmer_id=f1.id,
        lokasi_deskripsi="Sawah Tanpa Foto",
        alamat_lahan="Kebondalem",
        latitude=-7.5265,
        longitude=112.5343,
        luas_m2=4000.0,
        commodity_id=komoditas.id,
        status_kepemilikan="MILIK",
        foto_lahan_url=None,
    )
    land2 = Land(
        farmer_id=f2.id,
        lokasi_deskripsi="Sawah 2",
        alamat_lahan="Trowulan",
        latitude=-7.5500,
        longitude=112.4000,
        luas_m2=3000.0,
        commodity_id=komoditas.id,
        status_kepemilikan="GARAP",
        foto_lahan_url="/files/lahan/lahan2.png",
    )
    db.add_all([land1, land1_no_photo, land2])
    db.flush()

    batch = FertilizerBatch(
        fertilizer_id=pupuk.id,
        batch_code="BATCH-001",
        expired_date=(datetime.now(timezone.utc) + timedelta(days=365)).date(),
        stok_kg=1000.0,
    )
    db.add(batch)
    db.commit()

    client = TestClient(app)

    def login(username: str, password: str = "pass123") -> dict:
        r = client.post("/api/auth/login", json={"username": username, "password": password})
        assert r.status_code == 200, r.text
        return {"Authorization": f"Bearer {r.json()['access_token']}"}

    yield {
        "client": client,
        "db": db,
        "SessionLocal": TestingSessionLocal,
        "login": login,
        "f1_id": f1.id,
        "f2_id": f2.id,
        "u_ppl1_id": u_ppl1.id,
        "u_ppl2_id": u_ppl2.id,
        "pupuk_id": pupuk.id,
        "komoditas_id": komoditas.id,
        "land1_id": land1.id,
        "land1_no_photo_id": land1_no_photo.id,
        "land2_id": land2.id,
        "batch_id": batch.id,
    }

    db.close()
    app.dependency_overrides.clear()
    Base.metadata.drop_all(bind=engine)


# 1. Pengajuan Petani dengan data valid
def test_01_petani_application_valid(ctx):
    headers = ctx["login"]("petani1")
    r = ctx["client"].post(
        "/api/applications",
        headers=headers,
        json={
            "land_id": ctx["land1_id"],
            "fertilizer_id": ctx["pupuk_id"],
            "jumlah_diajukan": 100.0,
            "alamat_lahan": "Kebondalem",
        },
    )
    assert r.status_code == 200, r.text
    assert r.json()["status"] == ApplicationStatus.MENUNGGU_VERIFIKASI_BERKAS


# 2. Pengajuan dengan land milik user lain
def test_02_petani_application_other_user_land_rejected(ctx):
    headers = ctx["login"]("petani1")
    r = ctx["client"].post(
        "/api/applications",
        headers=headers,
        json={
            "land_id": ctx["land2_id"],
            "fertilizer_id": ctx["pupuk_id"],
            "jumlah_diajukan": 50.0,
        },
    )
    assert r.status_code in (400, 403, 404), r.text


# 3. Pengajuan tanpa foto KTP
def test_03_petani_application_without_ktp_photo_rejected(ctx):
    headers = ctx["login"]("petani2")
    r = ctx["client"].post(
        "/api/applications",
        headers=headers,
        json={
            "land_id": ctx["land2_id"],
            "fertilizer_id": ctx["pupuk_id"],
            "jumlah_diajukan": 50.0,
        },
    )
    assert r.status_code == 400, r.text


# 4. Pengajuan tanpa foto lahan
def test_04_petani_application_without_land_photo_rejected(ctx):
    headers = ctx["login"]("petani1")
    r = ctx["client"].post(
        "/api/applications",
        headers=headers,
        json={
            "land_id": ctx["land1_no_photo_id"],
            "fertilizer_id": ctx["pupuk_id"],
            "jumlah_diajukan": 50.0,
        },
    )
    assert r.status_code == 400, r.text


# 5. Pengajuan dengan field nullable
def test_05_petani_application_nullable_fields(ctx):
    headers = ctx["login"]("petani1")
    r = ctx["client"].post(
        "/api/applications",
        headers=headers,
        json={
            "land_id": ctx["land1_id"],
            "fertilizer_id": ctx["pupuk_id"],
            "jumlah_diajukan": 75.0,
            "alamat_lahan": None,
            "latitude": None,
            "longitude": None,
        },
    )
    assert r.status_code == 200, r.text


# 6. Riwayat pengajuan dan pembatasan akses berdasarkan role
def test_06_application_history_and_role_restriction(ctx):
    h1 = ctx["login"]("petani1")
    h2 = ctx["login"]("petani2")
    r_create = ctx["client"].post(
        "/api/applications",
        headers=h1,
        json={
            "land_id": ctx["land1_id"],
            "fertilizer_id": ctx["pupuk_id"],
            "jumlah_diajukan": 50.0,
        },
    )
    assert r_create.status_code == 200, r_create.text
    app_id = r_create.json()["id"]

    r_forbidden = ctx["client"].get(f"/api/applications/{app_id}", headers=h2)
    assert r_forbidden.status_code in (403, 404)

    r_ppl_only = ctx["client"].get("/api/ppl/assigned-tasks", headers=h1)
    assert r_ppl_only.status_code == 403


def _create_assigned_application(ctx, ppl_id: int) -> int:
    db = ctx["SessionLocal"]()
    app_obj = Application(
        farmer_id=ctx["f1_id"],
        land_id=ctx["land1_id"],
        fertilizer_id=ctx["pupuk_id"],
        jumlah_diajukan=100.0,
        status=ApplicationStatus.DITUGASKAN_KE_PPL,
        assigned_ppl_id=ppl_id,
    )
    db.add(app_obj)
    db.commit()
    db.refresh(app_obj)
    app_id = app_obj.id
    db.close()
    return app_id


# 7. Start survey hanya oleh PPL yang ditugaskan
def test_07_start_survey_only_assigned_ppl(ctx):
    app_id = _create_assigned_application(ctx, ctx["u_ppl1_id"])
    h_ppl2 = ctx["login"]("ppl2")
    r_other = ctx["client"].post(f"/api/ppl/applications/{app_id}/start-survey", headers=h_ppl2)
    assert r_other.status_code in (403, 404), r_other.text

    h_ppl1 = ctx["login"]("ppl1")
    r_ok = ctx["client"].post(f"/api/ppl/applications/{app_id}/start-survey", headers=h_ppl1)
    assert r_ok.status_code == 200, r_ok.text


# 8. Submit survey dengan polygon valid
def test_08_submit_survey_valid_polygon(ctx):
    app_id = _create_assigned_application(ctx, ctx["u_ppl1_id"])
    h_ppl1 = ctx["login"]("ppl1")
    ctx["client"].post(f"/api/ppl/applications/{app_id}/start-survey", headers=h_ppl1)

    r = ctx["client"].post(
        f"/api/ppl/applications/{app_id}/submit-survey",
        headers=h_ppl1,
        json={
            "kondisi_fisik_lahan": "BAIK",
            "kondisi_tanaman": "SESUAI",
            "luas_lahan_aktual_m2": 5000.0,
            "catatan_ppl": "Sesuai",
            "rekomendasi": "SETUJU",
            "foto_survei_urls": ["/files/survei/s1.png", "/files/survei/s2.png"],
            "polygon_coords": [
                [-7.5260, 112.5340],
                [-7.5260, 112.5345],
                [-7.5268, 112.5345],
                [-7.5268, 112.5340],
            ],
        },
    )
    assert r.status_code == 200, r.text


# 9. Submit survey dengan polygon kurang dari 3 titik
def test_09_submit_survey_polygon_less_than_3_points(ctx):
    app_id = _create_assigned_application(ctx, ctx["u_ppl1_id"])
    h_ppl1 = ctx["login"]("ppl1")
    ctx["client"].post(f"/api/ppl/applications/{app_id}/start-survey", headers=h_ppl1)
    r = ctx["client"].post(
        f"/api/ppl/applications/{app_id}/submit-survey",
        headers=h_ppl1,
        json={
            "kondisi_fisik_lahan": "BAIK",
            "kondisi_tanaman": "SESUAI",
            "luas_lahan_aktual_m2": 5000.0,
            "rekomendasi": "SETUJU",
            "foto_survei_urls": ["/files/survei/s1.png", "/files/survei/s2.png"],
            "polygon_coords": [[-7.5260, 112.5340], [-7.5260, 112.5345]],
        },
    )
    assert r.status_code in (400, 422), r.text


# 10. Submit survey tanpa foto survei
def test_10_submit_survey_without_photo(ctx):
    app_id = _create_assigned_application(ctx, ctx["u_ppl1_id"])
    h_ppl1 = ctx["login"]("ppl1")
    r = ctx["client"].post(
        f"/api/ppl/applications/{app_id}/submit-survey",
        headers=h_ppl1,
        json={
            "kondisi_fisik_lahan": "BAIK",
            "kondisi_tanaman": "SESUAI",
            "luas_lahan_aktual_m2": 5000.0,
            "rekomendasi": "SETUJU",
            "foto_survei_urls": [],
        },
    )
    assert r.status_code in (400, 422), r.text


# 11. Upload foto untuk kategori valid & 13. URL hasil upload dapat diakses
def test_11_and_13_upload_valid_category_and_access_url(ctx):
    headers = ctx["login"]("petani1")
    png_bytes = _make_png_bytes()
    r = ctx["client"].post(
        "/api/files/upload",
        headers=headers,
        data={"category": "ktp"},
        files={"file": ("test_ktp.png", png_bytes, "image/png")},
    )
    assert r.status_code == 200, r.text
    url_path = r.json()["url"]
    assert url_path.startswith("/files/ktp/")

    r_get = ctx["client"].get(url_path)
    assert r_get.status_code == 200, r_get.text


# 12. Upload tipe file yang tidak valid
def test_12_upload_invalid_file_type_rejected(ctx):
    headers = ctx["login"]("petani1")
    r = ctx["client"].post(
        "/api/files/upload",
        headers=headers,
        data={"category": "ktp"},
        files={"file": ("evil.exe", b"MZ9000", "application/octet-stream")},
    )
    assert r.status_code == 400, r.text


def _create_distribution(ctx, qr_token: str, status: str, expired_days: int = 7) -> int:
    db = ctx["SessionLocal"]()
    batch_id = ctx["batch_id"]
    if expired_days < 0:
        exp_batch = FertilizerBatch(
            fertilizer_id=ctx["pupuk_id"],
            batch_code=f"BATCH-EXP-{qr_token}",
            expired_date=(datetime.now(timezone.utc) + timedelta(days=expired_days)).date(),
            stok_kg=100.0,
        )
        db.add(exp_batch)
        db.flush()
        batch_id = exp_batch.id

    app_obj = Application(
        farmer_id=ctx["f1_id"],
        land_id=ctx["land1_id"],
        fertilizer_id=ctx["pupuk_id"],
        jumlah_diajukan=50.0,
        status=ApplicationStatus.DIJADWALKAN_DISTRIBUSI,
    )
    db.add(app_obj)
    db.flush()

    dist = Distribution(
        application_id=app_obj.id,
        batch_id=batch_id,
        qr_code_hash=qr_token,
        jumlah_disalurkan=50.0,
        status_penyaluran=status,
    )
    db.add(dist)
    db.commit()
    db.refresh(dist)
    dist_id = dist.id
    db.close()
    return dist_id


# 14. QR valid & 19. Riwayat QR scan
def test_14_and_19_qr_valid_and_scan_history(ctx):
    _create_distribution(ctx, "QR-VALID-001", "MENUNGGU_PENGAMBILAN", expired_days=7)
    headers = ctx["login"]("petani1")
    up = ctx["client"].post(
        "/api/files/upload",
        headers=headers,
        data={"category": "pupuk"},
        files={"file": ("pupuk.png", _make_png_bytes(), "image/png")},
    )
    assert up.status_code == 200, up.text
    foto_url = up.json()["url"]

    r = ctx["client"].post(
        "/api/distributions/scan-qr",
        headers=headers,
        json={
            "qr_token": "QR-VALID-001",
            "latitude": -7.5264,
            "longitude": 112.5342,
            "foto_pupuk_url": foto_url,
        },
    )
    assert r.status_code == 200, r.text

    r_hist = ctx["client"].get("/api/distributions/scans/my", headers=headers)
    assert r_hist.status_code == 200, r_hist.text
    assert len(r_hist.json()) >= 1


# 15. QR tidak valid
def test_15_qr_invalid(ctx):
    headers = ctx["login"]("petani1")
    up = ctx["client"].post(
        "/api/files/upload",
        headers=headers,
        data={"category": "pupuk"},
        files={"file": ("pupuk2.png", _make_png_bytes(), "image/png")},
    )
    assert up.status_code == 200, up.text
    foto_url = up.json()["url"]

    r = ctx["client"].post(
        "/api/distributions/scan-qr",
        headers=headers,
        json={
            "qr_token": "QR-TIDAK-ADA",
            "latitude": -7.5264,
            "longitude": 112.5342,
            "foto_pupuk_url": foto_url,
        },
    )
    assert r.status_code == 200, r.text
    assert r.json()["success"] is False
    assert r.json()["status"] == "INVALID"


# 16. QR sudah diklaim
def test_16_qr_already_claimed(ctx):
    _create_distribution(ctx, "QR-CLAIMED-001", "SELESAI", expired_days=7)
    headers = ctx["login"]("petani1")
    r = ctx["client"].post(
        "/api/distributions/scan-qr",
        headers=headers,
        json={
            "qr_token": "QR-CLAIMED-001",
            "latitude": -7.5264,
            "longitude": 112.5342,
            "foto_pupuk_url": "/files/pupuk/p1.png",
        },
    )
    assert r.status_code == 400, r.text


# 17. QR expired
def test_17_qr_expired(ctx):
    _create_distribution(ctx, "QR-EXPIRED-001", "MENUNGGU_PENGAMBILAN", expired_days=-2)
    headers = ctx["login"]("petani1")
    r = ctx["client"].post(
        "/api/distributions/scan-qr",
        headers=headers,
        json={
            "qr_token": "QR-EXPIRED-001",
            "latitude": -7.5264,
            "longitude": 112.5342,
            "foto_pupuk_url": "/files/pupuk/p1.png",
        },
    )
    assert r.status_code == 400, r.text


# 18. QR dengan lokasi di luar lahan
def test_18_qr_outside_land_location(ctx):
    _create_distribution(ctx, "QR-FAR-001", "MENUNGGU_PENGAMBILAN", expired_days=7)
    headers = ctx["login"]("petani1")
    r = ctx["client"].post(
        "/api/distributions/scan-qr",
        headers=headers,
        json={
            "qr_token": "QR-FAR-001",
            "latitude": -6.2000,
            "longitude": 106.8000,
            "foto_pupuk_url": "/files/pupuk/p1.png",
        },
    )
    assert r.status_code == 400, r.text


# Admin soft-cancel: preserve application and distribution rows with audit trail.
def test_admin_soft_cancels_application_and_pending_distributions(ctx):
    admin = User(
        username="admin_cancel",
        email="admin_cancel@test.local",
        password_hash=get_password_hash("pass123"),
        role=UserRole.ADMIN,
    )
    ctx["db"].add(admin)
    ctx["db"].flush()
    application = Application(
        farmer_id=ctx["f1_id"],
        land_id=ctx["land1_id"],
        fertilizer_id=ctx["pupuk_id"],
        jumlah_diajukan=100,
        jumlah_disetujui=100,
        status=ApplicationStatus.DIJADWALKAN_DISTRIBUSI,
    )
    ctx["db"].add(application)
    ctx["db"].flush()
    distribution = Distribution(
        application_id=application.id,
        jumlah_disalurkan=100,
        status_penyaluran="MENUNGGU_PENGAMBILAN",
        qr_code_hash="CANCEL-APP-001",
    )
    ctx["db"].add(distribution)
    ctx["db"].commit()

    response = ctx["client"].post(
        f"/api/admin/applications/{application.id}/cancel",
        headers=ctx["login"]("admin_cancel"),
        json={"reason": "Data uji orphan dikonfirmasi tidak berlaku"},
    )

    assert response.status_code == 200, response.text
    ctx["db"].refresh(application)
    ctx["db"].refresh(distribution)
    assert application.status == ApplicationStatus.DITOLAK_BERKAS
    assert application.land_id == ctx["land1_id"]
    assert distribution.status_penyaluran == "BATAL"
    assert ctx["db"].query(Distribution).filter_by(id=distribution.id).count() == 1
    audit = ctx["db"].query(AuditLog).filter_by(
        resource="applications", resource_id=application.id,
        action="ADMIN_CANCEL_APPLICATION",
    ).one()
    assert "Data uji orphan" in audit.details


def _seed_admin_user(ctx, username: str = "admin_cancel2"):
    admin = User(
        username=username,
        email=f"{username}@test.local",
        password_hash=get_password_hash("pass123"),
        role=UserRole.ADMIN,
    )
    ctx["db"].add(admin)
    ctx["db"].commit()
    return admin


def test_admin_cancel_non_admin_forbidden(ctx):
    app_id = _create_assigned_application(ctx, ctx["u_ppl1_id"])
    for uname in ("petani1", "ppl1"):
        r = ctx["client"].post(
            f"/api/admin/applications/{app_id}/cancel",
            headers=ctx["login"](uname),
            json={"reason": "Coba akses non-admin"},
        )
        assert r.status_code == 403, r.text


def test_admin_cancel_empty_reason_rejected(ctx):
    _seed_admin_user(ctx, "admin_empty_reason")
    app_id = _create_assigned_application(ctx, ctx["u_ppl1_id"])
    r = ctx["client"].post(
        f"/api/admin/applications/{app_id}/cancel",
        headers=ctx["login"]("admin_empty_reason"),
        json={"reason": "   "},
    )
    assert r.status_code in (400, 422), r.text


def test_admin_cancel_not_found(ctx):
    _seed_admin_user(ctx, "admin_not_found")
    r = ctx["client"].post(
        "/api/admin/applications/99999/cancel",
        headers=ctx["login"]("admin_not_found"),
        json={"reason": "Tidak ditemukan"},
    )
    assert r.status_code == 404, r.text


def test_admin_cancel_terminal_status_rejected(ctx):
    _seed_admin_user(ctx, "admin_terminal")
    for terminal_status in (
        ApplicationStatus.TERSALURKAN,
        ApplicationStatus.DITOLAK_BERKAS,
        ApplicationStatus.DITOLAK_LAPANGAN,
    ):
        app_obj = Application(
            farmer_id=ctx["f1_id"],
            land_id=ctx["land1_id"],
            fertilizer_id=ctx["pupuk_id"],
            jumlah_diajukan=50,
            status=terminal_status,
        )
        ctx["db"].add(app_obj)
        ctx["db"].commit()
        r = ctx["client"].post(
            f"/api/admin/applications/{app_obj.id}/cancel",
            headers=ctx["login"]("admin_terminal"),
            json={"reason": "Coba batalkan status terminal"},
        )
        assert r.status_code == 400, r.text


def test_admin_cancel_completed_or_scanned_distribution_rejected(ctx):
    _seed_admin_user(ctx, "admin_dist_guard")
    headers = ctx["login"]("admin_dist_guard")

    # Kasus 1: Distribusi sudah SELESAI
    app_done = Application(
        farmer_id=ctx["f1_id"],
        land_id=ctx["land1_id"],
        fertilizer_id=ctx["pupuk_id"],
        jumlah_diajukan=50,
        status=ApplicationStatus.DIJADWALKAN_DISTRIBUSI,
    )
    ctx["db"].add(app_done)
    ctx["db"].flush()
    dist_done = Distribution(
        application_id=app_done.id,
        jumlah_disalurkan=50,
        status_penyaluran="SELESAI",
        qr_code_hash="DONE-001",
    )
    ctx["db"].add(dist_done)
    ctx["db"].commit()
    r1 = ctx["client"].post(
        f"/api/admin/applications/{app_done.id}/cancel",
        headers=headers,
        json={"reason": "Sudah selesai"},
    )
    assert r1.status_code == 400, r1.text

    # Kasus 2: Distribusi punya QRScan
    app_scanned = Application(
        farmer_id=ctx["f1_id"],
        land_id=ctx["land1_id"],
        fertilizer_id=ctx["pupuk_id"],
        jumlah_diajukan=50,
        status=ApplicationStatus.DIJADWALKAN_DISTRIBUSI,
    )
    ctx["db"].add(app_scanned)
    ctx["db"].flush()
    dist_scanned = Distribution(
        application_id=app_scanned.id,
        jumlah_disalurkan=50,
        status_penyaluran="MENUNGGU_PENGAMBILAN",
        qr_code_hash="SCANNED-001",
    )
    ctx["db"].add(dist_scanned)
    ctx["db"].flush()
    scan = QRScan(
        distribution_id=dist_scanned.id,
        scanner_user_id=ctx["u_ppl1_id"],
        latitude=-7.5264,
        longitude=112.5342,
        validation_status="VALID",
    )
    ctx["db"].add(scan)
    ctx["db"].commit()
    r2 = ctx["client"].post(
        f"/api/admin/applications/{app_scanned.id}/cancel",
        headers=headers,
        json={"reason": "Sudah pernah di-scan"},
    )
    assert r2.status_code == 400, r2.text


def test_uploaded_file_persists_in_db_after_disk_eviction(ctx):
    from pathlib import Path
    from app.core.config import settings

    headers = ctx["login"]("petani1")
    png_bytes = _make_png_bytes()
    up = ctx["client"].post(
        "/api/files/upload",
        headers=headers,
        data={"category": "sertifikat"},
        files={"file": ("sertifikat_asli.png", png_bytes, "image/png")},
    )
    assert up.status_code == 200, up.text
    url_path = up.json()["url"]
    filename = Path(url_path).name

    # Simulasi serverless cold-start: file di disk /tmp terhapus
    disk_file = settings.SERTIFIKAT_DIR / filename
    if disk_file.exists():
        disk_file.unlink()

    res = ctx["client"].get(url_path)
    assert res.status_code == 200
    assert res.content == png_bytes


# 20. Response nested relation dengan field nullable
def test_20_nested_relation_nullable_fields(ctx):
    headers = ctx["login"]("petani1")
    r_apps = ctx["client"].get("/api/applications", headers=headers)
    assert r_apps.status_code == 200, r_apps.text
    r_lands = ctx["client"].get("/api/lands", headers=headers)
    assert r_lands.status_code == 200, r_lands.text
    r_me = ctx["client"].get("/api/farmers/me", headers=headers)
    assert r_me.status_code == 200, r_me.text
