import { UIContext } from '@kit.ArkUI'
import { Film } from '../model/Library'

interface Frame {
  x: number
  y: number
  width: number
  height: number
}

function frame(ui: UIContext, key: string): Frame | undefined {
  const node = ui.getFrameNodeById(key)
  if (!node || !node.isAttached() || !node.isVisible()) { return undefined }
  const pos = node.getPositionToWindowWithTransform()
  const size = node.getMeasuredSize()
  return { x: pos.x, y: pos.y, width: ui.px2vp(size.width), height: ui.px2vp(size.height) }
}

function inside(box: Frame, view: Frame): boolean {
  return box.width > 0 && box.height > 0 && box.x < view.x + view.width && box.x + box.width > view.x &&
    box.y < view.y + view.height && box.y + box.height > view.y
}

// 只连接同一场次的两个可见位置。列表缓存行和滑出屏幕的详情海报用淡变。
export class TicketFlight {
  film: Film
  marker: string
  x: number
  y: number
  width: number
  height: number
  scaleX: number
  scaleY: number
  dx: number
  dy: number

  private constructor(film: Film, marker: string, view: Frame, from: Frame, to: Frame) {
    this.film = film
    this.marker = marker
    this.x = to.x - view.x
    this.y = to.y - view.y
    this.width = to.width
    this.height = to.height
    this.scaleX = from.width / to.width
    this.scaleY = from.height / to.height
    this.dx = from.x - to.x + (from.width - to.width) / 2
    this.dy = from.y - to.y + (from.height - to.height) / 2
  }

  static match(ui: UIContext, origin: string, film?: Film): TicketFlight | undefined {
    if (!origin || !film) { return undefined }
    const id = film.record.id
    const view = frame(ui, 'detailStage')
    const from = frame(ui, origin + id)
    const to = frame(ui, 'detailPoster-' + id)
    if (!view || !from || !to || !inside(from, view) || !inside(to, view)) { return undefined }
    return new TicketFlight(film, origin + id, view, from, to)
  }
}
