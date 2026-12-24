#!/usr/bin/env python3
"""在 OHOS_DEVICE 指定的设备上测量独立 Release 包，结束时卸载。"""
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path
import test_ui as ui

root = Path(__file__).resolve().parents[1]
package = 'app.yingjian.harmony.benchmark'
app = root / 'build/benchmark/entry/build/default/outputs/default/entry-default-unsigned.hap'


def samples(stamp):
    rows = []
    for line in ui.shell('hilog', '-x', '-T', 'YJBench').splitlines():
        match = re.search(r'sample (\{.*\})', line)
        if match:
            entry = json.loads(match[1])
            if entry.pop('tag') == stamp:
                rows.append(entry)
    return rows


def wait(stamp, stage, count=1, timeout=15):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        found = [row for row in samples(stamp) if row['stage'] == stage]
        if len(found) >= count:
            return found
        time.sleep(.25)
    raise RuntimeError(f'{stage} 未收齐测量结果，收到 {len(found)} 条')


def launch(count=0):
    ui.shell('aa', 'force-stop', package)
    command = f'aa start -b {package} -a EntryAbility --ps stamp $t --pi seed {count}'
    result = ui.shell(f't=$(date +%s%3N); echo $t; {command}')
    stamp = re.search(r'^\d{13}$', result, re.M)
    if not stamp or 'success' not in result:
        raise RuntimeError(result)
    return stamp[0]


def measure(page, count):
    wait(launch(count), 'cold')
    cold = []
    for _ in range(3):
        stamp = launch()
        cold.append(wait(stamp, 'cold')[0])
    page.find('feed')
    left, top, right, bottom = map(int, re.findall(r'\d+', page.find('feed')['bounds']))
    x = (left + right) // 2
    result = {'count': count, 'cold': cold}
    for layout in ('posters', 'tickets'):
        if layout == 'tickets':
            page.tap('layout')
            result['toggle'] = wait(stamp, 'toggle')[0]
        time.sleep(.6)
        for turn in range(6):
            ui.event('swipe', x, top + (bottom - top) * 4 // 5, x, top + (bottom - top) // 5, 3400)
            result[layout] = wait(stamp, layout, turn + 1)
        print(count, layout, sum(row['frames'] for row in result[layout]), flush=True)
    page.tap('search')
    result['search'] = wait(stamp, 'search', 5)
    if any(row['hits'] != count // 4 + 1 for row in result['search']):
        raise ValueError(result['search'])
    page.tap('toolBack')
    time.sleep(.6)
    page.tap('stats')
    page.tap('stats-2026')
    time.sleep(.7)
    page.tap('annual')
    page.find('rendered', limit=15)
    result['annual'] = wait(stamp, 'annual')[0]
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=root / 'build/measure.json')
    source = parser.add_mutually_exclusive_group()
    source.add_argument('--skip-build', action='store_true')
    source.add_argument('--hap', type=Path, help='用已为目标设备签名的 .benchmark 包运行')
    args = parser.parse_args()
    device = os.environ['OHOS_DEVICE']
    if package in ui.shell('bm', 'dump', '-a'):
        sys.exit('测量包已存在，请先移除旧测量包。')
    if args.hap:
        app = args.hap.resolve()
    elif not args.skip_build:
        subprocess.run([sys.executable, 'scripts/test-project.py', 'benchmark', '--release'], cwd=root, check=True)
    ui.bundle = package
    result = {'model': ui.shell('param', 'get', 'const.product.model'),
              'api': ui.shell('param', 'get', 'const.ohos.apiversion'), 'runs': []}
    args.output.parent.mkdir(exist_ok=True, parents=True)
    subprocess.run(['devecocli', 'device', 'app', 'install', '--device', device, app], check=True)
    try:
        with tempfile.TemporaryDirectory() as folder:
            case = ui.DeviceCase()
            case.base = Path(folder)
            for n in (1000, 5000):
                result['runs'].append(measure(case, n))
                args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    finally:
        subprocess.run(['devecocli', 'device', 'app', 'uninstall', '--device', device, '--bundle', package], check=True)
    print(args.output)
