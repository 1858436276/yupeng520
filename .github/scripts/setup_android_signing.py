#!/usr/bin/env python3

import base64
import json
import os
import secrets
import subprocess
import sys
import tempfile
from pathlib import Path

from nacl.public import PublicKey, SealedBox


SECRET_NAME = "ANDROID_SIGNING_BUNDLE"
KEY_ALIAS = "release"


def github_request(url, token, method="GET", body=None):
    data = None if body is None else json.dumps(body).encode("utf-8")

    request = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {token}",
            "X-GitHub-Api-Version": "2022-11-28",
            "Content-Type": "application/json",
        },
    )

    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            content = response.read()
            return json.loads(content) if content else {}
    except urllib.error.HTTPError as error:
        raise RuntimeError(
            f"GitHub API request failed: HTTP {error.code}"
        ) from None


def write_key_properties(bundle, keystore_path):
    required_fields = (
        "store_password",
        "key_password",
        "key_alias",
    )

    for field in required_fields:
        if not isinstance(bundle.get(field), str) or not bundle[field]:
            raise RuntimeError(
                "ANDROID_SIGNING_BUNDLE is incomplete. "
                "Delete this secret to regenerate the signing key."
            )

    Path("android/key.properties").write_text(
        "storePassword={store_password}\n"
        "keyPassword={key_password}\n"
        "keyAlias={key_alias}\n"
        "storeFile={store_file}\n".format(
            store_password=bundle["store_password"],
            key_password=bundle["key_password"],
            key_alias=bundle["key_alias"],
            store_file=str(keystore_path),
        ),
        encoding="utf-8",
    )


def create_signing_bundle():
    store_password = secrets.token_urlsafe(32)
    key_password = secrets.token_urlsafe(32)

    with tempfile.TemporaryDirectory(prefix="android-signing-") as temp_dir:
        keystore_path = Path(temp_dir) / "release.keystore"

        subprocess.run(
            [
                "keytool",
                "-genkeypair",
                "-v",
                "-keystore",
                str(keystore_path),
                "-alias",
                KEY_ALIAS,
                "-keyalg",
                "RSA",
                "-keysize",
                "2048",
                "-validity",
                "10000",
                "-storepass",
                store_password,
                "-keypass",
                key_password,
                "-dname",
                "CN=Cloudreve4, OU=Dev, O=Dev, L=Shenzhen, ST=Guangdong, C=CN",
            ],
            check=True,
            stdout=subprocess.DEVNULL,
        )

        bundle = {
            "keystore_base64": base64.b64encode(
                keystore_path.read_bytes()
            ).decode("ascii"),
            "store_password": store_password,
            "key_password": key_password,
            "key_alias": KEY_ALIAS,
        }

    return bundle


def save_signing_bundle(bundle, token, repository, api_url):
    if not token:
        raise RuntimeError(
            "ANDROID_SIGNING_BUNDLE is missing and KEYSTORE_SECRET_TOKEN "
            "is not configured."
        )

    repository_api = f"{api_url.rstrip('/')}/repos/{repository}"

    public_key = github_request(
        f"{repository_api}/actions/secrets/public-key",
        token,
    )

    public_key_bytes = base64.b64decode(public_key["key"])
    sealed_box = SealedBox(PublicKey(public_key_bytes))

    plaintext = json.dumps(
        bundle,
        separators=(",", ":"),
    ).encode("utf-8")

    encrypted_value = base64.b64encode(
        sealed_box.encrypt(plaintext)
    ).decode("ascii")

    github_request(
        f"{repository_api}/actions/secrets/{SECRET_NAME}",
        token,
        method="PUT",
        body={
            "encrypted_value": encrypted_value,
            "key_id": public_key["key_id"],
        },
    )


def main():
    api_url = os.environ.get(
        "GITHUB_API_URL",
        "https://api.github.com",
    )
    repository = os.environ.get("GITHUB_REPOSITORY", "")
    signing_secret = os.environ.get(
        "ANDROID_SIGNING_BUNDLE",
        "",
    ).strip()

    keystore_path = (
        Path(tempfile.gettempdir())
        / "cloudreve4-release.keystore"
    )

    if signing_secret:
        try:
            bundle = json.loads(signing_secret)
        except json.JSONDecodeError:
            raise RuntimeError(
                "ANDROID_SIGNING_BUNDLE is invalid JSON. "
                "Delete this secret to regenerate the signing key."
            ) from None

        try:
            keystore_bytes = base64.b64decode(
                bundle["keystore_base64"],
                validate=True,
            )
        except (
            KeyError,
            ValueError,
            TypeError,
        ):
            raise RuntimeError(
                "ANDROID_SIGNING_BUNDLE contains invalid keystore data. "
                "Delete this secret to regenerate the signing key."
            ) from None

        keystore_path.write_bytes(keystore_bytes)
        write_key_properties(bundle, keystore_path)

        print(
            "Restored the existing Android signing key "
            "from repository secrets."
        )
        return

    bundle = create_signing_bundle()

    try:
        save_signing_bundle(
            bundle,
            os.environ.get("KEYSTORE_SECRET_TOKEN", ""),
            repository,
            api_url,
        )
        print(
            "Generated a new Android signing key and saved it as "
            "the ANDROID_SIGNING_BUNDLE repository secret."
        )
    except Exception as error:
        # The build can continue with a one-run signing key. Persistence
        # requires a PAT stored as KEYSTORE_SECRET_TOKEN with secret access.
        print(
            "::warning::Could not persist ANDROID_SIGNING_BUNDLE. "
            f"The APK will build with a temporary key; {error}",
            file=sys.stderr,
        )

    keystore_path.write_bytes(
        base64.b64decode(bundle["keystore_base64"])
    )

    write_key_properties(bundle, keystore_path)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"::error::{error}", file=sys.stderr)
        raise SystemExit(1)
