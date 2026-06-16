"""AWS Lambda handler for sending emails via SES triggered by Bedrock agents."""
import importlib
import logging
import os
import sys
from typing import Dict, Any
import uuid
import boto3
import re
from pathlib import Path

SCRIPTS_ROOT = Path(__file__).resolve().parent.parent
if str(SCRIPTS_ROOT) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_ROOT))

JsonLogFormatter = importlib.import_module("utilities.log_formatters").JsonLogFormatter

ses = boto3.client('ses')

# Default source email if not provided in parameters; ensure this email is verified in SES for the region you're using.
DEFAULT_SOURCE_EMAIL = os.getenv("DEFAULT_SOURCE_EMAIL", "no_source_mail_configured@test_company.com")

# Default reply-to address if not provided in parameters.
DEFAULT_REPLY_TO_EMAIL = os.getenv("DEFAULT_REPLY_TO_EMAIL", "no_reply@accenture.com")

# Default recipient email if not provided in parameters.
DEFAULT_RECIPIENT_EMAIL = os.getenv("DEFAULT_RECIPIENT_EMAIL", "no_recipient_mail_configured@test_company.com")


########################################################################################
# Example event structure expected from Bedrock Agent to trigger this Lambda function: #
########################################################################################
# {
#   "actionGroup": "notifications",
#   "function": "send_email",
#   "messageVersion": 1,
#   "parameters": [
#     {
#       "name": "source",
#       "value": "thomas.anderson6@gmail.com"
#     },
#     {
#       "name": "recipient",
#       "value": "carsten.brixius@accenture.com"
#     },
#     {
#       "name": "reply_to",
#       "value": "no_reply@accenture.com"
#     },
#     {
#       "name": "subject",
#       "value": "=== AWS Test eMail Subject ==="
#     },
#     {
#       "name": "email_body",
#       "value": "<html><body><h1>AWS Test eMail Header</h1><p>AWS Test eMail payload.</p></body></html>"
#     }
#   ]
# }

logger = logging.getLogger("email_lambda")
logger.setLevel(logging.DEBUG)
logger.propagate = False

# Use datefmt=None to deactivate logging timestamp in JSON format;
# else specify a datefmt to include a timestamp field in the JSON output for CloudWatch Logs (i.e. "%Y-%m-%dT%H:%M:%SZ")
# run_id is set per-invocation inside lambda_handler to avoid stale IDs on warm Lambda reuse.
cloudwatch_formatter = JsonLogFormatter(datefmt=None)
console_handler = logging.StreamHandler()
console_handler.setLevel(logging.DEBUG)
console_handler.setFormatter(cloudwatch_formatter)
logger.addHandler(console_handler)


def _parse_email_addresses(address_value: Any) -> list[str]:
    """Helper function: Parse address input into an SES-compatible address list."""
    if isinstance(address_value, list):
        return [str(address).strip() for address in address_value if str(address).strip()]

    if isinstance(address_value, str):
        return [address.strip() for address in re.split(r"[;,]", address_value) if address.strip()]

    return []


def lambda_handler(event: Dict[str, Any], context: Any) -> Dict[str, Any]:
    """
    AWS Lambda handler for processing Bedrock agent requests.

    Args:
        event (Dict[str, Any]): The Lambda event containing action details
        context (Any): The Lambda context object (provides aws_request_id for per-invocation run ID)
    
    Returns:
        Dict[str, Any]: Response containing the action execution results

    Raises:
        KeyError: If required fields are missing from the event
    """
    # Generate a unique run ID per invocation to avoid stale IDs on warm Lambda reuse.
    run_id: str = (getattr(context, 'aws_request_id', None) if context is not None else None) or str(uuid.uuid4())
    cloudwatch_formatter.set_default_run_id(run_id)

    try:
        # Extract parameters passed by the Bedrock Agent
        action_group = event['actionGroup']
        function = event['function']
        message_version = event.get('messageVersion', 1)
        event_parameters = event.get('parameters', [])
        parameters = {p['name']: p['value'] for p in event_parameters}
        # Bedrock action-group inputs arrive in "parameters"; keep top-level fallback for compatibility.
        source_email = parameters.get('source', event.get('source', DEFAULT_SOURCE_EMAIL))
        recipient_value = parameters.get('recipient', event.get('recipient', DEFAULT_RECIPIENT_EMAIL))
        recipient_emails = _parse_email_addresses(recipient_value)
        reply_to_value = parameters.get('reply_to', event.get('reply_to', DEFAULT_REPLY_TO_EMAIL))
        reply_to_emails = _parse_email_addresses(reply_to_value)

        # If parsing results in an empty recipient list, fall back to the default recipient email.
        if not recipient_emails:
            recipient_emails = [DEFAULT_RECIPIENT_EMAIL]

        # If parsing results in an empty reply-to list, fall back to the default reply-to address.
        if not reply_to_emails:
            reply_to_emails = [DEFAULT_REPLY_TO_EMAIL]

        logger.info('===> Received event for actionGroup: %s, function: %s <===', action_group, function)
        logger.debug('Event parameters: %s, run_id: %s', parameters, run_id)

        logger.debug(
            'Preparing to send email with source_email=%s, recipient_emails=%s, reply_to_emails=%s',
            source_email,
            recipient_emails,
            reply_to_emails,
        )

        # Check SES sending quota before attempting to send
        quota_response = ses.get_send_quota()
        sent_last_24h = quota_response['SentLast24Hours']
        max_24h_send = quota_response['Max24HourSend']

        if sent_last_24h >= max_24h_send:
            logger.warning(
                'SES daily quota exceeded: sent %.0f of %.0f emails in last 24h',
                sent_last_24h,
                max_24h_send,
            )
            quota_body = {
                'TEXT': {
                    'body': (
                        f'Email not sent: daily quota limit reached. '
                        f'Sent last 24h: {int(sent_last_24h)}, '
                        f'Daily quota limit: {int(max_24h_send)}.'
                    )
                }
            }
            return {
                'response': {
                    'actionGroup': action_group,
                    'function': function,
                    'functionResponse': {
                        'responseBody': quota_body
                    }
                },
                'messageVersion': message_version,
            }

        # Debug message for SES quota
        logger.debug('SES sending quota: SentLast24Hours=%.0f, Max24HourSend=%.0f', sent_last_24h, max_24h_send)

        # Send via SES (or SNS as you did before)
        # refer to: https://docs.aws.amazon.com/bedrock/latest/userguide/agents-lambda.html
        ses_response = ses.send_email(
            Source=source_email,
            Destination={'ToAddresses': recipient_emails},
            ReplyToAddresses=reply_to_emails,
            Message={
                'Subject': {'Data': parameters['subject']},
                'Body': {'Html': {'Data': parameters['email_body']}}
            }
        )

        logger.info('===> Email sent successfully to %s <===', recipient_emails)
        logger.debug('Email parameters: Source=%s, Recipients=%s, ReplyTo=%s, Subject=%s', source_email, recipient_emails, reply_to_emails, parameters['subject'])
        logger.debug('Email body: %s', parameters['email_body'])
        logger.debug('--> AWS SES send_email response: %s', ses_response)

        # Construct response for Bedrock Agent
        response_body = {
            'TEXT': {
                'body': f'The function {function} was called successfully with parameters: {parameters}!'
            }
        }
        action_response = {
            'actionGroup': action_group,
            'function': function,
            'functionResponse': {
                'responseBody': response_body
            }
        }
        response = {
            'runId': run_id,
            'response': action_response,
            'messageVersion': message_version,
        }

        logger.info('Response: %s', response)
        return response

    except KeyError as e:
        logger.error('Missing required field: %s', str(e))
        error_body = {
            'TEXT': {
                'body': f'Error: missing required parameter {str(e)}'
            }
        }
        return {
            'response': {
                'actionGroup': event.get('actionGroup', 'unknown'),
                'function': event.get('function', 'unknown'),
                'functionResponse': {
                    'responseBody': error_body
                }
            },
            'messageVersion': event.get('messageVersion', 1),
        }
    except Exception as e:
        logger.error('Unexpected error: %s', str(e))
        error_body = {
            'TEXT': {
                'body': f'Internal server error: {str(e)}'
            }
        }
        return {
            'response': {
                'actionGroup': event.get('actionGroup', 'unknown'),
                'function': event.get('function', 'unknown'),
                'functionResponse': {
                    'responseBody': error_body
                }
            },
            'messageVersion': event.get('messageVersion', 1),
        }