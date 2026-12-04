"""Demo API for the SLSA pipeline project.

A deliberately small Flask service: the point of the project is the pipeline
that builds, scans, signs and attests this image, not the app itself. It keeps
an in-memory list of notes so there is something to call in the live demo.
"""

from __future__ import annotations

import os
import threading
from itertools import count

from flask import Flask, abort, jsonify, request

MAX_NOTES = 1000
MAX_TEXT_LEN = 500


def create_app() -> Flask:
    app = Flask(__name__)
    app.config["MAX_CONTENT_LENGTH"] = 16 * 1024  # reject oversized bodies early

    notes: dict[int, dict] = {}
    next_id = count(1)
    lock = threading.Lock()

    @app.after_request
    def security_headers(resp):
        resp.headers["X-Content-Type-Options"] = "nosniff"
        resp.headers["X-Frame-Options"] = "DENY"
        resp.headers["Content-Security-Policy"] = "default-src 'none'; frame-ancestors 'none'"
        resp.headers["Referrer-Policy"] = "no-referrer"
        resp.headers["Cache-Control"] = "no-store"
        return resp

    @app.errorhandler(400)
    @app.errorhandler(404)
    @app.errorhandler(405)
    @app.errorhandler(409)
    @app.errorhandler(413)
    @app.errorhandler(415)
    def json_error(err):
        return jsonify(error=err.name, detail=err.description), err.code

    @app.get("/")
    def index():
        return jsonify(
            service="slsa-demo-api",
            endpoints=["/healthz", "/version", "/api/notes"],
        )

    @app.get("/healthz")
    def healthz():
        return jsonify(status="ok")

    @app.get("/version")
    def version():
        # Baked in at build time by the Dockerfile (build arg GIT_SHA). Lets the
        # demo show that the running image matches the commit in its provenance.
        return jsonify(
            version=os.environ.get("APP_VERSION", "dev"),
            git_sha=os.environ.get("APP_GIT_SHA", "unknown"),
        )

    @app.get("/api/notes")
    def list_notes():
        with lock:
            return jsonify(notes=list(notes.values()))

    @app.get("/api/notes/<int:note_id>")
    def get_note(note_id: int):
        with lock:
            note = notes.get(note_id)
        if note is None:
            abort(404, description=f"note {note_id} not found")
        return jsonify(note)

    @app.post("/api/notes")
    def create_note():
        if not request.is_json:
            abort(415, description="expected application/json")
        body = request.get_json(silent=True)
        if not isinstance(body, dict):
            abort(400, description="body must be a JSON object")
        text = body.get("text")
        if not isinstance(text, str) or not text.strip():
            abort(400, description="'text' must be a non-empty string")
        if len(text) > MAX_TEXT_LEN:
            abort(400, description=f"'text' must be at most {MAX_TEXT_LEN} characters")

        with lock:
            if len(notes) >= MAX_NOTES:
                abort(409, description="note store is full")
            note = {"id": next(next_id), "text": text.strip()}
            notes[note["id"]] = note
        return jsonify(note), 201

    @app.delete("/api/notes/<int:note_id>")
    def delete_note(note_id: int):
        with lock:
            if notes.pop(note_id, None) is None:
                abort(404, description=f"note {note_id} not found")
        return "", 204

    return app


app = create_app()
