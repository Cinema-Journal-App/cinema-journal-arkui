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


def median(values):
    ordered = sorted(values)
    if not ordered:
        return 0
    mid = len(ordered) // 2
    return ordered[mid] if len(ordered) % 2 else (ordered[mid - 1] + ordered[mid]) / 2


def percentile95(values):
    ordered = sorted(values)
    if not ordered:
        return 0
    return ordered[min(len(ordered) - 1, max(0, -(-len(ordered) * 95 // 100) - 1))]


def summarize_stages(rows):
    summary = {}
    for key, items in rows.items():
        if not isinstance(items, list) or not items or not isinstance(items[0], dict):
            continue
        summary[key] = {
            'samples': len(items),
            'firstFrameMedianMs': median([r.get('firstFrameMs', r['elapsedMs']) for r in items]),
            'elapsedMedianMs': median([r['elapsedMs'] for r in items]),
            'elapsedP95Ms': percentile95([r['elapsedMs'] for r in items]),
            'elapsedMaxMs': max(r['elapsedMs'] for r in items),
            'slowFramesTotal': sum(r['slowFrames'] for r in items) if 'slowFrames' in items[0] else None,
            'overBudgetFramesTotal': sum(r['overBudgetFrames'] for r in items) if 'overBudgetFrames' in items[0] else None,
            'maxIntervalMs': max(r.get('maxIntervalMs', 0) for r in items) if 'maxIntervalMs' in items[0] else None,
            'vsyncP95MaxMs': max(r['vsyncP95Ms'] for r in items),
            'layoutP95MaxMs': max(r['layoutP95Ms'] for r in items),
            'maxLayoutMs': max(r.get('maxLayoutMs', 0) for r in items) if 'maxLayoutMs' in items[0] else None,
        }
    return summary


def first_film_candidates(page, max_cands=6):
    """返回首页可见可点卡片的安全点击点列表（优先带 onClick 的外层 film- 节点，回退内部 wall- 节点）。

    与 verify_p221 一致：点击带 .onClick 的 LibraryTile（id 为 film-）并避开顶部状态栏/顶栏与底部手势热区；
    避免把嵌套 accessibilityGroup 的 Poster 内部节点（wall-）裁剪后中心当作唯一点。
    """
    nodes = page.dump()
    top_bar_bottom = 0
    feed_top, feed_bottom = 0, 10**9
    for node in nodes:
        nid = node.get('id', '')
        nums = list(map(int, re.findall(r'-?\d+', node.get('bounds', ''))))
        if len(nums) != 4:
            continue
        if node.get('type') == 'TitleBar' or nid in ('stats', 'more', 'layout', 'search', 'homeSync'):
            top_bar_bottom = max(top_bar_bottom, nums[3])
        elif nid == 'feed':
            feed_top, feed_bottom = nums[1], nums[3]
    vis_top_limit = max(top_bar_bottom, feed_top, 150) + 20
    vis_bottom_limit = min(feed_bottom - 24, 2700)

    def safe_in_bounds(nums):
        left, top, right, bottom = nums
        lo_x, hi_x = max(left + 8, 30), min(right - 8, 1250)
        lo_y, hi_y = max(top + 8, vis_top_limit), min(bottom - 8, vis_bottom_limit)
        if hi_y - lo_y < 16 or hi_x - lo_x < 16:
            return None
        cx = (left + right) // 2 if hi_x <= lo_x else min(max((left + right) // 2, lo_x), hi_x)
        cy = (top + bottom) // 2 if hi_y <= lo_y else min(max((top + bottom) // 2, lo_y), hi_y)
        if not (lo_y <= cy <= hi_y) or not (lo_x <= cx <= hi_x):
            return None
        return (cx, cy), cy, cx

    for prefix in ('film-', 'wall-'):
        cands = []
        seen = set()
        for node in nodes:
            nid = node.get('id', '')
            if not nid.startswith(prefix) or not nid[len(prefix):].startswith(('bench-', 'p')):
                # 前缀为 film-/wall- 即可（benchmark 为 film-bench-xxxx）
                if not nid.startswith(prefix):
                    continue
            nums = list(map(int, re.findall(r'-?\d+', node.get('bounds', ''))))
            if len(nums) != 4:
                continue
            vt, vb = max(nums[1], vis_top_limit), min(nums[3], vis_bottom_limit)
            if nums[2] - nums[0] < 40 or vb - vt < 120:
                continue
            sp = safe_in_bounds(nums)
            if sp is None:
                continue
            pt, y, x = sp
            if pt in seen:
                continue
            seen.add(pt)
            cands.append((y, x, pt))
        cands.sort()
        if cands:
            out = [c[2] for c in cands[:max_cands]]
            return out
    raise RuntimeError('首页找不到可见海报卡片')


def first_film_poster(page):
    return first_film_candidates(page, max_cands=1)[0]


def has_detail_stage(views):
    return any(v.get('id') == 'detailStage' for v in views)


def has_detail_body(views):
    return any(v.get('id') == 'details' for v in views)


def ensure_home(page, timeout=16):
    """确保底页回到首页且详情路由（detailStage）已完全移除。

    详情为 DIALOG 模式，退场后段 contentGone() 为真时 details 会先卸载，而 detailStage 仍在；
    这里以 detailStage 消失为准，并在退出尾段短暂等其自然 pop 后再补系统 Back，避免把 Back 误发到首页。
    """
    deadline = time.monotonic() + timeout
    tail_since = None
    while time.monotonic() < deadline:
        vs = page.dump()
        has_feed = any(v.get('id') == 'feed' for v in vs)
        has_stage = has_detail_stage(vs)
        has_body = has_detail_body(vs)
        if has_feed and not has_stage:
            return True
        if has_stage and not has_body:
            if tail_since is None:
                tail_since = time.monotonic()
            if time.monotonic() - tail_since < 0.8:
                time.sleep(0.2)
                continue
        tail_since = None
        ui.event('keyEvent', 'Back')
        time.sleep(0.65 if has_body else 0.5)
    vs = page.dump()
    return any(v.get('id') == 'feed' for v in vs) and not has_detail_stage(vs)


def ensure_detail(page, timeout=16):
    """确保详情页已打开且正文挂载。

    若检测到 detailStage 在而 details 不在（退场尾段或异常中间态），不点击被覆盖的底页海报，
    先等其自然退场，超 1.0s 未收敛再发 Back 回干净首页后重试；在干净首页时轮换可见候选卡片点选。
    """
    deadline = time.monotonic() + timeout
    ghost_since = None
    click_turn = 0
    last_click_ms = 0
    while time.monotonic() < deadline:
        vs = page.dump()
        if has_detail_body(vs):
            return True
        if has_detail_stage(vs):
            if ghost_since is None:
                ghost_since = time.monotonic()
            if time.monotonic() - ghost_since > 1.0:
                ui.event('keyEvent', 'Back')
                ghost_since = None
                time.sleep(0.55)
            else:
                time.sleep(0.25)
            continue
        ghost_since = None
        has_feed = any(v.get('id') == 'feed' for v in vs)
        if not has_feed:
            ui.event('keyEvent', 'Back')
            time.sleep(0.5)
        else:
            if time.monotonic() * 1000 - last_click_ms < 900:
                time.sleep(0.3)
                continue
            try:
                cands = first_film_candidates(page)
                x, y = cands[click_turn % min(len(cands), 4)]
                click_turn += 1
                last_click_ms = time.monotonic() * 1000
                ui.event('click', x, y)
            except Exception:
                pass
            time.sleep(0.8)
    return False


def measure_detail_stages(page, stamp, result, prefix, rounds=3, flicks=4):
    # 冷启动与滚动样本已写入 result，清空 hilog 缓冲避免后续 detailOpen/detailBack/quickPage 日志被系统日志挤出。
    ui.shell('hilog', '-r')
    detail_open = result.setdefault(prefix + 'DetailOpen', [])
    detail_back = result.setdefault(prefix + 'DetailBack', [])
    quick_page = result.setdefault(prefix + 'QuickPage', [])
    for index in range(rounds):
        if not ensure_home(page):
            print(f'[measure] {prefix} round {index} ensure_home 未收敛，重新启动测量包恢复干净首页', flush=True)
            stamp2 = launch()
            page.find('feed')
            time.sleep(1.0)
        time.sleep(0.3)
        n_open0 = len([r for r in samples(stamp) if r['stage'] == 'detailOpen'])
        n_back0 = len([r for r in samples(stamp) if r['stage'] == 'detailBack'])
        n_qp0 = len([r for r in samples(stamp) if r['stage'] == 'quickPage'])
        cands = first_film_candidates(page)
        x, y = cands[index % len(cands)]
        ui.event('click', x, y)
        got_open = None
        try:
            found = wait(stamp, 'detailOpen', n_open0 + 1, timeout=7)
            got_open = found[n_open0]
        except RuntimeError:
            pass
        if not ensure_detail(page, timeout=10):
            # 详情已开但 hilog 样本被挤出等情况时 ensure_detail 已通过；此处为真未打开，输出诊断供定位
            vs_diag = page.dump()
            diag_ids = [v.get('id') for v in vs_diag if v.get('id')]
            print(f'[measure][diag] {prefix} r{index} has_detailStage={has_detail_stage(vs_diag)} '
                  f'has_details={has_detail_body(vs_diag)} back_in_tree={any(v.get("id") == "back" for v in vs_diag)} '
                  f'click_target=({x},{y}) ids_count={len(diag_ids)} sample_ids={diag_ids[:40]}', flush=True)
            raise RuntimeError(f'{prefix} 第 {index} 轮详情未能打开，detailStage={has_detail_stage(vs_diag)}')
        time.sleep(0.55)
        if got_open is None:
            found = [r for r in samples(stamp) if r['stage'] == 'detailOpen']
            got_open = found[-1] if len(found) > n_open0 else None

        for _ in range(flicks):
            ensure_detail(page, timeout=8)
            vs = page.dump()
            poster = next((v for v in vs if v.get('id', '').startswith('detailPoster-')), None)
            if poster is not None:
                x0, y0, x1, y1 = map(int, re.findall(r'-?\d+', poster['bounds']))
                py = (y0 + y1) // 2
            else:
                area = next((v for v in vs if v.get('id') == 'details'), None)
                if area is None:
                    break
                ax0, ay0, ax1, ay1 = map(int, re.findall(r'-?\d+', area['bounds']))
                py = ay0 + (ay1 - ay0) // 3
            ui.event('swipe', 1020, py, 260, py, 2200)
            time.sleep(0.45)
        time.sleep(0.6)
        got_back = None
        if ensure_detail(page, timeout=6):
            try:
                page.tap('back')
            except Exception:
                ui.event('keyEvent', 'Back')
            try:
                found = wait(stamp, 'detailBack', n_back0 + 1, timeout=10)
                got_back = found[n_back0]
            except RuntimeError:
                ui.event('keyEvent', 'Back')
                try:
                    found = wait(stamp, 'detailBack', n_back0 + 1, timeout=10)
                    got_back = found[n_back0]
                except RuntimeError:
                    pass
        ensure_home(page, timeout=12)
        time.sleep(0.3)
        if got_open is not None:
            detail_open.append(got_open)
        if got_back is not None:
            detail_back.append(got_back)
        all_qp = [r for r in samples(stamp) if r['stage'] == 'quickPage']
        quick_page.extend(all_qp[n_qp0:])
    return result

def switch_layout(page, target):
    for _ in range(5):
        if any(v.get('id') == target for v in page.dump()):
            break
        page.tap('more')
        time.sleep(0.45)
    page.tap(target)
    time.sleep(0.35)

def measure(page, count):
    stamp = launch(count)
    cold = wait(stamp, 'cold')
    for _ in range(3):
        stamp = launch()
        cold.append(wait(stamp, 'cold')[0])
    page.find('feed')
    left, top, right, bottom = map(int, re.findall(r'\d+', page.find('feed')['bounds']))
    x = (left + right) // 2
    result = {'count': count, 'cold': cold}
    for layout in ('posters', 'tickets'):
        if layout == 'tickets':
            switch_layout(page, 'layout-tickets')
            result['toggle'] = wait(stamp, 'toggle')[0]
        time.sleep(.6)
        for turn in range(6):
            ui.event('swipe', x, top + (bottom - top) * 4 // 5, x, top + (bottom - top) // 5, 3400)
            result[layout] = wait(stamp, layout, turn + 1)
        print(count, layout, sum(row['frames'] for row in result[layout]), flush=True)
    # 票根来源详情首帧、快拨与返回（当前处于 tickets 布局）。
    measure_detail_stages(page, stamp, result, 'ticket', rounds=3)
    # 切回海报墙后测海报来源详情与快速拨片，并恢复 posters 供后续搜索/统计使用。
    ensure_home(page)
    switch_layout(page, 'layout-wall')
    time.sleep(0.8)
    measure_detail_stages(page, stamp, result, 'poster', rounds=3)
    result['detailOpen'] = result.pop('posterDetailOpen') + result.pop('ticketDetailOpen')
    result['detailBack'] = result.pop('posterDetailBack') + result.pop('ticketDetailBack')
    result['quickPage'] = result.pop('posterQuickPage') + result.pop('ticketQuickPage')
    ensure_home(page)
    page.tap('search')
    result['search'] = wait(stamp, 'search', 5)
    if any(row['hits'] != count // 4 + 1 for row in result['search']):
        raise ValueError(result['search'])
    page.tap('toolBack')
    time.sleep(.6)
    page.tap('stats')
    result['statsOpen'] = wait(stamp, 'statsOpen', 1)
    page.tap('stats-2026')
    time.sleep(.7)
    page.tap('annual')
    page.find('rendered', limit=15)
    result['annual'] = wait(stamp, 'annual')[0]
    result['summary'] = summarize_stages(result)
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
    model = ui.shell('param', 'get', 'const.product.model')
    result = {'model': model, 'deviceClass': 'emulator' if 'emulator' in model.lower() else 'physical',
              'versionType': 'release',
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
