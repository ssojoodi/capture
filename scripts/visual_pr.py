"""Exercise the visual PR using the real MCP client, isolated editor and CLI."""
import json
from pathlib import Path
import shutil
import subprocess


def verify_handoff(client, control, folder, executable):
    source = Path('web-page/releases/2026-09-24/capture.png').resolve()
    package = folder / 'toolbar.capture'
    document, _ = client.tool('create_document', {'path': str(source)})

    def call(method, **properties):
        nonlocal document
        document, _ = client.tool(method, dict(documentID=document['documentID'],
                                               revision=document['revision'], **properties))

    for x in (151, 350, 578):
        call('add_annotation', kind='step', properties={
            'center': {'x': x, 'y': 228}, 'diameter': 86, 'color': '#1855CF'})
    call('add_annotation', kind='text', properties={
        'bounds': {'x': 750, 'y': 185, 'width': 890, 'height': 88},
        'text': 'Paste → Select → Text', 'fontSize': 46, 'color': '#FFFFFF',
        'backgroundColor': '#152A4B'})
    label = document['annotationID']
    call('save_document', path=str(package))
    call('export_image', path=str(folder / 'before.png'))
    call('close_document')
    manifest = package / 'document.json'
    original = json.loads(manifest.read_text())['annotations']
    pixels = (package / 'source.png').read_bytes()

    control('review')
    document, _ = client.tool('open_document', {'path': str(package)})
    assert abs(document['annotations'][1]['properties']['center']['x'] - 465) < 0.01
    call('update_annotation', annotationID=label, properties={'text': 'Paste → Arrow → Text'})
    call('save_document')
    call('close_document')
    final = json.loads(manifest.read_text())['annotations']
    assert [a['id'] for a in original] == [a['id'] for a in final]
    assert [a['number'] for a in final[:3]] == [1, 2, 3]
    assert abs(final[1]['center']['x'] - 465) < 0.01
    assert final[-1]['text'] == 'Paste → Arrow → Text'
    assert (package / 'source.png').read_bytes() == pixels
    control('render')
    output = folder / 'toolbar.png'
    subprocess.run([executable, 'render', package, '-o', output], check=True)
    assert output.read_bytes() == (folder / 'native.png').read_bytes()
    assert output.read_bytes() != (folder / 'before.png').read_bytes()
    review = Path('artifacts/verification/visual-pr')
    review.mkdir(parents=True, exist_ok=True)
    # Preserve previous runs and local edits.
    target = review / folder.name
    target.mkdir()
    for image in [output, folder / 'before.png']:
        shutil.copy2(image, target)
    shutil.copytree(package, target / package.name)
    print('PASS: MCP → native drag → MCP label correction → CLI and native PNG match', target)
