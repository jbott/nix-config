import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


GENERATOR = Path(__file__).with_name("generate-appintents-metadata.py")


def declaration(name, title, parameter_title, **flags):
    return {
        "typeName": f"ACAwakeControl.{name}",
        "mangledTypeName": f"14ACAwakeControl{len(name)}{name}V",
        "conformances": ["AppIntents.SetValueIntent", "AppIntents.AppIntent"],
        "properties": [
            {
                "label": "_value",
                "type": "AppIntents.IntentParameter<Swift.Bool>",
            },
            {"label": "title", "value": title},
            *({"label": key, "value": value} for key, value in flags.items()),
            {
                "label": "value",
                "type": "Swift.Bool",
                "propertyWrappers": [{
                    "type": "AppIntents.IntentParameter",
                    "arguments": [{"label": "title", "value": parameter_title}],
                }],
            },
        ],
    }


def expected_action(name, title, parameter_title, discoverable, opens_app):
    value_type = {"primitive": {"wrapper": {"typeIdentifier": 1}}}
    protocol = "com.apple.link.systemProtocol.SetValue"
    mangled = f"14ACAwakeControl{len(name)}{name}V"
    return {
        "assistantDefinedSchemas": [],
        "assistantDefinedSchemaTraits": [],
        "authenticationPolicy": 0,
        "availabilityAnnotations": {"LNPlatformNameWildcard": {"introducedVersion": "*"}},
        "effectiveBundleIdentifiers": [],
        "fullyQualifiedTypeName": f"ACAwakeControl.{name}",
        "identifier": name,
        "isAuthPolExplicit": False,
        "isDiscoverable": discoverable,
        "mangledTypeName": mangled,
        "mangledTypeNameByBundleIdentifier": {},
        "mangledTypeNameByBundleIdentifierV2": {},
        "mangledTypeNameV2": mangled,
        "openAppWhenRun": opens_app,
        "outputFlags": 0,
        "parameters": [{
            "capabilities": 0,
            "dynamicOptionsSupport": 0,
            "inputConnectionBehavior": 0,
            "isInput": False,
            "isOptional": False,
            "name": "value",
            "resolvableInputTypes": [{"kindValue": 0, "valueType": value_type}],
            "title": {"alternatives": [], "key": parameter_title},
            "typeSpecificMetadata": [],
            "valueType": value_type,
        }],
        "presentationStyle": 0,
        "requiredCapabilities": [],
        "supportedModes": 1,
        "systemProtocolMetadata": [protocol, {"empty": {}}],
        "systemProtocolMetadataV2": [protocol, {"empty": {}}],
        "systemProtocols": [protocol],
        "title": {"alternatives": [], "key": title},
        "typeSpecificMetadata": [],
        "visibilityMetadata": {"assistantOnly": False, "isDiscoverable": discoverable},
    }


class MetadataTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.constants = Path(directory.name) / "Controls.swiftconstvalues"
        self.output = Path(directory.name) / "Metadata.appintents"

    def run_generator(self, constants):
        self.constants.write_text(json.dumps(constants), encoding="utf-8")
        return subprocess.run(
            [sys.executable, GENERATOR, self.constants, self.output],
            capture_output=True,
            text=True,
            check=False,
        )

    def test_multiple_intents_match_dockcontrols_schema(self):
        result = self.run_generator([
            declaration(
                "SetDisplayAwakeControlIntent", "Set Display Awake", "Display Awake",
                isDiscoverable="false", openAppWhenRun="true",
            ),
            {"conformances": ["AppIntents.AppIntent"]},
            declaration("SetAwakeControlIntent", "Set Keep Awake", "Keep Awake"),
        ])
        self.assertEqual(result.returncode, 0, result.stderr)
        actions = json.loads((self.output / "extract.actionsdata").read_text(encoding="utf-8"))
        self.assertEqual(list(actions["actions"]), ["SetAwakeControlIntent", "SetDisplayAwakeControlIntent"])
        self.assertEqual(actions, {
            "actions": {
                "SetAwakeControlIntent": expected_action(
                    "SetAwakeControlIntent", "Set Keep Awake", "Keep Awake", True, False
                ),
                "SetDisplayAwakeControlIntent": expected_action(
                    "SetDisplayAwakeControlIntent", "Set Display Awake", "Display Awake", False, True
                ),
            },
            "assistantEntities": [],
            "assistantIntentNegativePhrases": [],
            "assistantIntents": [],
            "autoShortcuts": [],
            "entities": {},
            "enums": [],
            "generator": {"name": "xcode-tools", "version": "27A225b"},
            "negativePhrases": [],
            "queries": {},
            "shortcutTileColor": 14,
            "version": 1,
        })
        self.assertEqual(
            json.loads((self.output / "version.json").read_text(encoding="utf-8")),
            {"toolsVersion": "27A225b", "version": "3.0"},
        )

    def test_invalid_declarations_fail_before_writing_metadata(self):
        declaration_with_wrong_type = declaration("SetAwakeControlIntent", "Set Keep Awake", "Keep Awake")
        declaration_with_wrong_type["properties"][-1]["type"] = "Swift.String"
        for constants, error in (
            ({}, "expected a JSON array"),
            ([], "no AppIntents.SetValueIntent"),
            ([declaration_with_wrong_type], "expected a single @Parameter"),
            ([declaration("SetAwakeControlIntent", "Set Keep Awake", "Keep Awake", isDiscoverable="runtime")],
             "isDiscoverable needs a boolean literal"),
        ):
            with self.subTest(error=error):
                result = self.run_generator(constants)
                self.assertEqual(result.returncode, 2)
                self.assertIn(error, result.stderr)
                self.assertNotIn("Traceback", result.stderr)
                self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()
