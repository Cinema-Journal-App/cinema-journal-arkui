import { curves, PathShape, UIContext } from '@kit.ArkUI'
import { WindowInsets } from '../model/WindowLayout'

export const detailEntryMillis = 420
export const detailExitMillis = 360
export const ticketEntryMillis = 440
export const ticketLiftMillis = 40
export const ticketTearMillis = 110
export const detailReturnDuration = 340
export const ticketCorner = 16

export const detailPullThreshold = 90
export const edgeThreshold = 85
export const edgeWidth = 36
export const pullSlop = 8
export const pullCommitVelocity = 550
export const pullDistance = 280
export const detailMinTarget = 24
export const detailShadow = 20

const landingBezier = curves.cubicBezierCurve(0.30, 0.12, 0.32, 1)
const easeInOutBezier = curves.cubicBezierCurve(0.42, 0, 0.58, 1)

// 单位阶跃响应。用同一进度驱动裁切、海报和正文，手势可以直接接管当前帧。
export function springProgress(fraction: number, damping: number): number {
  if (fraction <= 0 || fraction >= 1) { return clamp(fraction, 0, 1) }
  const t = 2 * Math.PI * fraction
  const frequency = Math.sqrt(1 - damping * damping)
  const wave = Math.cos(frequency * t) + damping / frequency * Math.sin(frequency * t)
  return clamp(1 - Math.exp(-damping * t) * wave, 0, 1)
}

export function landingCurve(fraction: number): number {
  return landingBezier.interpolate(clamp(fraction, 0, 1))
}

export function easeInOutCurve(fraction: number): number {
  return easeInOutBezier.interpolate(clamp(fraction, 0, 1))
}

export interface RectVp {
  x: number
  y: number
  width: number
  height: number
}

export interface SourceTarget {
  rect: RectVp // 窗口 vp 坐标
  leftCorner: number
  rightCorner: number
  kind: 'ticket' | 'poster' | 'hero'
  lift: number
}

export interface DetailFrame {
  scaleX: number
  scaleY: number
  tx: number
  ty: number
  clipL: number
  clipT: number
  clipR: number
  clipB: number
  localCornerLX: number
  localCornerLY: number
  localCornerRX: number
  localCornerRY: number
  elevation: number
  alpha: number
  paperAlpha: number
  landing: number
}

export function clamp(v: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, v))
}

export function segment(value: number, start: number, end: number): number {
  if (end <= start) { return value >= end ? 1 : 0 }
  return clamp((value - start) / (end - start), 0, 1)
}

export function lerp(a: number, b: number, t: number): number {
  return a + (b - a) * t
}

export function identityFrame(w: number, h: number): DetailFrame {
  return {
    scaleX: 1, scaleY: 1, tx: 0, ty: 0,
    clipL: 0, clipT: 0, clipR: w, clipB: h,
    localCornerLX: 0, localCornerLY: 0, localCornerRX: 0, localCornerRY: 0,
    elevation: 0, alpha: 1, paperAlpha: 1, landing: 0
  }
}

export function sourceTargetUsable(r: RectVp, pageW: number, pageH: number, topSafe: number, bottomSafe: number): boolean {
  if (r.width < detailMinTarget || r.height < detailMinTarget) { return false }
  const top = Math.max(r.y, topSafe)
  const bottom = Math.min(r.y + r.height, pageH - bottomSafe)
  return bottom - top >= Math.min(r.height * 0.3, 32)
}

export function posterWindowVisible(r: RectVp, pageW: number, pageH: number, topSafe: number, bottomSafe: number): boolean {
  const width = Math.min(r.x + r.width, pageW) - Math.max(r.x, 0)
  if (width < Math.min(r.width * 0.25, 40)) { return false }
  const top = Math.max(r.y, topSafe)
  const bottom = Math.min(r.y + r.height, pageH - bottomSafe)
  return bottom - top >= Math.min(r.height * 0.25, 40)
}

// 海报框是纸面的局部坐标。开合共用这组变换，票根左右两边分别保留自己的圆角。
export function alignToPoster(frame: DetailFrame, poster: RectVp, rect: RectVp,
  left: number, right: number, amount: number): void {
  const sx = rect.width / poster.width
  const sy = rect.height / poster.height
  const lc = lerp(frame.localCornerLX * frame.scaleX, left, amount)
  const rc = lerp(frame.localCornerRX * frame.scaleX, right, amount)
  frame.scaleX = lerp(frame.scaleX, sx, amount)
  frame.scaleY = lerp(frame.scaleY, sy, amount)
  frame.tx = lerp(frame.tx, rect.x - poster.x * sx, amount)
  frame.ty = lerp(frame.ty, rect.y - poster.y * sy, amount)
  frame.clipL = lerp(frame.clipL, poster.x, amount)
  frame.clipT = lerp(frame.clipT, poster.y, amount)
  frame.clipR = lerp(frame.clipR, poster.x + poster.width, amount)
  frame.clipB = lerp(frame.clipB, poster.y + poster.height, amount)
  frame.localCornerLX = lc / frame.scaleX
  frame.localCornerLY = lc / frame.scaleY
  frame.localCornerRX = rc / frame.scaleX
  frame.localCornerRY = rc / frame.scaleY
}

export function dragDetail(frame: DetailFrame, w: number, h: number, pull: number, x: number, y: number): void {
  const scale = 1 - pull * 0.14
  const round = Math.min(pull * 1.6, 1)
  const radius = 38 * round
  frame.tx = frame.tx * scale + w / 2 * (1 - scale) + x
  frame.ty = frame.ty * scale + h / 2 * (1 - scale) + y
  frame.scaleX *= scale
  frame.scaleY *= scale
  frame.localCornerLX = frame.localCornerLX * (1 - round) + radius / frame.scaleX
  frame.localCornerLY = frame.localCornerLY * (1 - round) + radius / frame.scaleY
  frame.localCornerRX = frame.localCornerRX * (1 - round) + radius / frame.scaleX
  frame.localCornerRY = frame.localCornerRY * (1 - round) + radius / frame.scaleY
  frame.elevation = detailShadow * Math.min(1, pull * 2)
}

/**
 * 来源海报位置与圆角匹配。
 * 严格按来源页容器与来源前缀过滤，避免选中影院总览行、其他页面的同 ID 节点或已滑出屏幕的节点。
 */
export function resolveSourceTarget(
  ui: UIContext,
  originPrefix: string,
  originPage: string,
  filmId: string,
  tickets: boolean,
  insets: WindowInsets,
  winW: number,
  winH: number
): SourceTarget | undefined {
  if (!originPrefix || !filmId) { return undefined }
  let parentId = ''
  if (originPage === 'home' && (originPrefix === 'wall-' || originPrefix === 'hero-')) {
    parentId = 'feed'
  } else if (originPage === 'search' && originPrefix === 'found-') {
    parentId = 'results'
  } else if (originPage === 'visits' && originPrefix === 'visits-') {
    parentId = 'statsResults'
  } else if (originPage === 'cinema' && originPrefix === 'venue-') {
    parentId = 'cinemaRecords'
  } else {
    return undefined
  }

  const node = ui.getFrameNodeById(originPrefix + filmId)
  if (!node || !node.isAttached() || !node.isVisible()) { return undefined }
  let parent = node.getParent()
  let foundParent = false
  while (parent) {
    if (parent.getId() === parentId) {
      foundParent = true
      break
    }
    parent = parent.getParent()
  }
  if (!foundParent) { return undefined }

  // 按下时卡片仍在缩放，用两个角的窗口坐标还原当前显示尺寸。
  let rect: RectVp
  try {
    const size = node.getMeasuredSize()
    const pos = node.convertPositionToWindow({ x: 0, y: 0 })
    const end = node.convertPositionToWindow({ x: ui.px2vp(size.width), y: ui.px2vp(size.height) })
    rect = { x: pos.x, y: pos.y, width: end.x - pos.x, height: end.y - pos.y }
  } catch {
    // 来源行已经移出布局，沿用无落点时的淡出。
    return undefined
  }
  if (!sourceTargetUsable(rect, winW, winH, insets.top, insets.bottom) ||
    !posterWindowVisible(rect, winW, winH, insets.top, insets.bottom)) {
    return undefined
  }
  const isTicket = tickets && (originPrefix === 'wall-' || originPrefix === 'found-' || originPrefix === 'visits-')
  return {
    rect: rect,
    leftCorner: isTicket ? ticketCorner : 10,
    rightCorner: isTicket ? 0 : 10,
    kind: isTicket ? 'ticket' : originPrefix === 'hero-' ? 'hero' : 'poster',
    lift: isTicket ? 0 : originPrefix === 'hero-' ? 15 : 9
  }
}

/** 生成圆角矩形 PathShape（PathShape commands 单位为 px），支持左右不同圆角和局部缩放补偿。 */
export function roundedRectShape(
  ui: UIContext,
  l: number,
  t: number,
  r: number,
  b: number,
  cornerLX: number,
  cornerLY: number,
  cornerRX: number,
  cornerRY: number
): PathShape {
  const width = Math.max(0.5, r - l)
  const height = Math.max(0.5, b - t)
  const clampR = (v: number, half: number): number => Math.max(0, Math.min(half, v))
  const lx = clampR(cornerLX, width / 2)
  const ly = clampR(cornerLY, height / 2)
  const rx = clampR(cornerRX, width / 2)
  const ry = clampR(cornerRY, height / 2)
  const density = ui.vp2px(1)
  const n = (v: number): string => (Math.round(v * density * 10) / 10).toString()
  const commands = `M${n(l + lx)} ${n(t)} ` +
    `L${n(r - rx)} ${n(t)} A${n(rx)} ${n(ry)} 0 0 1 ${n(r)} ${n(t + ry)} ` +
    `L${n(r)} ${n(b - ry)} A${n(rx)} ${n(ry)} 0 0 1 ${n(r - rx)} ${n(b)} ` +
    `L${n(l + lx)} ${n(b)} A${n(lx)} ${n(ly)} 0 0 1 ${n(l)} ${n(b - ly)} ` +
    `L${n(l)} ${n(t + ly)} A${n(lx)} ${n(ly)} 0 0 1 ${n(l + lx)} ${n(t)} Z`
  return new PathShape().commands(commands)
}

/**
 * 在底页露出前以「最小必要位移」把已挂载但部分/完全贴边的目标卡放入所在列表可视区。
 * 不居中强滚、不把目标行顶到列表顶端，底页顶部原有标题与计数保持不动。
 */
export function canMinimalReveal(
  ui: UIContext,
  targetId: string,
  containerId: string,
  topExtraVp: number = 0,
  bottomExtraVp: number = 0
): boolean {
  try {
    const node = ui.getFrameNodeById(targetId)
    const box = ui.getFrameNodeById(containerId)
    if (!node || !node.isAttached() || !box || !box.isAttached()) { return false }
    const pos = node.getPositionToWindowWithTransform()
    const size = node.getMeasuredSize()
    const bpos = box.getPositionToWindowWithTransform()
    const bsize = box.getMeasuredSize()
    const cardTop = pos.y
    const cardBottom = cardTop + ui.px2vp(size.height)
    const viewTop = bpos.y + topExtraVp
    const viewBottom = bpos.y + ui.px2vp(bsize.height) - bottomExtraVp
    const viewH = viewBottom - viewTop
    if (viewH < 60) { return false }
    const gap = cardBottom <= viewTop ? (viewTop - cardBottom) : (cardTop >= viewBottom ? (cardTop - viewBottom) : 0)
    return gap <= viewH * 0.45
  } catch {
    return false
  }
}

// 近邻来源最小露出定位：按当前几何位置计算刚好让来源卡完整落入安全视口所需的位移，
// 单次位移上限约一张卡高且不超过列表可视高度 55%，同时可保护顶部关键锚点不被顶出可视区。
export function minimalRevealScroll(
  ui: UIContext,
  scroller: Scroller,
  targetId: string,
  containerId: string,
  topExtraVp: number = 0,
  keepVisibleId: string = '',
  bottomExtraVp: number = 0
): boolean {
  try {
    const node = ui.getFrameNodeById(targetId)
    const box = ui.getFrameNodeById(containerId)
    if (!node || !node.isAttached() || !box || !box.isAttached()) { return false }
    const pos = node.getPositionToWindowWithTransform()
    const size = node.getMeasuredSize()
    const bpos = box.getPositionToWindowWithTransform()
    const bsize = box.getMeasuredSize()
    const cardH = ui.px2vp(size.height)
    const cardTop = pos.y
    const cardBottom = cardTop + cardH
    const viewTop = bpos.y + topExtraVp
    const viewBottom = bpos.y + ui.px2vp(bsize.height) - bottomExtraVp
    const viewH = viewBottom - viewTop
    if (viewH < 60) { return false }
    const pad = 8
    let delta = 0
    if (cardBottom > viewBottom - pad) {
      delta = cardBottom - (viewBottom - pad)
    } else if (cardTop < viewTop + pad) {
      delta = cardTop - (viewTop + pad)
    }
    const maxStep = Math.max(120, Math.min(viewH * 0.6, cardH * 1.8))
    if (Math.abs(delta) > maxStep) { return false }
    if (keepVisibleId && delta > 0) {
      const keep = ui.getFrameNodeById(keepVisibleId)
      if (keep && keep.isAttached()) {
        const keepTop = keep.getPositionToWindowWithTransform().y
        if (keepTop >= viewTop && keepTop <= viewBottom) {
          delta = Math.min(delta, Math.max(0, keepTop - viewTop - 6))
        }
      }
    }
    if (Math.abs(delta) > 0.5) {
      const cur = scroller.currentOffset()
      scroller.scrollTo({ xOffset: 0, yOffset: cur.yOffset + delta, animation: false })
    }
    return true
  } catch {
    return false
  }
}
