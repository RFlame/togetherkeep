#!/usr/bin/env python3
"""Small standard-library client for the internal beta distribution API."""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
import uuid
from typing import List, Optional, Set, Tuple


MAX_ARTIFACT_SIZE = 500 * 1024 * 1024
MAX_RESPONSE_SIZE = 1024 * 1024
SUPPORTED_PLATFORMS = ("android", "ios", "harmony")
SEMVER = re.compile(
    r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)"
    r"(?:-((?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)"
    r"(?:\.(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*))*))?"
    r"(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$"
)


class BetaError(RuntimeError):
    """An error that is safe to show in CI logs."""


def _environment(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise BetaError(f"Required environment variable {name} is missing.")
    return value


def _service_url() -> str:
    value = _environment("BETA_SERVICE_URL").rstrip("/")
    parsed = urllib.parse.urlsplit(value)
    local = parsed.hostname in {"127.0.0.1", "localhost", "::1"}
    if (
        not parsed.hostname
        or parsed.username
        or parsed.password
        or parsed.query
        or parsed.fragment
        or (parsed.scheme != "https" and not (parsed.scheme == "http" and local))
    ):
        raise BetaError("BETA_SERVICE_URL must be an HTTPS service base URL without credentials, query, or fragment.")
    return value


def _token() -> str:
    return _environment("BETA_CI_TOKEN")


def _redact(message: str) -> str:
    token = os.environ.get("BETA_CI_TOKEN", "")
    if token:
        message = message.replace(token, "[redacted]")
    return message[:2000]


def _response_body(response: object) -> bytes:
    body = response.read(MAX_RESPONSE_SIZE + 1)
    if len(body) > MAX_RESPONSE_SIZE:
        raise BetaError("The beta service response was too large.")
    return body


def _open(request: urllib.request.Request, operation: str, expect_json: bool) -> Optional[dict]:
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            status = response.getcode()
            body = _response_body(response)
    except urllib.error.HTTPError as error:
        error.close()
        raise BetaError(f"{operation} failed with HTTP {error.code}.") from None
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        raise BetaError(f"{operation} could not connect to the remote service.") from None

    if status != 200:
        raise BetaError(f"{operation} returned unexpected HTTP {status}.")
    if not expect_json:
        return None
    try:
        value = json.loads(body)
    except (UnicodeDecodeError, json.JSONDecodeError):
        raise BetaError(f"{operation} returned invalid JSON.") from None
    if not isinstance(value, dict):
        raise BetaError(f"{operation} returned an unexpected JSON value.")
    return value


def _api(path: str, payload: dict, operation: str, expect_json: bool = True) -> Optional[dict]:
    body = json.dumps(payload, separators=(",", ":"), ensure_ascii=True).encode("utf-8")
    request = urllib.request.Request(
        _service_url() + path,
        data=body,
        method="POST",
        headers={
            "Authorization": f"Bearer {_token()}",
            "Accept": "application/json",
            "Content-Type": "application/json",
            "Content-Length": str(len(body)),
            "User-Agent": "togetherkeep-beta-ci/1",
        },
    )
    return _open(request, operation, expect_json)


def _artifact_path(artifact_id: str, suffix: str) -> str:
    if not artifact_id or not re.fullmatch(r"[A-Za-z0-9._-]+", artifact_id):
        raise BetaError("Artifact id is empty or contains unsupported characters.")
    return f"/internal-releases/ci/artifacts/{urllib.parse.quote(artifact_id, safe='')}/{suffix}"


def _validate_upload_id(value: object) -> str:
    if not isinstance(value, str):
        raise BetaError("Upload initialization did not return an uploadId UUID.")
    try:
        parsed = uuid.UUID(value)
    except ValueError:
        raise BetaError("Upload initialization returned an invalid uploadId UUID.") from None
    if str(parsed) != value.lower():
        raise BetaError("Upload initialization returned a non-canonical uploadId UUID.")
    return value


def _parse_platforms(value: str) -> List[str]:
    platforms: List[str] = []
    for item in value.split(","):
        platform = item.strip()
        if platform not in SUPPORTED_PLATFORMS:
            raise BetaError(f"Unsupported or empty platform: {platform!r}.")
        if platform not in platforms:
            platforms.append(platform)
    if not platforms:
        raise BetaError("At least one platform is required.")
    return platforms


def create_release(args: argparse.Namespace) -> str:
    if not SEMVER.fullmatch(args.version):
        raise BetaError("Version must be a strict semantic version without a leading 'v'.")
    if not args.run_id or not args.commit:
        raise BetaError("Run id and commit are required.")
    platforms = _parse_platforms(args.platforms)
    result = _api(
        "/internal-releases/ci/releases",
        {
            "runId": args.run_id,
            "version": args.version,
            "buildNumber": args.build_number,
            "commit": args.commit,
            "platforms": platforms,
        },
        "Release creation",
    )
    assert result is not None
    release_id = result.get("releaseId")
    artifacts = result.get("artifacts")
    if not isinstance(release_id, str) or not release_id.strip():
        raise BetaError("Release creation did not return a releaseId.")
    if not isinstance(artifacts, list):
        raise BetaError("Release creation did not return an artifacts list.")

    seen: Set[str] = set()
    for artifact in artifacts:
        if not isinstance(artifact, dict):
            raise BetaError("Release creation returned an invalid artifact.")
        artifact_id = artifact.get("id")
        platform = artifact.get("platform")
        status = artifact.get("status")
        if (
            not isinstance(artifact_id, str)
            or not re.fullmatch(r"[A-Za-z0-9._-]+", artifact_id)
            or platform not in SUPPORTED_PLATFORMS
            or not isinstance(status, str)
            or not status
            or platform in seen
        ):
            raise BetaError("Release creation returned an invalid or duplicate artifact.")
        seen.add(platform)
    missing = set(platforms) - seen
    if missing:
        raise BetaError(f"Release creation omitted artifacts for: {', '.join(sorted(missing))}.")

    output = json.dumps(result, separators=(",", ":"), ensure_ascii=True) + "\n"
    if args.output:
        destination = Path(args.output).expanduser().resolve()
        if not destination.parent.is_dir():
            raise BetaError("The metadata output directory does not exist.")
        temporary = None
        try:
            with tempfile.NamedTemporaryFile(
                mode="w", encoding="utf-8", dir=destination.parent, prefix=".beta-release-", delete=False
            ) as handle:
                temporary = Path(handle.name)
                handle.write(output)
            os.chmod(temporary, 0o600)
            temporary.replace(destination)
        except OSError:
            if temporary is not None:
                temporary.unlink(missing_ok=True)
            raise BetaError("Could not write the release metadata output file.") from None
    return release_id


def _file_details(filename: str) -> Tuple[Path, int, int]:
    path = Path(filename).expanduser()
    try:
        path = path.resolve(strict=True)
        info = path.stat()
    except OSError:
        raise BetaError("Artifact path does not exist or cannot be read.") from None
    if not stat.S_ISREG(info.st_mode):
        raise BetaError("Artifact path is not a regular file.")
    if info.st_size <= 0:
        raise BetaError("Artifact file is empty.")
    if info.st_size > MAX_ARTIFACT_SIZE:
        raise BetaError("Artifact file exceeds the 500 MiB service limit.")
    return path, info.st_size, info.st_mtime_ns


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    try:
        with path.open("rb") as handle:
            for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                digest.update(chunk)
    except OSError:
        raise BetaError("Artifact file could not be read for SHA-256.") from None
    return digest.hexdigest()


def _put(upload_url: str, content_type: str, path: Path, size: int, checksum_sha256: str) -> None:
    parsed = urllib.parse.urlsplit(upload_url)
    if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password:
        raise BetaError("The upload URL must be an HTTPS S3 presigned URL without user information.")
    try:
        with path.open("rb") as handle:
            request = urllib.request.Request(
                upload_url,
                data=handle,
                method="PUT",
                headers={"Content-Type": content_type, "Content-Length": str(size),
                         "x-amz-checksum-sha256": checksum_sha256},
            )
            _open(request, "Artifact PUT", expect_json=False)
    except OSError:
        raise BetaError("Artifact file could not be opened for upload.") from None


def _best_effort_fail(artifact_id: str, message: str, upload_id: Optional[str] = None) -> None:
    try:
        fail_artifact(artifact_id, message, upload_id)
    except BetaError as error:
        print(f"Warning: could not mark artifact failed: {_redact(str(error))}", file=sys.stderr)


def fail_artifact(artifact_id: str, message: str, upload_id: Optional[str] = None) -> None:
    clean_message = _redact(message.strip()) or "CI artifact processing failed."
    payload = {"message": clean_message}
    if upload_id is not None:
        payload["uploadId"] = _validate_upload_id(upload_id)
    _api(_artifact_path(artifact_id, "fail"), payload, "Artifact failure reporting", False)


def upload_artifact(args: argparse.Namespace) -> None:
    artifact_id = args.artifact_id
    upload_id = None
    try:
        path, size, modified = _file_details(args.file)
        digest = _sha256(path)
        upload = _api(
            _artifact_path(artifact_id, "upload"),
            {"size": size, "sha256": digest},
            "Upload initialization",
        )
        assert upload is not None
        upload_id = _validate_upload_id(upload.get("uploadId"))
        upload_url = upload.get("uploadUrl")
        content_type = upload.get("contentType")
        expires_at = upload.get("expiresAt")
        checksum_sha256 = upload.get("checksumSHA256")
        expected_checksum = base64.b64encode(bytes.fromhex(digest)).decode("ascii")
        if (
            not isinstance(upload_url, str)
            or not upload_url
            or not isinstance(content_type, str)
            or not content_type.strip()
            or "\r" in content_type
            or "\n" in content_type
            or checksum_sha256 != expected_checksum
            or not isinstance(expires_at, (str, int))
            or isinstance(expires_at, bool)
            or not expires_at
        ):
            raise BetaError("Upload initialization returned incomplete upload instructions.")
        _put(upload_url, content_type, path, size, checksum_sha256)
        if path.stat().st_size != size or path.stat().st_mtime_ns != modified:
            raise BetaError("Artifact file changed while it was being uploaded.")
        _api(
            _artifact_path(artifact_id, "complete"),
            {"uploadId": upload_id, "size": size, "sha256": digest},
            "Artifact completion",
            False,
        )
    except (BetaError, OSError) as error:
        if not isinstance(error, BetaError):
            error = BetaError("Artifact file changed or became unreadable during upload.")
        _best_effort_fail(artifact_id, "Artifact hashing, upload, or completion failed in CI.", upload_id)
        raise error


def delete_release(args: argparse.Namespace) -> None:
    if not args.release_id.strip():
        raise BetaError("Release id is required.")
    payload = {"releaseId": args.release_id}
    if args.platform:
        if args.platform not in SUPPORTED_PLATFORMS:
            raise BetaError("Unsupported delete platform.")
        payload["platform"] = args.platform
    _api("/internal-releases/ci/delete", payload, "Release deletion", False)


def _positive_integer(value: str) -> int:
    try:
        number = int(value, 10)
    except ValueError:
        raise argparse.ArgumentTypeError("must be an integer") from None
    if number <= 0:
        raise argparse.ArgumentTypeError("must be positive")
    return number


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)

    create = commands.add_parser("create", help="Create or resume an internal release.")
    create.add_argument("--run-id", required=True)
    create.add_argument("--version", required=True)
    create.add_argument("--build-number", required=True, type=_positive_integer)
    create.add_argument("--commit", required=True)
    create.add_argument("--platforms", required=True)
    create.add_argument("--output", help="Write the returned release metadata to this file.")
    create.set_defaults(handler=create_release)

    upload = commands.add_parser("upload", help="Upload and complete one artifact.")
    upload.add_argument("--artifact-id", required=True)
    upload.add_argument("--file", required=True)
    upload.set_defaults(handler=upload_artifact)

    fail = commands.add_parser("fail", help="Best-effort artifact failure notification.")
    fail.add_argument("--artifact-id", required=True)
    fail.add_argument("--message", required=True)
    fail.add_argument("--upload-id", help="Associate the failure with a previously issued upload attempt.")
    fail.set_defaults(handler=lambda args: fail_artifact(args.artifact_id, args.message, args.upload_id))

    delete = commands.add_parser("delete", help="Delete a release or one platform.")
    delete.add_argument("--release-id", required=True)
    delete.add_argument("--platform", choices=SUPPORTED_PLATFORMS)
    delete.set_defaults(handler=delete_release)
    return parser


def main() -> int:
    args = build_parser().parse_args()
    try:
        result = args.handler(args)
        if args.command == "create" and not args.output:
            print(result)
        elif args.command == "create":
            print(f"Created or resumed internal release {result}.")
        elif args.command == "upload":
            print("Artifact upload completed.")
        elif args.command == "delete":
            print("Delete request completed.")
        return 0
    except BetaError as error:
        print(f"beta_client: {_redact(str(error))}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
