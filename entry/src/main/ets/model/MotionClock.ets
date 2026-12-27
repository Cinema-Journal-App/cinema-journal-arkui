import { displaySync } from '@kit.ArkGraphics2D'
import { display } from '@kit.ArkUI'

// 详情和放映共用显示时钟，只在前台有动画时运行。
export class MotionClock {
  private maximum: number = 60
  // 只累计前台绘制帧的时间。布局和解码推迟回调时，仍沿用那一帧的 VSYNC。
  timeMs: number = 0
  private previousFrame: number = 0
  private clock?: displaySync.DisplaySync
  private listeners: Set<() => void> = new Set<() => void>()
  private active: boolean = false
  private running: boolean = false

  setActive(active: boolean): void {
    this.active = active
    if (active) { this.updateScreen() }
    this.sync()
  }

  updateScreen(): void {
    try {
      const screen = display.getDefaultDisplaySync()
      let hz = screen.refreshRate
      for (const rate of screen.supportedRefreshRates ?? []) {
        hz = Math.max(hz, rate)
      }
      if (hz > 0 && this.maximum !== hz) {
        this.maximum = hz
        this.applyRange()
      }
    } catch {
      console.info('使用系统刷新率')
    }
  }

  private applyRange(): void {
    const hz = this.maximum
    try {
      this.clock?.setExpectedFrameRateRange({ min: Math.min(80, hz), max: hz, expected: hz })
    } catch {
      console.info('当前屏幕由系统调节刷新率')
    }
  }

  start(listener: () => void): void {
    this.listeners.add(listener)
    this.sync()
  }

  stop(listener: () => void): void {
    if (this.listeners.delete(listener)) { this.sync() }
  }

  private sync(): void {
    const needed = this.active && this.listeners.size > 0
    if (needed === this.running) { return }
    if (needed) {
      if (!this.clock) {
        this.clock = displaySync.create()
        this.clock.on('frame', this.tick)
        this.applyRange()
      }
      this.clock.start()
    } else {
      this.clock?.stop()
      this.previousFrame = 0
    }
    this.running = needed
  }

  private tick = (info: displaySync.IntervalInfo): void => {
    if (!this.running) { return }
    const stamp = info.timestamp
    const interval = (info.targetTimestamp - stamp) / 1e6
    const elapsed = this.previousFrame ? (stamp - this.previousFrame) / 1e6 : interval
    this.previousFrame = stamp
    // 一次布局占满多帧时，不在下一帧跳过整段转场。低刷新率仍按系统给出的帧间隔走。
    this.timeMs += Math.max(0, Math.min(elapsed, Math.max(1000 / 60, interval)))
    this.listeners.forEach((listener: () => void): void => listener())
  }

  dispose(): void {
    this.setActive(false)
    this.clock?.off('frame', this.tick)
    this.clock = undefined
    this.listeners.clear()
  }
}
