import { UIContext } from '@kit.ArkUI'

@ObservedV2
export class RouteMotion {
  @Trace dx: number = 0
  @Trace dy: number = 0
  @Trace alpha: number = 1
  @Trace dim: number = 0
  @Trace shadow: number = 0
}

export interface RoutePose {
  dx: number
  dy: number
  alpha: number
  dim: number
  shadow: number
}

export function pose(dx: number, dy: number, dim: number = 0, shadow: number = 0, alpha: number = 1): RoutePose {
  return { dx: dx, dy: dy, alpha: alpha, dim: dim, shadow: shadow }
}

export const formRouteNames: string[] = [
  'editor', 'share', 'poster', 'settings', 'import', 'sync', 'keys', 'vision', 'rename', 'privacy', 'credits'
]

const registry: Map<string, RouteMotion> = new Map<string, RouteMotion>()

export function motionFor(id: string): RouteMotion {
  let m = registry.get(id)
  if (!m) {
    m = new RouteMotion()
    registry.set(id, m)
  }
  return m
}

export function releaseMotion(id: string): void {
  if (id) { registry.delete(id) }
}

function applyPose(m: RouteMotion, p: RoutePose): void {
  m.dx = p.dx
  m.dy = p.dy
  m.alpha = p.alpha
  m.dim = p.dim
  m.shadow = p.shadow
}

// 每次自定义转场都在 transition(proxy) 内落地初值，再由 UIContext.animateTo 推进到终值。
// finishTransition 只调用一次；超时与 onTransitionEnd 兜底清理，连续打断不留下位移与压暗残留。
export function buildRouteTransition(ui: UIContext,
  fromM: RouteMotion | undefined, toM: RouteMotion | undefined,
  fromStart: RoutePose, toStart: RoutePose, fromEnd: RoutePose, toEnd: RoutePose,
  duration: number, cleanUp: (success: boolean) => void): NavigationAnimatedTransition {
  let started = false
  let done = false
  let timer: number = -1
  let guard: number = -1
  return {
    timeout: Math.max(1200, duration + 600),
    isInteractive: false,
    onTransitionEnd: (success: boolean): void => {
      clearTimeout(timer)
      clearTimeout(guard)
      done = true
      cleanUp(success)
    },
    transition: (proxy: NavigationTransitionProxy): void => {
      if (started || done) { return }
      started = true
      const finish = (applyEnd: boolean): void => {
        if (done) { return }
        done = true
        clearTimeout(timer)
        clearTimeout(guard)
        if (applyEnd) {
          if (fromM) { applyPose(fromM, fromEnd) }
          if (toM) { applyPose(toM, toEnd) }
        }
        proxy.finishTransition()
      }
      if (fromM) { applyPose(fromM, fromStart) }
      if (toM) { applyPose(toM, toStart) }
      timer = setTimeout((): void => {
        if (done) { return }
        ui.animateTo({
          duration: duration, curve: Curve.FastOutSlowIn,
          onFinish: (): void => { finish(true) }
        }, (): void => {
          if (fromM) { applyPose(fromM, fromEnd) }
          if (toM) { applyPose(toM, toEnd) }
        })
      }, 24)
      guard = setTimeout((): void => { finish(true) }, duration + 260)
    }
  }
}
