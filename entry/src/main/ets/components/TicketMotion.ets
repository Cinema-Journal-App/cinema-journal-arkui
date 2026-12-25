import { curves, PathShape, UIContext } from '@kit.ArkUI'
import { WindowInsets } from '../model/WindowLayout'

export const detailEntryMillis = 420
export const detailExitMillis = 360
export const detailGestureMillis = 420
export const detailReturnDuration = 175

// 票根撕开与海报飞行的阶段划分：撕开只占开头 ticketLift 一段。
export const ticketLift = 0.09
export const ticketTearEnd = 0.24
export const entryTextStart = 0.24
export const entryTextEnd = 0.85
export const textExitEnd = 0.28
export const clickPaperEnd = 0.74
export const clickLanding = 0.88
export const gestureTextEnd = 0.57
export const gesturePaperFade = 0.84
export const gestureLanding = 0.94

export const detailPullThreshold = 112
export const detailPullResistance = 205
export const pullRange = 0.65
export const pullSlop = 8
export const pullCommitVelocity = 750

export const detailCornerStart = 28
export const detailMinTarget = 24
export const detailShadow = 20

// 与 Android landingCurve / EaseInOut 对齐的曲线。
const landingBezier = curves.cubicBezierCurve(0.30, 0.12, 0.32, 1)
const easeInOutBezier = curves.cubicBezierCurve(0.42, 0, 0.58, 1)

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
  isTicket: boolean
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

export function lerpRect(a: RectVp, b: RectVp, t: number): RectVp {
  return {
    x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t),
    width: lerp(a.width, b.width, t), height: lerp(a.height, b.height, t)
  }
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

// 双栏或详情横向轻移的幅度，避免侧滑预览撞出边缘。
export function detailSwipeX(width: number, poster: RectVp | undefined, edge: number, progress: number): number {
  const room = !poster ? width : (edge < 0 ? poster.x : width - (poster.x + poster.width))
  const peak = Math.min(width * 0.16, Math.max(0, room))
  return edge * peak * 4 * progress * (1 - progress)
}

/**
 * 下拉、取消回弹与下提交退场的统一整页画面。
 * p 为退出进度（0=完全展开，1=完全收起），turn 为松手时锁定的进度（跟手时传 1）。
 * 容器局部锚点固定在左上角 (0,0)，外层仅叠加相同 tx/ty 的平移，
 * 因此局部点 p 在屏幕窗口中的位置为 O_win + (p.x * scaleX + tx, p.y * scaleY + ty)。
 */
export function detailPullFrame(
  p: number,
  turn: number,
  w: number,
  h: number,
  originWinX: number,
  originWinY: number,
  localPoster: RectVp,
  target: SourceTarget | undefined
): DetailFrame {
  const q = clamp(p, 0, 1)
  if (q <= 0.0001 || w <= 0 || h <= 0) { return identityFrame(w, h) }
  const drag = Math.min(q, turn)
  const followY = detailPullResistance * drag / pullRange
  const dragScale = 1 - 0.24 * drag
  const a = q > turn ? landingCurve(segment(q, turn, 1)) : 0
  const intro = clamp(q * 5, 0, 1)
  const shadow = detailShadow * 4 * q * (1 - q)
  const lpCx = localPoster.x + localPoster.width / 2
  const lpCy = localPoster.y + localPoster.height / 2

  if (target && target.rect.width >= detailMinTarget && target.rect.height >= detailMinTarget) {
    const tr = target.rect
    const sx = lerp(dragScale, clamp(tr.width / Math.max(1, localPoster.width), 0.08, 1.2), a)
    const sy = lerp(dragScale, clamp(tr.height / Math.max(1, localPoster.height), 0.08, 1.2), a)
    // 跟手围绕顶部水平中心缩小并下移；松手后保持当前画面，再把海报局部框中心平滑插值到落点中心。
    const followCenterX = originWinX + lpCx * dragScale + (w / 2) * (1 - dragScale)
    const followCenterY = originWinY + lpCy * dragScale + followY
    const cWinX = lerp(followCenterX, tr.x + tr.width / 2, a)
    const cWinY = lerp(followCenterY, tr.y + tr.height / 2, a)
    const tx = cWinX - originWinX - lpCx * sx
    const ty = cWinY - originWinY - lpCy * sy
    const scaleX = Math.max(0.01, sx)
    const scaleY = Math.max(0.01, sy)
    // 左圆右直的票根封面用四边矩形插值，避免等比裁切错位。
    const clipL = lerp(0, localPoster.x, a)
    const clipT = lerp(0, localPoster.y, a)
    const clipR = lerp(w, localPoster.x + localPoster.width, a)
    const clipB = lerp(h, localPoster.y + localPoster.height, a)
    const visualCornerL = lerp(detailCornerStart * intro, target.leftCorner, a)
    const visualCornerR = lerp(detailCornerStart * intro, target.rightCorner, a)
    return {
      scaleX: scaleX, scaleY: scaleY, tx: tx, ty: ty,
      clipL: clipL, clipT: clipT, clipR: clipR, clipB: clipB,
      localCornerLX: visualCornerL / scaleX, localCornerLY: visualCornerL / scaleY,
      localCornerRX: visualCornerR / scaleX, localCornerRY: visualCornerR / scaleY,
      elevation: shadow * (1 - a),
      alpha: 1,
      paperAlpha: 1 - segment(a, gesturePaperFade, gestureLanding),
      landing: a
    }
  }

  // 不可见落点：不强滚回顶部、不飞向其他场次，整页短距离下移并淡出。
  const exitY = h * 0.16 * landingCurve(segment(q, turn, 0.92))
  return {
    scaleX: dragScale, scaleY: dragScale,
    tx: (w / 2) * (1 - dragScale),
    ty: followY + exitY,
    clipL: 0, clipT: 0, clipR: w, clipB: h,
    localCornerLX: detailCornerStart * intro / dragScale, localCornerLY: detailCornerStart * intro / dragScale,
    localCornerRX: detailCornerStart * intro / dragScale, localCornerRY: detailCornerStart * intro / dragScale,
    elevation: shadow,
    alpha: 1 - landingCurve(segment(q, turn, 0.92)),
    paperAlpha: 1 - landingCurve(segment(q, turn, 0.88)),
    landing: a
  }
}

/** 点击进场的纸面外框：从来源海报局部矩形扩至全屏。 */
export function detailEntryPaperFrame(
  entry: number,
  sourceLocal: RectVp,
  sourceLeftCorner: number,
  sourceRightCorner: number,
  w: number,
  h: number
): DetailFrame {
  const base = identityFrame(w, h)
  const p = landingCurve(segment(entry, 0, 0.85))
  if (entry <= 0.0001 || w <= 0 || h <= 0) {
    base.clipL = sourceLocal.x
    base.clipT = sourceLocal.y
    base.clipR = sourceLocal.x + sourceLocal.width
    base.clipB = sourceLocal.y + sourceLocal.height
    base.localCornerLX = sourceLeftCorner
    base.localCornerLY = sourceLeftCorner
    base.localCornerRX = sourceRightCorner
    base.localCornerRY = sourceRightCorner
    return base
  }
  const e = 1 - (1 - p) * (1 - p)
  base.clipL = lerp(sourceLocal.x, 0, p)
  base.clipT = lerp(sourceLocal.y, 0, p)
  base.clipR = lerp(sourceLocal.x + sourceLocal.width, w, p)
  base.clipB = lerp(sourceLocal.y + sourceLocal.height, h, p)
  base.localCornerLX = lerp(sourceLeftCorner, 0, e)
  base.localCornerLY = base.localCornerLX
  base.localCornerRX = lerp(sourceRightCorner, 0, e)
  base.localCornerRY = base.localCornerRX
  return base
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
  stageOriginWin: RectVp,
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

  const size = node.getMeasuredSize()
  const pos = node.getPositionToWindowWithTransform()
  const rect: RectVp = {
    x: pos.x, y: pos.y,
    width: ui.px2vp(size.width), height: ui.px2vp(size.height)
  }
  // 相对窗口可视区判断；stageOriginWin 用于剔除窗口外偏移（例如抽屉/侧边栏位移后的残留）。
  void stageOriginWin
  if (!sourceTargetUsable(rect, winW, winH, insets.top, insets.bottom) ||
    !posterWindowVisible(rect, winW, winH, insets.top, insets.bottom)) {
    return undefined
  }
  const isTicket = tickets && (originPrefix === 'wall-' || originPrefix === 'found-' || originPrefix === 'visits-')
  return {
    rect: rect,
    leftCorner: isTicket ? 16 : 10,
    rightCorner: isTicket ? 0 : 10,
    isTicket: isTicket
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
  const n = (v: number): string => (Math.round(ui.vp2px(v) * 10) / 10).toString()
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
