"""Validate installed pet artwork; Pillow is a development-only dependency."""
import json
import sys
from pathlib import Path
from PIL import Image

STATES = {'idle': (4, 160, True), 'walk': (6, 120, True),
          'sit': (2, 400, True), 'sleep': (4, 250, True),
          'play': (6, 120, True), 'react': (3, 120, False),
          'happy': (3, 120, False), 'climb': (4, 140, True),
          'hang': (2, 300, True), 'special': (8, 100, False)}

paths = [Path(p) for p in sys.argv[1:]] or sorted((Path(__file__).parent.parent / 'pets').iterdir())
for pet in paths:
    config = json.loads((pet / f'{pet.name}.json').read_text(encoding='utf-8-sig'))
    size = 48 if pet.name == 'drako' else 32
    assert set(config) == {'id', 'name', 'type', 'frame_size', 'anchor', 'facing', 'palette', 'states', 'lockscreen_pose', 'overlay_offset'}
    assert config['id'] == pet.name
    assert config['frame_size'] == [size, size]
    assert config['anchor'] == [size // 2, size - 1]
    assert config['facing'] == 'right'
    assert set(config['states']) == set(STATES)
    palette = {tuple(bytes.fromhex(c[1:])) for c in config['palette']}
    assert len(palette) <= 16
    for state, (count, duration, loop) in STATES.items():
        spec = config['states'][state]
        assert spec == {'file': f'{pet.name}_{state}.png', 'frames': count, 'duration_ms': duration, 'loop': loop}
        image = Image.open(pet / spec['file'])
        assert image.mode == 'RGBA' and image.size == (size * count, size)
        pixels = list(image.get_flattened_data())
        assert {p[3] for p in pixels} == {0, 255}
        assert {p[:3] for p in pixels if p[3]} <= palette
        for i in range(count):
            frame = image.crop((i * size, 0, (i + 1) * size, size))
            assert frame.getbbox()[3] == size, (pet.name, state, i, 'baseline')
            feet = [x for x in range(size) if frame.getpixel((x, size - 1))[3]]
            assert (min(feet) + max(feet)) // 2 == size // 2, (pet.name, state, i, 'anchor')
        gif = Image.open(pet / 'preview' / f'{pet.name}_{state}.gif')
        assert gif.size == (size * 4, size * 4) and gif.n_frames == count
        assert gif.info.get('transparency') == 0
        assert (gif.info.get('loop') == 0) == loop
        for i in range(count):
            gif.seek(i)
            assert gif.info['duration'] == duration
            original = image.crop((i * size, 0, (i + 1) * size, size)).resize(gif.size, Image.Resampling.NEAREST)
            preview = gif.convert('RGBA')
            assert all(a == b or a[3] == b[3] == 0 for a, b in zip(original.get_flattened_data(), preview.get_flattened_data())), (pet.name, state, i, 'GIF content')
    print(f'PASS {pet.name}: 42 frames, 10 RGBA strips, 10 transparent 4x GIFs; palette, anchors, timing and JSON.')
