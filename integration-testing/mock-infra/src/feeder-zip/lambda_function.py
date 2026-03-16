"""
AWS Lambda function for processing SQS messages from SNS or S3 triggers.

This function:
1. Receives SQS event records from SNS or S3 notifications
2. Parses messages based on source type (SNS or S3)
3. Validates the payload structure
4. Processes payloads for Cirrus workflow ingestion

For S3-triggered feeders, ensure the Lambda execution role has s3:GetObject
permissions for the source bucket.

NOTE: this is not intended as a feeder best practice or example. It exists
purely for facilitating the integration testing suite.
"""

import json
import logging
import os
from datetime import datetime, timezone
from typing import Any, Dict, List

import boto3

# Configure logging
logger = logging.getLogger()
logger.setLevel(logging.INFO)

# Initialize AWS clients (reused across invocations)
s3_client = boto3.client("s3")


def handler(event: Dict[str, Any], context: Any) -> Dict[str, Any]:
    """
    Lambda handler for processing SQS messages from SNS or S3 triggers.

    Args:
        event: SQS event with Records array
        context: Lambda context object

    Returns:
        Response dict with statusCode and processing summary

    Raises:
        Exception: If any message fails processing (triggers SQS retry/DLQ)
    """
    logger.info(f"Received SQS event with {len(event.get('Records', []))} record(s)")

    if "Records" not in event or not event["Records"]:
        raise ValueError("Invalid SQS event: missing or empty 'Records' field")

    successful = 0
    failed = 0
    errors = []

    for record in event["Records"]:
        message_id = record.get("messageId", "unknown")

        try:
            # Extract and validate payload based on message type
            payload = extract_payload(record)

            # Validate payload structure
            validate_payload(payload)

            # Process the payload (placeholder for now)
            process_payload(payload, message_id)

            successful += 1
            logger.info(f"Successfully processed message {message_id}")

        except Exception as e:
            failed += 1
            error_msg = f"Failed to process message {message_id}: {str(e)}"
            logger.error(error_msg, exc_info=True)
            errors.append(error_msg)

    # Report results
    logger.info(f"Processing complete: {successful} successful, {failed} failed")

    # Fail fast for test suite - raise exception if any messages failed
    if failed > 0:
        error_summary = f"Failed to process {failed}/{len(event['Records'])} message(s)"
        logger.error(f"{error_summary}. Errors: {errors}")
        raise Exception(error_summary)

    return {
        "statusCode": 200,
        "body": json.dumps({"successful": successful, "failed": failed}),
    }


def extract_payload(record: Dict[str, Any]) -> Any:
    """
    Extract payload from SQS record based on message type (SNS or S3).

    Args:
        record: SQS record containing message body

    Returns:
        Parsed JSON payload (dict or list)

    Raises:
        ValueError: If body cannot be parsed or message type is unknown
        Exception: If S3 object cannot be retrieved
    """
    body_str = record.get("body")
    if not body_str:
        raise ValueError("SQS record missing 'body' field")

    # Parse the body as JSON
    try:
        body = json.loads(body_str)
    except json.JSONDecodeError as e:
        raise ValueError(f"Failed to parse SQS body as JSON: {e}")

    # Determine message type and extract payload
    if is_s3_notification(body):
        logger.info("Detected S3 notification message")
        return parse_s3_notification(body)
    else:
        logger.info("Detected SNS message (or direct submission)")
        return parse_sns_message(body)


def is_s3_notification(body: Any) -> bool:
    """
    Determine if the message body is an S3 notification.

    S3 notifications have a 'Records' array with 's3' objects.

    Args:
        body: Parsed message body

    Returns:
        True if body is an S3 notification, False otherwise
    """
    if not isinstance(body, dict):
        return False

    records = body.get("Records")
    if not isinstance(records, list) or not records:
        return False

    # Check if first record has S3 event structure
    first_record = records[0]
    return isinstance(first_record, dict) and "s3" in first_record


def parse_sns_message(body: Any) -> Any:
    """
    Parse SNS message body to extract Cirrus payload.

    Assumes raw_message_delivery: true, so body is the direct Cirrus payload.

    Args:
        body: Parsed message body from SNS

    Returns:
        Cirrus payload (dict or list)

    Raises:
        ValueError: If body structure is invalid
    """
    # With raw_message_delivery: true, the body is already the payload
    # No additional unwrapping needed
    if not isinstance(body, (dict, list)):
        raise ValueError(
            f"Expected SNS message to be dict or list, got {type(body).__name__}"
        )

    return body


def parse_s3_notification(s3_event: Dict[str, Any]) -> Any:
    """
    Parse S3 notification to extract and fetch JSON payload from S3.

    Args:
        s3_event: S3 event notification with Records array

    Returns:
        Parsed JSON content from S3 object

    Raises:
        ValueError: If S3 event structure is invalid
        Exception: If S3 object cannot be retrieved or parsed
    """
    records = s3_event.get("Records", [])
    if not records:
        raise ValueError("S3 notification missing 'Records' array")

    # Process first S3 record (typically one per notification)
    s3_record = records[0]

    # Extract bucket and key
    try:
        s3_info = s3_record["s3"]
        bucket = s3_info["bucket"]["name"]
        key = s3_info["object"]["key"]
    except KeyError as e:
        raise ValueError(f"S3 notification missing required field: {e}")

    logger.info(f"Fetching S3 object: s3://{bucket}/{key}")

    # Fetch object from S3
    try:
        response = s3_client.get_object(Bucket=bucket, Key=key)
        content = response["Body"].read().decode("utf-8")
    except Exception as e:
        raise Exception(f"Failed to fetch S3 object s3://{bucket}/{key}: {e}")

    # Parse JSON content
    try:
        payload = json.loads(content)
    except json.JSONDecodeError as e:
        raise ValueError(f"S3 object s3://{bucket}/{key} is not valid JSON: {e}")

    return payload


def validate_payload(payload: Any) -> None:
    """
    Validate that the payload has the expected Cirrus structure.

    Expected format (list of workflow definitions):
    [
        {
            "description": "...",
            "workflow": "workflow-name",
            "upload_options": {...},
            "tasks": {...}
        },
        ...
    ]

    Or single dict with 'process' array (STAC FeatureCollection format).

    Args:
        payload: The parsed payload to validate

    Raises:
        ValueError: If payload structure is invalid
    """
    # Handle STAC FeatureCollection format with 'process' array
    if isinstance(payload, dict):
        if "process" in payload:
            # Validate process array
            process_list = payload["process"]
            if not isinstance(process_list, list):
                raise ValueError("'process' field must be a list")

            for idx, item in enumerate(process_list):
                validate_workflow_definition(item, f"process[{idx}]")
            return
        else:
            # Single workflow definition
            validate_workflow_definition(payload, "payload")
            return

    # Handle list of workflow definitions
    if isinstance(payload, list):
        if not payload:
            raise ValueError("Payload list is empty")

        for idx, item in enumerate(payload):
            validate_workflow_definition(item, f"payload[{idx}]")
        return

    raise ValueError(f"Payload must be dict or list, got {type(payload).__name__}")


def validate_workflow_definition(item: Any, context: str) -> None:
    """
    Validate a single workflow definition.

    Args:
        item: Workflow definition to validate
        context: Context string for error messages (e.g., "payload[0]")

    Raises:
        ValueError: If workflow definition is invalid
    """
    if not isinstance(item, dict):
        raise ValueError(
            f"{context}: workflow definition must be a dict, got {type(item).__name__}"
        )

    # Check required fields
    required_fields = ["workflow", "tasks"]
    for field in required_fields:
        if field not in item:
            raise ValueError(f"{context}: missing required field '{field}'")

    # Validate workflow is a string
    if not isinstance(item["workflow"], str):
        raise ValueError(f"{context}: 'workflow' must be a string")

    # Validate tasks is a dict
    if not isinstance(item["tasks"], dict):
        raise ValueError(f"{context}: 'tasks' must be a dict")


def process_payload(payload: Any, message_id: str) -> None:
    """
    Process the validated payload and send to Cirrus process queue.

    Transforms input workflow definitions into a STAC FeatureCollection
    with the process array populated.

    Args:
        payload: Validated Cirrus payload
        message_id: SQS message ID for logging context
    """
    # Extract workflow definitions from input
    process_definitions = extract_process_definitions(payload)

    # Build STAC FeatureCollection with process array
    output_payload = build_feature_collection(process_definitions)

    # Log processing info
    workflows = [item.get("workflow", "unknown") for item in process_definitions]
    logger.info(
        f"Processing payload from message {message_id}",
        extra={
            "message_id": message_id,
            "workflows": workflows,
            "workflow_count": len(workflows),
            "collection_id": output_payload["id"],
        },
    )

    # Send to Cirrus process queue
    process_queue_url = os.environ.get("CIRRUS_PROCESS_QUEUE_URL")
    if not process_queue_url:
        logger.warning("CIRRUS_PROCESS_QUEUE_URL not set, skipping queue submission")
        return

    sqs_client = boto3.client("sqs")
    sqs_client.send_message(
        QueueUrl=process_queue_url, MessageBody=json.dumps(output_payload)
    )

    logger.info(f"Sent payload to process queue: {process_queue_url}")


def extract_process_definitions(payload: Any) -> List[Dict[str, Any]]:
    """
    Extract workflow process definitions from various input formats.

    Strips feeder routing metadata (feeder, feeder-route) that's only
    relevant for message routing, not workflow execution.

    Args:
        payload: Input payload (list, dict, or FeatureCollection)

    Returns:
        List of workflow process definitions with feeder fields removed
    """
    definitions = []

    if isinstance(payload, list):
        definitions = payload
    elif isinstance(payload, dict):
        if "process" in payload:
            definitions = payload["process"]
        else:
            definitions = [payload]

    # Strip feeder routing fields from each definition
    return [strip_feeder_fields(defn) for defn in definitions]


def strip_feeder_fields(definition: Dict[str, Any]) -> Dict[str, Any]:
    """
    Remove feeder routing metadata from workflow definition.

    The 'feeder' and 'feeder-route' fields are only used for routing
    messages to the correct feeder Lambda. Once the message arrives,
    these fields should be removed before sending to Cirrus.

    Args:
        definition: Workflow definition dict

    Returns:
        New dict with feeder fields removed
    """
    cleaned = {
        k: v for k, v in definition.items() if k not in ("feeder", "feeder-route")
    }
    return cleaned


def build_feature_collection(
    process_definitions: List[Dict[str, Any]],
) -> Dict[str, Any]:
    """
    Build a STAC FeatureCollection with the given process definitions.

    Args:
        process_definitions: List of workflow process definitions

    Returns:
        STAC FeatureCollection dict
    """
    # Generate timestamp for IDs
    timestamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S")

    # Get primary workflow name for IDs
    workflow_name = (
        process_definitions[0].get("workflow", "unknown")
        if process_definitions
        else "unknown"
    )

    return {
        "type": "FeatureCollection",
        "features": [
            {
                "id": f"{workflow_name}-001",
                "bbox": [-180, -90, 180, 90],
                "type": "Feature",
                "links": [],
                "assets": {},
                "geometry": {
                    "type": "Polygon",
                    "coordinates": [
                        [[-180, -90], [-180, 90], [180, 90], [180, -90], [-180, -90]]
                    ],
                },
                "collection": "test",
                "properties": {"datetime": "2025-01-01T00:00:00Z"},
                "stac_extensions": [],
                "stac_version": "1.0.0",
            }
        ],
        "process": process_definitions,
        "id": f"test/workflow-{workflow_name}/{timestamp}",
    }
