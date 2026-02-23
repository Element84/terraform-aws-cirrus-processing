"""
Unit tests for feeder Lambda function.

Tests payload parsing, validation, and feeder field stripping.
"""

import sys
from pathlib import Path

# Add the lambda module to path
sys.path.insert(0, str(Path(__file__).parent))

import lambda_function  # noqa: E402


def test_extract_process_definitions_single_dict():
    """Test extraction from single workflow definition dict."""
    payload = {
        "description": "basic test",
        "feeder": "test-feeder-sns",
        "feeder-route": "sns",
        "workflow": "test-batch-ec2-basic",
        "upload_options": {"path_template": "/data/${collection}/${id}/"},
        "tasks": {"wait": {"seconds": 12}},
    }

    result = lambda_function.extract_process_definitions(payload)

    assert len(result) == 1, f"Expected 1 definition, got {len(result)}"
    assert result[0]["workflow"] == "test-batch-ec2-basic"
    assert result[0]["tasks"] == {"wait": {"seconds": 12}}
    assert "feeder" not in result[0], "feeder field should be stripped"
    assert "feeder-route" not in result[0], "feeder-route field should be stripped"
    assert "description" in result[0], "description should be preserved"
    assert "upload_options" in result[0], "upload_options should be preserved"

    print("✓ test_extract_process_definitions_single_dict passed")


def test_extract_process_definitions_list():
    """Test extraction from list of workflow definitions."""
    payload = [
        {
            "workflow": "workflow-1",
            "feeder": "test-feeder",
            "feeder-route": "sns",
            "tasks": {"task1": {}},
        },
        {"workflow": "workflow-2", "feeder": "test-feeder", "tasks": {"task2": {}}},
    ]

    result = lambda_function.extract_process_definitions(payload)

    assert len(result) == 2, f"Expected 2 definitions, got {len(result)}"
    assert "feeder" not in result[0], "feeder should be stripped from first item"
    assert (
        "feeder-route" not in result[0]
    ), "feeder-route should be stripped from first item"
    assert "feeder" not in result[1], "feeder should be stripped from second item"
    assert result[0]["workflow"] == "workflow-1"
    assert result[1]["workflow"] == "workflow-2"

    print("✓ test_extract_process_definitions_list passed")


def test_extract_process_definitions_feature_collection():
    """Test extraction from STAC FeatureCollection with process array."""
    payload = {
        "type": "FeatureCollection",
        "process": [
            {"workflow": "workflow-1", "feeder": "test-feeder", "tasks": {"task1": {}}}
        ],
    }

    result = lambda_function.extract_process_definitions(payload)

    assert len(result) == 1, f"Expected 1 definition, got {len(result)}"
    assert "feeder" not in result[0], "feeder should be stripped"
    assert result[0]["workflow"] == "workflow-1"

    print("✓ test_extract_process_definitions_feature_collection passed")


def test_validate_payload_with_feeder_fields():
    """Test that validation accepts payloads with feeder fields."""
    payload = {
        "description": "basic test",
        "feeder": "test-feeder-sns",
        "feeder-route": "sns",
        "workflow": "test-batch-ec2-basic",
        "tasks": {"wait": {"seconds": 12}},
    }

    # Should not raise exception
    lambda_function.validate_payload(payload)

    print("✓ test_validate_payload_with_feeder_fields passed")


def test_build_feature_collection_without_feeder_fields():
    """Test that built FeatureCollection doesn't include feeder fields."""
    process_definitions = [
        {"workflow": "test-workflow", "description": "test", "tasks": {"task1": {}}}
    ]

    result = lambda_function.build_feature_collection(process_definitions)

    assert result["type"] == "FeatureCollection"
    assert "process" in result
    assert len(result["process"]) == 1
    assert "feeder" not in result["process"][0]
    assert "feeder-route" not in result["process"][0]

    print("✓ test_build_feature_collection_without_feeder_fields passed")


def test_strip_feeder_fields():
    """Test the strip_feeder_fields helper function."""
    definition = {
        "workflow": "test",
        "feeder": "should-be-removed",
        "feeder-route": "should-be-removed",
        "description": "should-stay",
        "tasks": {"task1": {}},
    }

    result = lambda_function.strip_feeder_fields(definition)

    assert "workflow" in result
    assert "description" in result
    assert "tasks" in result
    assert "feeder" not in result
    assert "feeder-route" not in result

    # Original should be unchanged
    assert "feeder" in definition

    print("✓ test_strip_feeder_fields passed")


def test_build_feature_collection_with_new_id_format():
    """Test that built FeatureCollection includes the new ID format."""
    process_definitions = [
        {"workflow": "test-workflow", "description": "test", "tasks": {"task1": {}}}
    ]

    result = lambda_function.build_feature_collection(process_definitions)

    assert result["type"] == "FeatureCollection"
    assert "process" in result
    assert len(result["process"]) == 1
    assert "feeder" not in result["process"][0]
    assert "feeder-route" not in result["process"][0]

    # Validate new ID format
    expected_id_prefix = "test/workflow-test-workflow/test-workflow-"
    assert result["id"].startswith(
        expected_id_prefix
    ), f"Expected ID to start with {expected_id_prefix}, got {result['id']}"

    print("✓ test_build_feature_collection_with_new_id_format passed")


def main():
    """Run all tests."""
    print("Running feeder Lambda tests...\n")

    try:
        test_extract_process_definitions_single_dict()
        test_extract_process_definitions_list()
        test_extract_process_definitions_feature_collection()
        test_validate_payload_with_feeder_fields()
        test_build_feature_collection_without_feeder_fields()
        test_strip_feeder_fields()
        test_build_feature_collection_with_new_id_format()

        print("\n✅ All tests passed!")
        return 0
    except AssertionError as e:
        print(f"\n❌ Test failed: {e}")
        return 1
    except Exception as e:
        print(f"\n❌ Unexpected error: {e}")
        import traceback

        traceback.print_exc()
        return 1


if __name__ == "__main__":
    sys.exit(main())
