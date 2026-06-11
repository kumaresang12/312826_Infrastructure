"""
Email notification sender — background outbox processor.

Reads notification_outbox.json periodically, sends pending HTML emails via
Proofpoint SMTP relay, and updates the outbox status.

SMTP credentials are fetched from AWS Secrets Manager at startup and cached.

Safety features:
  - SMTP_TEST_RECIPIENT override: when set, ALL emails go to this address
    regardless of the intended recipient. Use for testing.
  - SMTP_ENABLED must be true for actual sends. Otherwise emails are logged
    but not delivered (dry-run mode).
"""

from __future__ import annotations

import asyncio
import json
import logging
import smtplib
from datetime import datetime, timezone
from email.mime.multipart import MIMEMultipart
from email.mime.text import MIMEText
from typing import Any

import boto3
from botocore.exceptions import ClientError

from ..config import settings
from . import json_store

logger = logging.getLogger(__name__)

# ---------------------------------------------------------------------------
# Module state
# ---------------------------------------------------------------------------

_sender_task: asyncio.Task | None = None
_smtp_password: str | None = None
_sender_status: dict[str, Any] = {
    "running": False,
    "last_run_at": None,
    "emails_sent": 0,
    "emails_failed": 0,
    "errors": [],
}


def get_sender_status() -> dict[str, Any]:
    """Return current sender status for admin visibility."""
    return {**_sender_status}


# ---------------------------------------------------------------------------
# Secrets Manager — fetch SMTP password
# ---------------------------------------------------------------------------

def _fetch_smtp_password() -> str:
    """Fetch SMTP password from AWS Secrets Manager. Cached after first call."""
    global _smtp_password
    if _smtp_password:
        return _smtp_password

    secret_arn = settings.smtp_secret_arn
    if not secret_arn:
        raise ValueError("SMTP_SECRET_ARN not configured")

    client = boto3.client("secretsmanager", region_name=settings.aws_region)
    try:
        response = client.get_secret_value(SecretId=secret_arn)
        secret_data = json.loads(response["SecretString"])
        _smtp_password = secret_data.get("SMTP_Application_Credential", "")
        if not _smtp_password:
            raise ValueError("SMTP_Application_Credential key not found in secret")
        return _smtp_password
    except ClientError as e:
        raise ValueError(f"Failed to fetch SMTP secret: {e}") from e


# ---------------------------------------------------------------------------
# Email sending
# ---------------------------------------------------------------------------

def _send_email(to_address: str, subject: str, html_body: str) -> None:
    """Send a single HTML email via Proofpoint SMTP relay.

    If SMTP_TEST_RECIPIENT is set, the email goes there instead of the
    original recipient (safety mechanism for testing).
    """
    # Safety override: redirect all sends to test recipient
    actual_recipient = settings.smtp_test_recipient or to_address

    if not settings.smtp_enabled:
        logger.info(
            "SMTP disabled (dry-run): would send to %s, subject='%s'",
            actual_recipient,
            subject,
        )
        return

    password = _fetch_smtp_password()

    msg = MIMEMultipart("alternative")
    msg["Subject"] = subject
    msg["From"] = settings.smtp_from_address
    msg["To"] = actual_recipient

    # Attach HTML body
    msg.attach(MIMEText(html_body, "html", "utf-8"))

    # Connect and send via STARTTLS on port 587
    with smtplib.SMTP(settings.smtp_host, settings.smtp_port, timeout=30) as server:
        server.ehlo()
        server.starttls()
        server.ehlo()
        server.login(settings.smtp_user_id, password)
        server.sendmail(settings.smtp_from_address, [actual_recipient], msg.as_string())

    logger.info("Email sent to %s (original: %s), subject='%s'", actual_recipient, to_address, subject)


# ---------------------------------------------------------------------------
# Outbox processor
# ---------------------------------------------------------------------------

def _process_outbox_once() -> dict[str, Any]:
    """Process pending notification outbox entries. Returns summary."""
    outbox = json_store.read_json("notification_outbox.json")
    pending = [n for n in outbox if n.get("status") == "drafted"]

    if not pending:
        return {"processed": 0, "sent": 0, "failed": 0, "errors": []}

    # Load subscriber emails from viewer_subscriptions to resolve recipients
    subscriptions = json_store.read_json("viewer_subscriptions.json")
    # Build a subscriber → email lookup. The subscriber field is the OIDC subject,
    # but we need the email. For now, use the subscriber field directly if it looks
    # like an email, otherwise skip (the subscription model will store emails once
    # Task 3 email field is added).
    subscriber_emails: dict[str, str] = {}
    for sub in subscriptions:
        subscriber = sub.get("subscriber", "")
        email = sub.get("email", "")
        if email:
            subscriber_emails[subscriber] = email
        elif "@" in subscriber:
            subscriber_emails[subscriber] = subscriber

    sent = 0
    failed = 0
    errors: list[str] = []

    for notif in pending:
        try:
            # Get recipient email
            recipient = notif.get("recipientEmail", "")
            if recipient == "subscribers@local" or not recipient:
                # Legacy draft with no real recipient — skip
                notif["status"] = "skipped"
                continue

            # Get HTML content: inline body or file-based
            html_body = notif.get("htmlBody")
            if not html_body:
                html_path = settings.data_dir / notif.get("htmlFilePath", "")
                if not html_path.exists():
                    notif["status"] = "failed"
                    notif["error"] = "HTML file not found"
                    failed += 1
                    continue
                html_body = html_path.read_text(encoding="utf-8")

            subject = notif.get("subject", "Platform Status Notification")

            _send_email(recipient, subject, html_body)
            notif["status"] = "sent"
            notif["sentAt"] = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            sent += 1

        except Exception as e:
            err_msg = f"Failed to send notification {notif.get('id')}: {e}"
            logger.error(err_msg)
            notif["status"] = "failed"
            notif["error"] = str(e)
            failed += 1
            errors.append(err_msg)

    # Persist updated outbox
    json_store.write_json("notification_outbox.json", outbox)

    return {"processed": len(pending), "sent": sent, "failed": failed, "errors": errors}


# ---------------------------------------------------------------------------
# Background loop
# ---------------------------------------------------------------------------

async def _sender_loop():
    """Background loop that processes the outbox every 60 seconds."""
    global _sender_status
    _sender_status["running"] = True
    interval = 60  # seconds

    logger.info(
        "Email sender started: host=%s, port=%d, test_recipient=%s, enabled=%s",
        settings.smtp_host,
        settings.smtp_port,
        settings.smtp_test_recipient or "(none — live mode)",
        settings.smtp_enabled,
    )

    while True:
        try:
            result = await asyncio.to_thread(_process_outbox_once)
            _sender_status["last_run_at"] = datetime.now(timezone.utc).strftime(
                "%Y-%m-%dT%H:%M:%SZ"
            )
            if result["sent"] > 0 or result["failed"] > 0:
                _sender_status["emails_sent"] += result["sent"]
                _sender_status["emails_failed"] += result["failed"]
                logger.info("Outbox processed: sent=%d, failed=%d", result["sent"], result["failed"])
            if result["errors"]:
                _sender_status["errors"] = result["errors"][-5:]
            else:
                _sender_status["errors"] = []
        except asyncio.CancelledError:
            logger.info("Email sender cancelled")
            break
        except Exception as e:
            logger.exception("Email sender error: %s", e)
            _sender_status["errors"] = [str(e)]

        await asyncio.sleep(interval)

    _sender_status["running"] = False


def start_email_sender() -> None:
    """Start the background email sender. Call from FastAPI lifespan."""
    global _sender_task
    if not settings.smtp_enabled:
        logger.info("Email sender disabled (SMTP_ENABLED != true)")
        return
    if _sender_task is not None and not _sender_task.done():
        logger.warning("Email sender already running")
        return
    _sender_task = asyncio.create_task(_sender_loop())


def stop_email_sender() -> None:
    """Stop the background email sender."""
    global _sender_task
    if _sender_task and not _sender_task.done():
        _sender_task.cancel()
        _sender_task = None
    _sender_status["running"] = False
