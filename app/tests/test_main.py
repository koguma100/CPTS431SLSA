import pytest

from main import MAX_TEXT_LEN, create_app


@pytest.fixture
def client():
    return create_app().test_client()


def test_healthz(client):
    resp = client.get("/healthz")
    assert resp.status_code == 200
    assert resp.get_json() == {"status": "ok"}


def test_security_headers(client):
    resp = client.get("/")
    assert resp.headers["X-Content-Type-Options"] == "nosniff"
    assert resp.headers["X-Frame-Options"] == "DENY"


def test_version_reads_env(client, monkeypatch):
    monkeypatch.setenv("APP_GIT_SHA", "abc123")
    assert client.get("/version").get_json()["git_sha"] == "abc123"


def test_note_lifecycle(client):
    created = client.post("/api/notes", json={"text": "  hello  "})
    assert created.status_code == 201
    note = created.get_json()
    assert note == {"id": 1, "text": "hello"}

    assert client.get(f"/api/notes/{note['id']}").get_json() == note
    assert client.get("/api/notes").get_json() == {"notes": [note]}

    assert client.delete(f"/api/notes/{note['id']}").status_code == 204
    assert client.get(f"/api/notes/{note['id']}").status_code == 404


@pytest.mark.parametrize(
    "payload",
    [{}, {"text": ""}, {"text": "   "}, {"text": 42}, ["text"], {"text": "x" * (MAX_TEXT_LEN + 1)}],
)
def test_create_rejects_bad_input(client, payload):
    resp = client.post("/api/notes", json=payload)
    assert resp.status_code == 400
    assert "error" in resp.get_json()


def test_create_requires_json(client):
    resp = client.post("/api/notes", data="text=hi")
    assert resp.status_code == 415


def test_oversized_body_rejected(client):
    resp = client.post("/api/notes", data="x" * 20_000, content_type="application/json")
    assert resp.status_code == 413


def test_store_full(monkeypatch):
    monkeypatch.setattr("main.MAX_NOTES", 1)
    full_client = create_app().test_client()
    assert full_client.post("/api/notes", json={"text": "a"}).status_code == 201
    resp = full_client.post("/api/notes", json={"text": "b"})
    assert resp.status_code == 409
