import { displaySync } from '@kit.ArkGraphics2D'
import { display } from '@kit.ArkUI'

// 详情、放映和设置共用一个显示时钟。默认只在动画期间运行。
@ObservedV2
export class MotionClock {
  @Trace maximum: number = 60
  @Trace full: boolean = false
  @Trace measured: number = 0
  // 只累计前台绘制帧的时间。布局和解码推迟回调时，仍沿用那一帧的 VSYNC。
  timeMs: number = 0
  private previousFrame: number = 0
  private clock?: displaySync.DisplaySync
  private listeners: Set<() => void> = new Set<() => void>()
  private active: boolean = false
  private running: boolean = false
  private sampling: boolean = false
  private sampleStart: number = 0
  private samples: number = 0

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
        this.sync()
      }
    } catch {
      console.info('使用系统刷新率')
    }
  }

  setFull(full: boolean): void {
    this.full = full
    this.applyRange()
    this.sync()
  }

  private applyRange(): void {
    this.sampleStart = 0
    this.measured = 0
    const hz = this.maximum
    try {
      this.clock?.setExpectedFrameRateRange({ min: this.full ? hz : Math.min(80, hz), max: hz, expected: hz })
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
    const needed = this.active && (this.listeners.size > 0 || (this.full && this.maximum > 60))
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
      this.sampleStart = 0
    }
    this.running = needed
  }

  sample(visible: boolean): void {
    this.sampling = visible
    this.sampleStart = 0
    this.measured = 0
  }

  private tick = (info: displaySync.IntervalInfo): void => {
    const stamp = info.timestamp
    if (this.listeners.size) {
      const interval = (info.targetTimestamp - stamp) / 1e6
      const elapsed = this.previousFrame ? (stamp - this.previousFrame) / 1e6 : interval
      // 一次布局占满多帧时，不在下一帧跳过整段转场。低刷新率仍按系统给出的帧间隔走。
      this.timeMs += Math.max(0, Math.min(elapsed, Math.max(1000 / 60, interval)))
      this.listeners.forEach((listener: () => void): void => listener())
    }
    this.previousFrame = this.running ? stamp : 0
    if (!this.sampling || !this.full) { return }
    if (!this.sampleStart) {
      this.sampleStart = info.timestamp
      this.samples = 0
      return
    }
    this.samples++
    const elapsed = info.timestamp - this.sampleStart
    if (elapsed >= 1e9) {
      this.measured = Math.round(this.samples * 1e9 / elapsed)
      this.sampleStart = info.timestamp
      this.samples = 0
    }
  }

  dispose(): void {
    this.setActive(false)
    this.clock?.off('frame', this.tick)
    this.clock = undefined
    this.listeners.clear()
  }
}
