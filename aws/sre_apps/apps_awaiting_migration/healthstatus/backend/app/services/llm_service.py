"""
LLM service — wraps AWS Bedrock for the admin chat feature.

Model skeleton:
  HAIKU   (default, POC)  — us.anthropic.claude-3-5-haiku-20241022-v1:0
  SONNET  (future, smart) — us.anthropic.claude-sonnet-4-6

Calling pattern: invoke_model via boto3 (no OpenAI SDK, no LiteLLM).
The ECS task role needs: bedrock:InvokeModel on the model ARNs.

Both models use the same Anthropic Messages API format through Bedrock, so
switching models is purely a config change.
"""

from __future__ import annotations

import json
import logging
from typing import Any

import boto3
from botocore.exceptions import ClientError

from ..config import settings

logger = logging.getLogger(__name__)

# ---------------------------------------------------------------------------
# Model registry — add new models here
# ---------------------------------------------------------------------------

MODELS = {
    "haiku": {
        "id": "us.anthropic.claude-3-5-haiku-20241022-v1:0",
        "display": "Claude 3.5 Haiku (fast)",
        "max_tokens": 1024,
    },
    "sonnet": {
        "id": "us.anthropic.claude-sonnet-4-6",
        "display": "Claude Sonnet 4.6 (smart)",
        "max_tokens": 2048,
    },
}

DEFAULT_MODEL = "haiku"


def _client():
    return boto3.client("bedrock-runtime", region_name=settings.aws_region)


def invoke(
    system_prompt: str,
    messages: list[dict],
    model_key: str | None = None,
    max_tokens: int | None = None,
) -> str:
    """Call a Bedrock model and return the text response.

    Args:
        system_prompt: The system instruction for the model.
        messages: List of {"role": "user"/"assistant", "content": "..."} dicts.
        model_key: "haiku" or "sonnet". Defaults to settings.chat_model_key.
        max_tokens: Override max output tokens.

    Returns:
        The model's text response as a string.

    Raises:
        ValueError: On API errors or unexpected response format.
    """
    key = model_key or settings.chat_model_key or DEFAULT_MODEL
    model_cfg = MODELS.get(key, MODELS[DEFAULT_MODEL])
    model_id = model_cfg["id"]
    tokens = max_tokens or model_cfg["max_tokens"]

    payload = {
        "anthropic_version": "bedrock-2023-05-31",
        "max_tokens": tokens,
        "system": system_prompt,
        "messages": messages,
    }

    logger.debug("LLM invoke: model=%s, messages=%d", key, len(messages))

    try:
        response = _client().invoke_model(
            modelId=model_id,
            body=json.dumps(payload),
            contentType="application/json",
            accept="application/json",
        )
        body = json.loads(response["body"].read())
        return body["content"][0]["text"]
    except ClientError as e:
        code = e.response.get("Error", {}).get("Code", "Unknown")
        msg = e.response.get("Error", {}).get("Message", str(e))
        raise ValueError(f"Bedrock error [{code}]: {msg}") from e
    except (KeyError, IndexError) as e:
        raise ValueError(f"Unexpected Bedrock response format: {e}") from e


async def invoke_async(
    system_prompt: str,
    messages: list[dict],
    model_key: str | None = None,
    max_tokens: int | None = None,
) -> str:
    """Async wrapper — runs invoke() in a thread to avoid blocking the event loop."""
    import asyncio
    return await asyncio.to_thread(
        invoke, system_prompt, messages, model_key, max_tokens
    )
