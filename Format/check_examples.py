"""Check the published fixtures independently of Swift, Capture and MCP."""
import json
from pathlib import Path
from uuid import UUID

from jsonschema import Draft202012Validator
from PIL import Image

root = Path(__file__).parent
schema = json.loads((root / "v1.schema.json").read_text())
Draft202012Validator.check_schema(schema)
validator = Draft202012Validator(schema)

for package in sorted((root / "examples").glob("*.capture")):
    assert {p.name for p in package.iterdir()} == {"document.json", "source.png"}
    manifest = json.loads((package / "document.json").read_text())
    validator.validate(manifest)
    marks = manifest["annotations"]
    assert len({UUID(m["id"]) for m in marks}) == len(marks)
    for mark in marks:
        if mark["type"] == "arrow":
            assert mark["start"] != mark["end"]
    with Image.open(package / "source.png") as image:
        assert image.format == "PNG" and image.size == (176, 96)
        image.verify()
    with Image.open(package / "source.png") as image:
        assert image.getpixel((138, 48)) == (36, 103, 220)
    print("Accepted", package.name)

for path in sorted((root / "invalid").glob("*.json")):
    assert not validator.is_valid(json.loads(path.read_text())), path
    print("Rejected", path.name)
