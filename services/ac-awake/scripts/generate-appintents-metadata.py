import argparse
import json
from pathlib import Path


SET_VALUE_INTENT = "AppIntents.SetValueIntent"
SYSTEM_PROTOCOL = "com.apple.link.systemProtocol.SetValue"
TOOLS_VERSION = "27A225b"
BOOL_TYPE = {"primitive": {"wrapper": {"typeIdentifier": 1}}}


def string_literal(entry):
    value = entry["value"]
    if not isinstance(value, str) or not value:
        raise ValueError(f"{entry['label']} needs a nonempty string literal")
    return value


def bool_property(properties, name, default):
    if name not in properties:
        return default
    value = properties[name]["value"]
    if value not in ("true", "false"):
        raise ValueError(f"{name} needs a boolean literal")
    return value == "true"


def action_for(intent):
    type_name = intent["typeName"]
    module, name = type_name.rsplit(".", 1)
    if not module or not name:
        raise ValueError("expected a qualified intent type name")
    mangled_name = intent["mangledTypeName"]
    if not isinstance(mangled_name, str) or not mangled_name:
        raise ValueError("expected a mangled intent type name")
    properties = {entry["label"]: entry for entry in intent["properties"]}
    parameter, = (entry for entry in properties.values() if "propertyWrappers" in entry)
    wrapper, = parameter["propertyWrappers"]
    if (
        parameter["label"] != "value"
        or parameter["type"] != "Swift.Bool"
        or wrapper["type"] != "AppIntents.IntentParameter"
    ):
        raise ValueError("expected a single @Parameter named value of type Swift.Bool")
    parameter_title, = (
        string_literal(argument) for argument in wrapper["arguments"] if argument["label"] == "title"
    )
    discoverable = bool_property(properties, "isDiscoverable", default=True)
    return name, {
        "assistantDefinedSchemas": [],
        "assistantDefinedSchemaTraits": [],
        "authenticationPolicy": 0,
        "availabilityAnnotations": {"LNPlatformNameWildcard": {"introducedVersion": "*"}},
        "effectiveBundleIdentifiers": [],
        "fullyQualifiedTypeName": type_name,
        "identifier": name,
        "isAuthPolExplicit": False,
        "isDiscoverable": discoverable,
        "mangledTypeName": mangled_name,
        "mangledTypeNameByBundleIdentifier": {},
        "mangledTypeNameByBundleIdentifierV2": {},
        "mangledTypeNameV2": mangled_name,
        "openAppWhenRun": bool_property(properties, "openAppWhenRun", default=False),
        "outputFlags": 0,
        "parameters": [{
            "capabilities": 0,
            "dynamicOptionsSupport": 0,
            "inputConnectionBehavior": 0,
            "isInput": False,
            "isOptional": False,
            "name": parameter["label"],
            "resolvableInputTypes": [{"kindValue": 0, "valueType": BOOL_TYPE}],
            "title": {"alternatives": [], "key": parameter_title},
            "typeSpecificMetadata": [],
            "valueType": BOOL_TYPE,
        }],
        "presentationStyle": 0,
        "requiredCapabilities": [],
        "supportedModes": 1,
        "systemProtocolMetadata": [SYSTEM_PROTOCOL, {"empty": {}}],
        "systemProtocolMetadataV2": [SYSTEM_PROTOCOL, {"empty": {}}],
        "systemProtocols": [SYSTEM_PROTOCOL],
        "title": {"alternatives": [], "key": string_literal(properties["title"])},
        "typeSpecificMetadata": [],
        "visibilityMetadata": {"assistantOnly": False, "isDiscoverable": discoverable},
    }


def generate_metadata(constants):
    if not isinstance(constants, list):
        raise ValueError("expected a JSON array of Swift declarations")
    actions = {}
    for intent in constants:
        conformances = intent["conformances"]
        if not isinstance(conformances, list):
            raise ValueError("expected a JSON array of protocol conformances")
        if SET_VALUE_INTENT not in conformances:
            continue
        try:
            name, action = action_for(intent)
        except (AttributeError, KeyError, TypeError, ValueError) as error:
            raise ValueError(f"{intent.get('typeName', SET_VALUE_INTENT)}: {error}") from error
        if name in actions:
            raise ValueError(f"duplicate intent name {name!r}")
        actions[name] = action
    if not actions:
        raise ValueError(f"no {SET_VALUE_INTENT} conformances found")
    return {
        "actions": actions,
        "assistantEntities": [],
        "assistantIntentNegativePhrases": [],
        "assistantIntents": [],
        "autoShortcuts": [],
        "entities": {},
        "enums": [],
        "generator": {"name": "xcode-tools", "version": TOOLS_VERSION},
        "negativePhrases": [],
        "queries": {},
        "shortcutTileColor": 14,
        "version": 1,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("constants", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        metadata = generate_metadata(json.loads(args.constants.read_text(encoding="utf-8")))
        args.output.mkdir(parents=True, exist_ok=True)
        for filename, document in (
            ("extract.actionsdata", metadata),
            ("version.json", {"toolsVersion": TOOLS_VERSION, "version": "3.0"}),
        ):
            (args.output / filename).write_text(
                json.dumps(document, separators=(",", ":"), sort_keys=True), encoding="utf-8"
            )
    except (KeyError, OSError, TypeError, ValueError) as error:
        parser.error(f"{args.constants}: {error}")


if __name__ == "__main__":
    main()
